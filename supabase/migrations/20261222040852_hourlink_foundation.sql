-- HourLink's first-party data API. All write operations are validated server-side.
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;
alter default privileges in schema private revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from public;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique check (username ~ '^[a-z0-9_]{3,24}$'),
  display_name text not null default 'Friend' check (char_length(display_name) between 1 and 60),
  timezone text not null default 'Asia/Manila',
  target_hours integer not null default 600 check (target_hours between 1 and 10000),
  created_at timestamptz not null default now()
);
create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  started_at timestamptz not null,
  ended_at timestamptz,
  edited boolean not null default false,
  source text not null default 'clock' check (source in ('clock', 'manual')),
  deleted_at timestamptz,
  revision integer not null default 1,
  created_at timestamptz not null default now(),
  check (ended_at is null or ended_at > started_at)
);
create unique index shifts_one_active on public.shifts(user_id) where ended_at is null and deleted_at is null;
create index shifts_user_started on public.shifts(user_id, started_at desc) where deleted_at is null;
create table public.shift_breaks (
  id uuid primary key default gen_random_uuid(),
  shift_id uuid not null references public.shifts(id) on delete cascade,
  started_at timestamptz not null,
  ended_at timestamptz,
  check (ended_at is null or ended_at >= started_at)
);
create index shift_breaks_shift on public.shift_breaks(shift_id, started_at);
create unique index shift_breaks_one_active on public.shift_breaks(shift_id) where ended_at is null;
create table public.time_edits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  shift_id uuid not null references public.shifts(id) on delete cascade,
  reason text not null check (char_length(reason) between 3 and 500),
  before_record jsonb,
  after_record jsonb,
  created_at timestamptz not null default now()
);
create index time_edits_user on public.time_edits(user_id, created_at desc);
create index time_edits_shift on public.time_edits(shift_id);
create table private.action_receipts (
  user_id uuid not null references public.profiles(id) on delete cascade,
  request_id uuid not null,
  action text not null,
  response jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, request_id)
);
alter table public.profiles enable row level security;
alter table public.shifts enable row level security;
alter table public.shift_breaks enable row level security;
alter table public.time_edits enable row level security;
alter table private.action_receipts enable row level security;

create function private.require_user() returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid();
begin
  if v_user is null or not exists(select 1 from public.profiles where id = v_user) then
    raise exception 'Please sign in to continue.' using errcode = '42501';
  end if;
  return v_user;
end $$;

create function private.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id, display_name)
  values (new.id, left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), 'Friend'), 60));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
for each row execute function private.handle_new_user();

create function private.dtr_visible(p_owner uuid, p_started timestamptz) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and auth.uid() = p_owner
    and exists(select 1 from public.profiles where id = auth.uid());
$$;
grant execute on function private.dtr_visible(uuid,timestamptz) to authenticated;

create policy profiles_read_self on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy shifts_read_visible on public.shifts for select to authenticated
  using (private.dtr_visible(user_id, started_at) and (deleted_at is null or user_id = (select auth.uid())));
create policy breaks_read_visible on public.shift_breaks for select to authenticated
  using (exists(select 1 from public.shifts s where s.id = shift_id));
create policy edits_read_self on public.time_edits for select to authenticated using (user_id = (select auth.uid()));
grant select on public.profiles, public.shifts, public.shift_breaks, public.time_edits to authenticated;
revoke all on public.profiles, public.shifts, public.shift_breaks, public.time_edits from anon;

