create table public.friendships (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  addressee_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check(status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  check(requester_id <> addressee_id)
);
create unique index friendships_pair on public.friendships(least(requester_id,addressee_id),greatest(requester_id,addressee_id));
create index friendships_addressee on public.friendships(addressee_id,status);
create index friendships_requester on public.friendships(requester_id,status);
create table public.user_blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),check(blocker_id<>blocked_id)
);
create index user_blocks_reverse on public.user_blocks(blocked_id,blocker_id);
create table public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check(char_length(trim(name)) between 3 and 60),
  description text not null default '' check(char_length(description)<=300),
  creator_id uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index groups_creator on public.groups(creator_id);
create table public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'active' check(status in ('active','left','removed')),
  joined_at timestamptz not null default now(),
  consented_at timestamptz not null default now(),
  consent_version text not null default '2026-12-22',
  left_at timestamptz,
  primary key(group_id,user_id)
);
create index group_members_user on public.group_members(user_id,status,group_id);
create index group_members_active on public.group_members(group_id,joined_at,user_id) where status='active';
create table public.group_invitations (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  inviter_id uuid not null references public.profiles(id) on delete cascade,
  invitee_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check(status in ('pending','accepted','declined','cancelled')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default (now()+interval '7 days')
);
create unique index invitations_pending on public.group_invitations(group_id,invitee_id) where status='pending';
create index invitations_invitee on public.group_invitations(invitee_id,status);
create index invitations_inviter on public.group_invitations(inviter_id);
create table public.messages (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check(char_length(trim(body)) between 1 and 2000),
  request_id uuid not null,
  created_at timestamptz not null default clock_timestamp(),
  unique(sender_id,request_id)
);
create index messages_group_cursor on public.messages(group_id,created_at desc,id desc);
create index messages_sender on public.messages(sender_id,created_at desc);
create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_id uuid references public.profiles(id) on delete set null,
  group_id uuid references public.groups(id) on delete set null,
  message_id uuid references public.messages(id) on delete set null,
  reason text not null check(reason in ('harassment','spam','inappropriate','other')),
  details text not null default '' check(char_length(details)<=1000),
  status text not null default 'open' check(status in ('open','reviewed','resolved')),
  created_at timestamptz not null default now()
);
create index reports_reporter on public.reports(reporter_id,created_at desc);
create index reports_subject on public.reports(reported_id);
create index reports_group on public.reports(group_id);
create index reports_message on public.reports(message_id);

