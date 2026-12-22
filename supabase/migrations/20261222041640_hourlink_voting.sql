create table public.removal_votes (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  target_id uuid not null references public.profiles(id) on delete cascade,
  starter_id uuid references public.profiles(id) on delete set null,
  reason text not null check(char_length(trim(reason)) between 10 and 500),
  started_at timestamptz not null default now(),
  deadline timestamptz not null default (now()+interval '48 hours'),
  eligible_count integer not null check(eligible_count>=2),
  status text not null default 'open' check(status in ('open','passed','failed','cancelled')),
  closed_at timestamptz
);
create unique index removal_votes_open_target on public.removal_votes(group_id,target_id) where status='open';
create index removal_votes_due on public.removal_votes(deadline) where status='open';
create index removal_votes_target on public.removal_votes(target_id);
create index removal_votes_starter on public.removal_votes(starter_id);
create table private.vote_electorate (
  vote_id uuid not null references public.removal_votes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  primary key(vote_id,user_id)
);
create index vote_electorate_user on private.vote_electorate(user_id);
create table private.ballots (
  id uuid primary key default gen_random_uuid(),
  vote_id uuid not null references public.removal_votes(id) on delete cascade,
  voter_id uuid references public.profiles(id) on delete set null,
  yes boolean not null,
  created_at timestamptz not null default now(),
  unique(vote_id,voter_id)
);
create index ballots_voter on private.ballots(voter_id);
alter table public.removal_votes enable row level security;
alter table private.vote_electorate enable row level security;
alter table private.ballots enable row level security;
create policy votes_read_member on public.removal_votes for select to authenticated using(private.is_member(group_id));
grant select on public.removal_votes to authenticated;
revoke all on public.removal_votes from anon;