create function private.profile_update(p_username text, p_display_name text, p_target_hours integer, p_timezone text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_result jsonb;
begin
  if lower(trim(p_username)) !~ '^[a-z0-9_]{3,24}$' or p_username is null then
    raise exception 'Use 3–24 lowercase letters, numbers, or underscores for your username.';
  end if;
  if p_display_name is null or char_length(trim(p_display_name)) not between 1 and 60 then
    raise exception 'Please enter a display name of 1–60 characters.';
  end if;
  if not exists(select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    raise exception 'Choose a valid time zone.';
  end if;
  if p_target_hours is null or p_target_hours not between 1 and 10000 then raise exception 'Choose a goal between 1 and 10,000 hours.'; end if;
  update public.profiles set username = lower(trim(p_username)), display_name = trim(p_display_name),
    target_hours = p_target_hours, timezone = p_timezone where id = v_user returning to_jsonb(profiles) into v_result;
  return v_result;
exception when unique_violation then raise exception 'That username is already taken. Try another one.';
end $$;
create function public.profile_update(p_username text, p_display_name text, p_target_hours integer, p_timezone text)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.profile_update(p_username,p_display_name,p_target_hours,p_timezone);
$$;

-- Pure internal helper: subtract the intersection of each break with a time window.
create function private.work_seconds(p_shift uuid, p_from timestamptz, p_to timestamptz)
returns bigint language sql stable set search_path = '' as $$
  select greatest(0, floor(extract(epoch from
      least(coalesce(s.ended_at, now()),p_to) - greatest(s.started_at,p_from)))::bigint
    - coalesce((select sum(greatest(0, floor(extract(epoch from
      least(coalesce(b.ended_at,now()),coalesce(s.ended_at,now()),p_to)
      - greatest(b.started_at,s.started_at,p_from)))::bigint))
      from public.shift_breaks b where b.shift_id = s.id),0))::bigint
  from public.shifts s where s.id = p_shift and s.deleted_at is null
    and s.started_at < p_to and coalesce(s.ended_at,now()) > p_from;
$$;

create function private.shift_json(p_shift uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select to_jsonb(s) || jsonb_build_object(
    'breaks',coalesce((select jsonb_agg(to_jsonb(b) order by b.started_at) from public.shift_breaks b where b.shift_id=s.id),'[]'::jsonb),
    'work_seconds',coalesce(private.work_seconds(s.id,s.started_at,coalesce(s.ended_at,now())),0))
  from public.shifts s where s.id = p_shift and private.dtr_visible(s.user_id,s.started_at);
$$;

create function private.clock_action(p_action text, p_request_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := private.require_user(); v_now timestamptz := clock_timestamp();
  v_shift public.shifts; v_receipt private.action_receipts; v_result jsonb;
begin
  if p_request_id is null then raise exception 'An action identifier is required.'; end if;
  perform 1 from public.profiles where id=v_user for update;
  if (select username is null from public.profiles where id=v_user) then raise exception 'Choose your username first.'; end if;
  select * into v_receipt from private.action_receipts where user_id=v_user and request_id=p_request_id;
  if found then
    if v_receipt.action <> p_action then raise exception 'This request identifier has already been used.'; end if;
    return v_receipt.response;
  end if;
  select * into v_shift from public.shifts where user_id=v_user and ended_at is null and deleted_at is null for update;
  if p_action = 'clock_in' then
    if v_shift.id is not null then raise exception 'You already have an active shift.'; end if;
    insert into public.shifts(user_id,started_at) values(v_user,v_now) returning * into v_shift;
  elsif p_action = 'start_break' then
    if v_shift.id is null then raise exception 'Clock in before starting a break.'; end if;
    if exists(select 1 from public.shift_breaks where shift_id=v_shift.id and ended_at is null) then raise exception 'You are already on a break.'; end if;
    insert into public.shift_breaks(shift_id,started_at) values(v_shift.id,v_now);
  elsif p_action = 'end_break' then
    if v_shift.id is null then raise exception 'There is no active shift.'; end if;
    update public.shift_breaks set ended_at=v_now where shift_id=v_shift.id and ended_at is null;
    if not found then raise exception 'There is no break to end.'; end if;
  elsif p_action = 'clock_out' then
    if v_shift.id is null then raise exception 'There is no shift to clock out of.'; end if;
    update public.shift_breaks set ended_at=v_now where shift_id=v_shift.id and ended_at is null;
    update public.shifts set ended_at=v_now where id=v_shift.id;
  else raise exception 'Unknown clock action.';
  end if;
  v_result := jsonb_build_object('shift',private.shift_json(v_shift.id),'server_now',v_now);
  insert into private.action_receipts(user_id,request_id,action,response) values(v_user,p_request_id,p_action,v_result);
  return v_result;
end $$;
create function public.clock_action(p_action text, p_request_id uuid) returns jsonb
language sql security invoker set search_path = '' as $$ select private.clock_action(p_action,p_request_id); $$;

create function private.correct_shift(p_shift_id uuid, p_started_at timestamptz, p_ended_at timestamptz,
  p_breaks jsonb, p_reason text, p_revision integer default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := private.require_user(); v_shift public.shifts; v_before jsonb; v_after jsonb;
  v_break jsonb; v_start timestamptz; v_end timestamptz; v_previous_end timestamptz;
begin
  perform 1 from public.profiles where id=v_user for update;
  if char_length(trim(coalesce(p_reason,''))) not between 3 and 500 then raise exception 'Add a reason of 3–500 characters.'; end if;
  if p_started_at is null or p_ended_at is null or p_ended_at <= p_started_at then raise exception 'End time must be after start time.'; end if;
  if p_ended_at > clock_timestamp() then raise exception 'A completed record cannot end in the future.'; end if;
  if p_ended_at - p_started_at > interval '72 hours' then raise exception 'A single record can cover at most 72 hours.'; end if;
  if p_breaks is null or jsonb_typeof(p_breaks) <> 'array' or jsonb_array_length(p_breaks) > 24 then raise exception 'Supply a valid list of up to 24 breaks.'; end if;
  if p_shift_id is not null then
    select * into v_shift from public.shifts where id=p_shift_id and user_id=v_user and deleted_at is null for update;
    if not found then raise exception 'This record is not available.' using errcode='42501'; end if;
    if p_revision is null or v_shift.revision <> p_revision then raise exception 'This record changed on another device. Refresh and try again.'; end if;
    v_before := private.shift_json(v_shift.id);
  end if;
  if exists(select 1 from public.shifts s where s.user_id=v_user and s.deleted_at is null
      and s.id is distinct from p_shift_id and tstzrange(s.started_at,coalesce(s.ended_at,clock_timestamp()),'[)') && tstzrange(p_started_at,p_ended_at,'[)')) then
    raise exception 'This record overlaps another shift.';
  end if;
  v_previous_end := p_started_at;
  for v_break in select value from jsonb_array_elements(p_breaks) order by (value->>'started_at')::timestamptz loop
    v_start := (v_break->>'started_at')::timestamptz; v_end := (v_break->>'ended_at')::timestamptz;
    if v_start is null or v_end is null or v_end <= v_start or v_start < p_started_at or v_end > p_ended_at or v_start < v_previous_end then
      raise exception 'Breaks must fit inside the shift and must not overlap.';
    end if;
    v_previous_end := v_end;
  end loop;
  if p_shift_id is null then
    insert into public.shifts(user_id,started_at,ended_at,edited,source)
    values(v_user,p_started_at,p_ended_at,true,'manual') returning * into v_shift;
  else
    update public.shifts set started_at=p_started_at,ended_at=p_ended_at,edited=true,revision=revision+1
    where id=p_shift_id returning * into v_shift;
    delete from public.shift_breaks where shift_id=v_shift.id;
  end if;
  insert into public.shift_breaks(shift_id,started_at,ended_at)
    select v_shift.id,(value->>'started_at')::timestamptz,(value->>'ended_at')::timestamptz from jsonb_array_elements(p_breaks);
  v_after := private.shift_json(v_shift.id);
  insert into public.time_edits(user_id,shift_id,reason,before_record,after_record) values(v_user,v_shift.id,trim(p_reason),v_before,v_after);
  return v_after;
end $$;
create function public.correct_shift(p_shift_id uuid,p_started_at timestamptz,p_ended_at timestamptz,p_breaks jsonb,p_reason text,p_revision integer default null)
returns jsonb language sql security invoker set search_path = '' as $$
  select private.correct_shift(p_shift_id,p_started_at,p_ended_at,p_breaks,p_reason,p_revision);
$$;

create function private.delete_shift(p_shift_id uuid,p_reason text,p_revision integer) returns void
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_shift public.shifts; v_before jsonb;
begin
  perform 1 from public.profiles where id=v_user for update;
  if char_length(trim(coalesce(p_reason,''))) not between 3 and 500 then raise exception 'Add a reason of 3–500 characters.'; end if;
  select * into v_shift from public.shifts where id=p_shift_id and user_id=v_user and deleted_at is null for update;
  if not found then raise exception 'This record is not available.' using errcode='42501'; end if;
  if p_revision is null or p_revision <> v_shift.revision then raise exception 'This record changed. Refresh and try again.'; end if;
  if v_shift.ended_at is null then raise exception 'Clock out before deleting this record.'; end if;
  v_before := private.shift_json(v_shift.id);
  update public.shifts set deleted_at=clock_timestamp(),edited=true,revision=revision+1 where id=v_shift.id;
  insert into public.time_edits(user_id,shift_id,reason,before_record,after_record)
    values(v_user,v_shift.id,trim(p_reason),v_before,private.shift_json(v_shift.id));
end $$;
create function public.delete_shift(p_shift_id uuid,p_reason text,p_revision integer) returns void
language sql security invoker set search_path = '' as $$ select private.delete_shift(p_shift_id,p_reason,p_revision); $$;

create function private.dashboard(p_from date default null,p_to date default null) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_user uuid := private.require_user(); v_profile public.profiles; v_today date; v_from date; v_to date;
  v_active uuid; v_totals jsonb; v_days jsonb; v_records jsonb;
begin
  select * into v_profile from public.profiles where id=v_user;
  v_today := (now() at time zone v_profile.timezone)::date;
  v_from := coalesce(p_from,date_trunc('month',v_today)::date); v_to := coalesce(p_to,(v_from + interval '1 month - 1 day')::date);
  if v_to < v_from or v_to-v_from > 62 then raise exception 'Choose a date range of at most 63 days.'; end if;
  select id into v_active from public.shifts where user_id=v_user and ended_at is null and deleted_at is null;
  select jsonb_build_object(
    'today',coalesce(sum(private.work_seconds(id,v_today::timestamp at time zone v_profile.timezone,(v_today+1)::timestamp at time zone v_profile.timezone)),0),
    'week',coalesce(sum(private.work_seconds(id,date_trunc('week',v_today)::timestamp at time zone v_profile.timezone,(date_trunc('week',v_today)+interval '7 days') at time zone v_profile.timezone)),0),
    'month',coalesce(sum(private.work_seconds(id,date_trunc('month',v_today)::timestamp at time zone v_profile.timezone,(date_trunc('month',v_today)+interval '1 month') at time zone v_profile.timezone)),0),
    'all',coalesce(sum(private.work_seconds(id,started_at,coalesce(ended_at,now()))),0))
  into v_totals from public.shifts where user_id=v_user and deleted_at is null;
  select coalesce(jsonb_agg(jsonb_build_object('date',d.day::date,'seconds',coalesce((select sum(private.work_seconds(s.id,
      d.day at time zone v_profile.timezone,(d.day+interval '1 day') at time zone v_profile.timezone))
      from public.shifts s where s.user_id=v_user and s.deleted_at is null
      and s.started_at < (d.day+interval '1 day') at time zone v_profile.timezone
      and coalesce(s.ended_at,now()) > d.day at time zone v_profile.timezone),0)) order by d.day),'[]'::jsonb)
    into v_days from generate_series(v_from::timestamp,v_to::timestamp,interval '1 day') d(day);
  select coalesce(jsonb_agg(private.shift_json(s.id) order by s.started_at desc),'[]'::jsonb) into v_records
    from (select id,started_at from public.shifts where user_id=v_user and deleted_at is null
      and started_at < (v_to+1)::timestamp at time zone v_profile.timezone
      and coalesce(ended_at,now()) > v_from::timestamp at time zone v_profile.timezone order by started_at desc limit 200) s;
  return jsonb_build_object('profile',to_jsonb(v_profile),'server_now',now(),'totals',v_totals,'days',v_days,
    'shifts',v_records,'active_shift',private.shift_json(v_active));
end $$;
create function public.dashboard(p_from date default null,p_to date default null) returns jsonb
language sql security invoker set search_path = '' as $$ select private.dashboard(p_from,p_to); $$;

-- Public wrappers remain invoker functions; privileged implementations are not API-exposed.
do $$ declare f record; begin
  for f in select p.oid::regprocedure as signature,n.nspname,p.proname
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname in ('public','private') and p.proname in ('profile_update','clock_action','correct_shift','delete_shift','dashboard')
  loop
    execute format('revoke all on function %s from public, anon',f.signature);
    execute format('grant execute on function %s to authenticated',f.signature);
  end loop;
end $$;