create function private.is_blocked(p_other uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and exists(select 1 from public.user_blocks
    where (blocker_id=auth.uid() and blocked_id=p_other) or (blocker_id=p_other and blocked_id=auth.uid()));
$$;
create function private.is_member(p_group uuid) returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and exists(select 1 from public.group_members m
    join public.profiles p on p.id=m.user_id where m.group_id=p_group and m.user_id=auth.uid() and m.status='active');
$$;
create or replace function private.dtr_visible(p_owner uuid,p_started timestamptz) returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and exists(select 1 from public.profiles where id=auth.uid()) and
    (auth.uid()=p_owner or (not private.is_blocked(p_owner) and exists(
      select 1 from public.group_members mine join public.group_members theirs on theirs.group_id=mine.group_id
      where mine.user_id=auth.uid() and theirs.user_id=p_owner and mine.status='active' and theirs.status='active'
        and p_started >= greatest(mine.joined_at,theirs.joined_at))));
$$;
create function private.can_read_message(p_group uuid,p_sender uuid,p_created timestamptz) returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and not private.is_blocked(p_sender) and exists(
    select 1 from public.group_members m join public.profiles p on p.id=m.user_id
    where m.group_id=p_group and m.user_id=auth.uid() and m.status='active' and p_created>=m.joined_at);
$$;
grant execute on function private.is_blocked(uuid),private.is_member(uuid),private.can_read_message(uuid,uuid,timestamptz) to authenticated;

alter table public.friendships enable row level security;
alter table public.user_blocks enable row level security;
alter table public.groups enable row level security;
alter table public.group_members enable row level security;
alter table public.group_invitations enable row level security;
alter table public.messages enable row level security;
alter table public.reports enable row level security;
create policy friendships_read on public.friendships for select to authenticated using (
  (requester_id=(select auth.uid()) and not private.is_blocked(addressee_id)) or
  (addressee_id=(select auth.uid()) and not private.is_blocked(requester_id)));
create policy blocks_read_self on public.user_blocks for select to authenticated using(blocker_id=(select auth.uid()));
create policy groups_read_member on public.groups for select to authenticated using(private.is_member(id));
create policy members_read on public.group_members for select to authenticated using(
  user_id=(select auth.uid()) or (private.is_member(group_id) and not private.is_blocked(user_id)));
create policy invitations_read on public.group_invitations for select to authenticated using(
  invitee_id=(select auth.uid()) or inviter_id=(select auth.uid()));
create policy messages_read on public.messages for select to authenticated using(private.can_read_message(group_id,sender_id,created_at));
create policy reports_read_self on public.reports for select to authenticated using(reporter_id=(select auth.uid()));
grant select on public.friendships,public.user_blocks,public.groups,public.group_members,public.group_invitations,public.messages,public.reports to authenticated;
revoke all on public.friendships,public.user_blocks,public.groups,public.group_members,public.group_invitations,public.messages,public.reports from anon;

create function private.person_json(p_id uuid) returns jsonb language sql stable set search_path='' as $$
  select jsonb_build_object('id',id,'username',username,'display_name',display_name) from public.profiles where id=p_id;
$$;
create function private.people(p_query text default '') returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_friends jsonb; v_in jsonb; v_out jsonb; v_blocks jsonb; v_search jsonb;
begin
  select coalesce(jsonb_agg(private.person_json(case when requester_id=v_user then addressee_id else requester_id end) order by created_at),'[]'::jsonb)
  into v_friends from public.friendships where status='accepted' and (requester_id=v_user or addressee_id=v_user)
    and not private.is_blocked(case when requester_id=v_user then addressee_id else requester_id end);
  select coalesce(jsonb_agg(private.person_json(requester_id) order by created_at desc),'[]'::jsonb) into v_in
    from public.friendships where addressee_id=v_user and status='pending' and not private.is_blocked(requester_id);
  select coalesce(jsonb_agg(private.person_json(addressee_id) order by created_at desc),'[]'::jsonb) into v_out
    from public.friendships where requester_id=v_user and status='pending' and not private.is_blocked(addressee_id);
  select coalesce(jsonb_agg(private.person_json(blocked_id) order by created_at desc),'[]'::jsonb) into v_blocks
    from public.user_blocks where blocker_id=v_user;
  v_search:='[]'::jsonb;
  if char_length(trim(coalesce(p_query,'')))>=3 then
    select coalesce(jsonb_agg(private.person_json(p.id)),'[]'::jsonb) into v_search
    from (select id from public.profiles where id<>v_user and username like replace(replace(lower(trim(p_query)),'_','\_'),'%','\%')||'%'
      and not private.is_blocked(id) order by username limit 20) p;
  end if;
  return jsonb_build_object('friends',v_friends,'incoming',v_in,'outgoing',v_out,'blocked',v_blocks,'search',v_search);
end $$;
create function public.people(p_query text default '') returns jsonb language sql security invoker set search_path='' as $$ select private.people(p_query); $$;

create function private.friend_action(p_action text,p_other uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_friend public.friendships;
begin
  if p_other is null or p_other=v_user or not exists(select 1 from public.profiles where id=p_other) then raise exception 'That person is not available.'; end if;
  perform 1 from public.profiles where id in (v_user,p_other) order by id for update;
  if p_action='block' then
    insert into public.user_blocks(blocker_id,blocked_id) values(v_user,p_other) on conflict do nothing;
    delete from public.friendships where least(requester_id,addressee_id)=least(v_user,p_other) and greatest(requester_id,addressee_id)=greatest(v_user,p_other);
    update public.group_invitations set status='cancelled' where status='pending' and
      ((inviter_id=v_user and invitee_id=p_other) or (inviter_id=p_other and invitee_id=v_user));
    return;
  elsif p_action='unblock' then delete from public.user_blocks where blocker_id=v_user and blocked_id=p_other; return;
  end if;
  if private.is_blocked(p_other) then raise exception 'This connection is not available.' using errcode='42501'; end if;
  select * into v_friend from public.friendships where least(requester_id,addressee_id)=least(v_user,p_other)
    and greatest(requester_id,addressee_id)=greatest(v_user,p_other) for update;
  if p_action='request' then
    if v_friend.id is not null then raise exception 'A friendship or request already exists.'; end if;
    if (select count(*) from public.friendships where requester_id=v_user and created_at>now()-interval '1 day')>=30 then raise exception 'You have sent enough requests for today. Try again tomorrow.'; end if;
    insert into public.friendships(requester_id,addressee_id) values(v_user,p_other);
  elsif p_action='accept' then
    update public.friendships set status='accepted' where id=v_friend.id and addressee_id=v_user and status='pending';
    if not found then raise exception 'This request is no longer available.'; end if;
  elsif p_action='decline' then delete from public.friendships where id=v_friend.id and addressee_id=v_user and status='pending';
  elsif p_action='cancel' then delete from public.friendships where id=v_friend.id and requester_id=v_user and status='pending';
  elsif p_action='unfriend' then delete from public.friendships where id=v_friend.id and status='accepted';
  else raise exception 'Unknown friend action.';
  end if;
end $$;
create function public.friend_action(p_action text,p_other uuid) returns void language sql security invoker set search_path='' as $$ select private.friend_action(p_action,p_other); $$;

create function private.create_group(p_name text,p_description text default '') returns uuid
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_group uuid;
begin
  if char_length(trim(coalesce(p_name,''))) not between 3 and 60 or char_length(coalesce(p_description,''))>300 then raise exception 'Use a group name of 3–60 characters and a description up to 300 characters.'; end if;
  if (select username is null from public.profiles where id=v_user) then raise exception 'Choose your username first.'; end if;
  if (select count(*) from public.group_members where user_id=v_user and status='active')>=30 then raise exception 'You can belong to up to 30 groups.'; end if;
  insert into public.groups(name,description,creator_id) values(trim(p_name),trim(coalesce(p_description,'')),v_user) returning id into v_group;
  insert into public.group_members(group_id,user_id) values(v_group,v_user);
  return v_group;
end $$;
create function public.create_group(p_name text,p_description text default '') returns uuid language sql security invoker set search_path='' as $$ select private.create_group(p_name,p_description); $$;

create function private.group_action(p_group uuid,p_action text,p_value text default '') returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_group public.groups; v_successor uuid;
begin
  select * into v_group from public.groups where id=p_group for update;
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  if p_action='leave' then
    if v_group.creator_id=v_user and exists(select 1 from public.group_members where group_id=p_group and user_id<>v_user and status='active') then
      raise exception 'Transfer the group creator role before leaving.';
    end if;
    update public.group_members set status='left',left_at=clock_timestamp() where group_id=p_group and user_id=v_user;
    update public.group_invitations set status='cancelled' where group_id=p_group and inviter_id=v_user and status='pending';
    update public.groups set creator_id=null where id=p_group and creator_id=v_user;
    return;
  end if;
  if v_group.creator_id is distinct from v_user then raise exception 'Only the group creator can change group details.' using errcode='42501'; end if;
  if p_action='rename' then
    if char_length(trim(p_value)) not between 3 and 60 then raise exception 'Use a name of 3–60 characters.'; end if;
    update public.groups set name=trim(p_value) where id=p_group;
  elsif p_action='description' then
    if char_length(p_value)>300 then raise exception 'Keep the description within 300 characters.'; end if;
    update public.groups set description=trim(p_value) where id=p_group;
  elsif p_action='transfer' then
    v_successor:=p_value::uuid;
    if v_successor=v_user or not exists(select 1 from public.group_members where group_id=p_group and user_id=v_successor and status='active') then raise exception 'Choose another current member.'; end if;
    update public.groups set creator_id=v_successor where id=p_group;
  else raise exception 'Unknown group action.';
  end if;
end $$;
create function public.group_action(p_group uuid,p_action text,p_value text default '') returns void language sql security invoker set search_path='' as $$ select private.group_action(p_group,p_action,p_value); $$;

create function private.invite_friend(p_group uuid,p_friend uuid) returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user();
begin
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  if private.is_blocked(p_friend) or not exists(select 1 from public.friendships where status='accepted'
    and least(requester_id,addressee_id)=least(v_user,p_friend) and greatest(requester_id,addressee_id)=greatest(v_user,p_friend)) then raise exception 'Invite an accepted friend.'; end if;
  if exists(select 1 from public.group_members where group_id=p_group and user_id=p_friend and status in ('active','removed')) then raise exception 'This person is already a member or was removed by a vote.'; end if;
  insert into public.group_invitations(group_id,inviter_id,invitee_id) values(p_group,v_user,p_friend)
  on conflict(group_id,invitee_id) where status='pending' do update set inviter_id=excluded.inviter_id,created_at=now(),expires_at=now()+interval '7 days';
end $$;
create function public.invite_friend(p_group uuid,p_friend uuid) returns void language sql security invoker set search_path='' as $$ select private.invite_friend(p_group,p_friend); $$;

create function private.respond_invitation(p_invitation uuid,p_accept boolean) returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_inv public.group_invitations;
begin
  select * into v_inv from public.group_invitations where id=p_invitation and invitee_id=v_user and status='pending' for update;
  if not found or v_inv.expires_at<=now() then raise exception 'This invitation has expired or is no longer available.'; end if;
  if p_accept then
    perform 1 from public.groups where id=v_inv.group_id for update;
    if private.is_blocked(v_inv.inviter_id) or not exists(select 1 from public.group_members where group_id=v_inv.group_id and user_id=v_inv.inviter_id and status='active') then raise exception 'This invitation is no longer available.'; end if;
    if (select count(*) from public.group_members where group_id=v_inv.group_id and status='active')>=500 then raise exception 'This group has reached its 500-member capacity.'; end if;
    if exists(select 1 from public.group_members where group_id=v_inv.group_id and user_id=v_user and status='removed') then raise exception 'A removal vote prevents rejoining this group.'; end if;
    insert into public.group_members(group_id,user_id) values(v_inv.group_id,v_user)
    on conflict(group_id,user_id) do update set status='active',joined_at=clock_timestamp(),consented_at=clock_timestamp(),left_at=null;
    update public.group_invitations set status='accepted' where id=p_invitation;
  else update public.group_invitations set status='declined' where id=p_invitation;
  end if;
end $$;
create function public.respond_invitation(p_invitation uuid,p_accept boolean) returns void language sql security invoker set search_path='' as $$ select private.respond_invitation(p_invitation,p_accept); $$;

create function private.my_groups() returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_groups jsonb; v_invites jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(g)||jsonb_build_object('member_count',(select count(*) from public.group_members where group_id=g.id and status='active')) order by g.created_at desc),'[]'::jsonb)
  into v_groups from public.groups g join public.group_members m on m.group_id=g.id and m.user_id=v_user and m.status='active';
  select coalesce(jsonb_agg(to_jsonb(i)||jsonb_build_object('group_name',g.name,'inviter',private.person_json(i.inviter_id)) order by i.created_at desc),'[]'::jsonb)
  into v_invites from public.group_invitations i join public.groups g on g.id=i.group_id
    where i.invitee_id=v_user and i.status='pending' and i.expires_at>now() and not private.is_blocked(i.inviter_id);
  return jsonb_build_object('groups',v_groups,'invitations',v_invites);