-- Internal-only finalizer, also called by the scheduler. Never API-exposed.
create function private.finish_vote(p_vote uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v public.removal_votes; v_total integer; v_yes integer; v_successor uuid;
begin
  perform 1 from public.groups where id=(select group_id from public.removal_votes where id=p_vote) for update;
  select * into v from public.removal_votes where id=p_vote for update;
  if not found or v.status<>'open' or clock_timestamp()<v.deadline then return; end if;
  if not exists(select 1 from public.group_members where group_id=v.group_id and user_id=v.target_id and status='active') then
    update public.removal_votes set status='cancelled',closed_at=clock_timestamp() where id=v.id; return;
  end if;
  select count(*),count(*) filter(where yes) into v_total,v_yes from private.ballots where vote_id=v.id;
  if v_total>0 and v_total*2>=v.eligible_count and v_yes*3>v_total*2 then
    update public.removal_votes set status='passed',closed_at=clock_timestamp() where id=v.id;
    update public.group_members set status='removed',left_at=clock_timestamp() where group_id=v.group_id and user_id=v.target_id;
    update public.group_invitations set status='cancelled' where group_id=v.group_id and inviter_id=v.target_id and status='pending';
    if exists(select 1 from public.groups where id=v.group_id and creator_id=v.target_id) then
      select user_id into v_successor from public.group_members where group_id=v.group_id and status='active' order by joined_at,user_id limit 1;
      update public.groups set creator_id=v_successor where id=v.group_id;
    end if;
  else update public.removal_votes set status='failed',closed_at=clock_timestamp() where id=v.id;
  end if;
end $$;
create function private.close_expired_votes() returns void
language plpgsql security definer set search_path='' as $$
declare v record;
begin
  for v in select id from public.removal_votes where status='open' and deadline<=clock_timestamp() order by group_id,id limit 500 loop
    perform private.finish_vote(v.id);
  end loop;
end $$;
revoke all on function private.finish_vote(uuid),private.close_expired_votes() from public,anon,authenticated;

create function private.start_removal_vote(p_group uuid,p_target uuid,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_count integer; v_vote uuid;
begin
  perform 1 from public.groups where id=p_group for update;
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  if p_target=v_user or not exists(select 1 from public.group_members where group_id=p_group and user_id=p_target and status='active') then raise exception 'Choose another current member.'; end if;
  if char_length(trim(coalesce(p_reason,''))) not between 10 and 500 then raise exception 'Give a clear reason of 10–500 characters.'; end if;
  select count(*) into v_count from public.group_members where group_id=p_group and status='active' and user_id<>p_target;
  if v_count<2 then raise exception 'A removal vote needs at least three group members.'; end if;
  if exists(select 1 from public.removal_votes where group_id=p_group and target_id=p_target and (status='open' or (status='failed' and closed_at>now()-interval '7 days'))) then
    raise exception 'There is already an open vote, or the seven-day cooldown has not ended.';
  end if;
  if exists(select 1 from public.removal_votes where starter_id=v_user and started_at>now()-interval '1 day') then raise exception 'You can start one removal vote per day.'; end if;
  insert into public.removal_votes(group_id,target_id,starter_id,reason,eligible_count) values(p_group,p_target,v_user,trim(p_reason),v_count) returning id into v_vote;
  insert into private.vote_electorate(vote_id,user_id) select v_vote,user_id from public.group_members where group_id=p_group and status='active' and user_id<>p_target;
  return v_vote;
end $$;
create function public.start_removal_vote(p_group uuid,p_target uuid,p_reason text) returns uuid
language sql security invoker set search_path='' as $$ select private.start_removal_vote(p_group,p_target,p_reason); $$;

create function private.cast_ballot(p_vote uuid,p_yes boolean) returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v public.removal_votes;
begin
  perform 1 from public.groups where id=(select group_id from public.removal_votes where id=p_vote) for update;
  select * into v from public.removal_votes where id=p_vote for update;
  if not found or not private.is_member(v.group_id) or not exists(select 1 from private.vote_electorate where vote_id=p_vote and user_id=v_user) then
    raise exception 'You are not eligible to vote in this poll.' using errcode='42501';
  end if;
  if v.status<>'open' or clock_timestamp()>=v.deadline then raise exception 'This vote has closed.'; end if;
  if p_yes is null then raise exception 'Choose yes or no.'; end if;
  insert into private.ballots(vote_id,voter_id,yes) values(p_vote,v_user,p_yes)
    on conflict(vote_id,voter_id) do update set yes=excluded.yes,created_at=clock_timestamp();
end $$;
create function public.cast_ballot(p_vote uuid,p_yes boolean) returns void
language sql security invoker set search_path='' as $$ select private.cast_ballot(p_vote,p_yes); $$;

create function private.group_votes(p_group uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v record; v_result jsonb;
begin
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  for v in select id from public.removal_votes where group_id=p_group and status='open' and deadline<=clock_timestamp() order by id loop
    perform private.finish_vote(v.id);
  end loop;
  -- Commit the revocation even when the requester is the removed member.
  if not private.is_member(p_group) then return jsonb_build_object('access_revoked',true,'votes','[]'::jsonb); end if;
  select coalesce(jsonb_agg(to_jsonb(v)||jsonb_build_object('target',private.person_json(v.target_id),
    'yes_count',(select count(*) from private.ballots where vote_id=v.id and yes),
    'no_count',(select count(*) from private.ballots where vote_id=v.id and not yes),
    'my_vote',(select yes from private.ballots where vote_id=v.id and voter_id=v_user),
    'can_vote',v.status='open' and exists(select 1 from private.vote_electorate where vote_id=v.id and user_id=v_user)) order by v.started_at desc),'[]'::jsonb)
  into v_result from (select * from public.removal_votes where group_id=p_group order by started_at desc limit 30) v;
  return jsonb_build_object('access_revoked',false,'votes',v_result,'server_now',now());
end $$;
create function public.group_votes(p_group uuid) returns jsonb
language sql security invoker set search_path='' as $$ select private.group_votes(p_group); $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.proname in ('start_removal_vote','cast_ballot','group_votes') loop
    execute format('revoke all on function %s from public,anon',f.signature);
    execute format('grant execute on function %s to authenticated',f.signature);
  end loop;
end $$;
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('hourlink-close-votes','* * * * *','select private.close_expired_votes()');