end $$;
create function public.my_groups() returns jsonb language sql security invoker set search_path='' as $$ select private.my_groups(); $$;

create function private.send_message(p_group uuid,p_body text,p_request_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_message public.messages;
begin
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  perform 1 from public.profiles where id=v_user for update;
  select * into v_message from public.messages where sender_id=v_user and request_id=p_request_id;
  if found then
    if v_message.group_id<>p_group or v_message.body<>trim(p_body) then raise exception 'This request identifier has already been used.'; end if;
    return to_jsonb(v_message)||jsonb_build_object('sender',private.person_json(v_user));
  end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'Messages must contain 1–2,000 characters.'; end if;
  if lower(p_body) ~ '\m(fuck|fucking|shit|bitch)\M' then raise exception 'Please rephrase this message respectfully.'; end if;
  if (select count(*) from public.messages where sender_id=v_user and created_at>now()-interval '10 seconds')>=10 then raise exception 'Please slow down before sending another message.'; end if;
  insert into public.messages(group_id,sender_id,body,request_id) values(p_group,v_user,trim(p_body),p_request_id) returning * into v_message;
  return to_jsonb(v_message)||jsonb_build_object('sender',private.person_json(v_user));
end $$;
create function public.send_message(p_group uuid,p_body text,p_request_id uuid) returns jsonb language sql security invoker set search_path='' as $$ select private.send_message(p_group,p_body,p_request_id); $$;

create function private.group_detail(p_group uuid,p_before timestamptz default null,p_before_id uuid default null,p_member_offset integer default 0) returns jsonb
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); v_group public.groups; v_zone text; v_today date;
  v_joined timestamptz; v_members jsonb; v_messages jsonb;
begin
  if not private.is_member(p_group) then raise exception 'You no longer have access to this group.' using errcode='42501'; end if;
  if p_member_offset<0 or p_member_offset>10000 then raise exception 'Invalid member page.'; end if;
  if (p_before is null) <> (p_before_id is null) then raise exception 'A complete message cursor is required.'; end if;
  select * into v_group from public.groups where id=p_group;
  select timezone into v_zone from public.profiles where id=v_user;
  select joined_at into v_joined from public.group_members where group_id=p_group and user_id=v_user;
  v_today:=(now() at time zone v_zone)::date;
  select coalesce(jsonb_agg(private.person_json(m.user_id)||jsonb_build_object(
      'joined_at',m.joined_at,'is_creator',m.user_id=v_group.creator_id,
      'status',coalesce((select case when exists(select 1 from public.shift_breaks b where b.shift_id=s.id and b.ended_at is null) then 'break' else 'working' end
        from public.shifts s where s.user_id=m.user_id and s.ended_at is null and s.deleted_at is null and private.dtr_visible(s.user_id,s.started_at)),'off'),
      'today_seconds',coalesce((select sum(private.work_seconds(s.id,v_today::timestamp at time zone v_zone,(v_today+1)::timestamp at time zone v_zone))
        from public.shifts s where s.user_id=m.user_id and s.deleted_at is null and s.started_at>=greatest(v_joined,m.joined_at)),0),
      'week_seconds',coalesce((select sum(private.work_seconds(s.id,date_trunc('week',v_today)::timestamp at time zone v_zone,(date_trunc('week',v_today)+interval '7 days') at time zone v_zone))
        from public.shifts s where s.user_id=m.user_id and s.deleted_at is null and s.started_at>=greatest(v_joined,m.joined_at)),0)) order by m.joined_at,m.user_id),'[]'::jsonb)
  into v_members from (select * from public.group_members where group_id=p_group and status='active' and not private.is_blocked(user_id)
    order by joined_at,user_id offset p_member_offset limit 50) m;
  select coalesce(jsonb_agg(to_jsonb(msg)||jsonb_build_object('sender',private.person_json(msg.sender_id)) order by msg.created_at,msg.id),'[]'::jsonb)
  into v_messages from (select * from public.messages where group_id=p_group and private.can_read_message(group_id,sender_id,created_at)
    and (p_before is null or (created_at,id)<(p_before,p_before_id)) order by created_at desc,id desc limit 50) msg;
  return jsonb_build_object('group',to_jsonb(v_group),'member_count',(select count(*) from public.group_members where group_id=p_group and status='active'),
    'members',v_members,'messages',v_messages,'timezone',v_zone,'server_now',now(),'joined_at',v_joined);
end $$;
create function public.group_detail(p_group uuid,p_before timestamptz default null,p_before_id uuid default null,p_member_offset integer default 0)
returns jsonb language sql security invoker set search_path='' as $$ select private.group_detail(p_group,p_before,p_before_id,p_member_offset); $$;

create function private.report_content(p_reported uuid,p_group uuid,p_message uuid,p_reason text,p_details text default '') returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user();
begin
  if p_reported=v_user then raise exception 'You cannot report yourself.'; end if;
  if p_group is not null and not private.is_member(p_group) then raise exception 'This group is not available.' using errcode='42501'; end if;
  if p_message is not null and not exists(select 1 from public.messages where id=p_message and group_id=p_group and sender_id=p_reported) then raise exception 'This message is not available.'; end if;
  if p_reported is null or p_reason not in ('harassment','spam','inappropriate','other') then raise exception 'Select a person and a report reason.'; end if;
  if (select count(*) from public.reports where reporter_id=v_user and created_at>now()-interval '1 day')>=20 then raise exception 'Your reports have been received. Please try again tomorrow.'; end if;
  insert into public.reports(reporter_id,reported_id,group_id,message_id,reason,details) values(v_user,p_reported,p_group,p_message,p_reason,coalesce(p_details,''));
end $$;
create function public.report_content(p_reported uuid,p_group uuid,p_message uuid,p_reason text,p_details text default '') returns void
language sql security invoker set search_path='' as $$ select private.report_content(p_reported,p_group,p_message,p_reason,p_details); $$;

create function private.delete_my_account(p_confirmation text) returns void
language plpgsql security definer set search_path='' as $$
declare v_user uuid:=private.require_user(); g record; v_successor uuid;
begin
  if p_confirmation is distinct from 'DELETE' then raise exception 'Type DELETE to confirm account deletion.'; end if;
  for g in select id from public.groups where creator_id=v_user order by id for update loop
    select user_id into v_successor from public.group_members where group_id=g.id and user_id<>v_user and status='active' order by joined_at,user_id limit 1;
    update public.groups set creator_id=v_successor where id=g.id;
  end loop;
  delete from auth.sessions where user_id=v_user;
  delete from auth.users where id=v_user;
end $$;
create function public.delete_my_account(p_confirmation text) returns void language sql security invoker set search_path='' as $$ select private.delete_my_account(p_confirmation); $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.proname in
      ('people','friend_action','create_group','group_action','invite_friend','respond_invitation','my_groups','send_message','group_detail','report_content','delete_my_account') loop
    execute format('revoke all on function %s from public,anon',f.signature);
    execute format('grant execute on function %s to authenticated',f.signature);
  end loop;
end $$;

-- Postgres Changes checks row access per event; no sensitive Broadcast payloads.
alter publication supabase_realtime add table public.messages,public.group_members,public.shifts,public.shift_breaks,public.friendships,public.group_invitations;
