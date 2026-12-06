-- =============================================================================
-- Consolidated Pending Release Migrations (2026-12-04)
-- Paste & execute ONCE in Supabase SQL Editor (postgres role).
-- Idempotent: safe to re-run cleanly.
--
-- Includes in exact order:
--   1. MS-09 Privacy Consent, GDPR Art. 17 Erasure & Hardened Supabase RLS
--      (supabase/20261128_stage4_rls_and_gdpr.sql)
--   2. MS-11 Group Session Correlation (supabase/20261129_stage4_group_session_id.sql)
--   3. Landing Waitlist Table, INSERT-only RLS & Safe Counter RPC
--      (C:\Crowd\landing\supabase-setup.sql)
--   4. Security Hardening for Webapp Scale RPCs (SECURITY DEFINER + revoke anon)
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. MS-09: Privacy Consent, GDPR Art. 17 Erasure & Hardened Supabase RLS
-- -----------------------------------------------------------------------------

create or replace function public.crowd_request_device_id()
returns text
language sql
stable
set search_path = public, pg_temp
as $$
  select nullif(
    btrim((current_setting('request.headers', true)::jsonb ->> 'x-crowd-device-id')),
    ''
  );
$$;

create table if not exists public.gdpr_storage_purge_queue (
  object_name text primary key,
  queued_at   timestamptz not null default now()
);

alter table public.gdpr_storage_purge_queue enable row level security;
revoke all on table public.gdpr_storage_purge_queue from public, anon, authenticated;
grant select, insert, delete on table public.gdpr_storage_purge_queue to service_role;

create or replace function public.delete_device_data(p_device_id text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_clean text := btrim(coalesce(p_device_id, ''));
  v_caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif((nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'), ''),
    nullif(current_setting('role', true), 'none'),
    ''
  );
  v_storage_objects integer := 0;
  v_show_logs integer := 0;
  v_beat_events integer := 0;
  v_dsp_log integer := 0;
  v_ratings integer := 0;
  v_testers integer := 0;
  v_joins integer := 0;
  v_crashes integer := 0;
  v_feedback integer := 0;
  v_sessions integer := 0;
begin
  if v_clean !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'Invalid device_id UUID format';
  end if;

  if v_caller_role in ('anon', 'authenticated')
     and coalesce(public.crowd_request_device_id(), '') <> v_clean then
    raise exception 'Unauthorized: x-crowd-device-id does not match p_device_id';
  end if;

  insert into public.gdpr_storage_purge_queue (object_name)
  select o.name
    from storage.objects o
   where o.bucket_id = 'show-logs'
     and exists (
       select 1
       from public.show_logs l
       join public.app_sessions s on s.session_id = l.session_id
       where s.device_id = v_clean
         and l.storage_prefix is not null
         and l.storage_prefix <> ''
         and o.name like l.storage_prefix || '/%'
     )
  on conflict (object_name) do nothing;
  get diagnostics v_storage_objects = row_count;

  delete from public.show_logs
   where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_show_logs = row_count;

  delete from public.beta_beat_events
   where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_beat_events = row_count;

  delete from public.beta_dsp_log
   where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_dsp_log = row_count;

  delete from public.beta_session_ratings where device_id = v_clean;
  get diagnostics v_ratings = row_count;

  delete from public.beta_testers where device_id = v_clean;
  get diagnostics v_testers = row_count;

  delete from public.join_attempts where device_id = v_clean;
  get diagnostics v_joins = row_count;

  delete from public.crash_reports where device_id = v_clean;
  get diagnostics v_crashes = row_count;

  delete from public.feedback where device_id = v_clean;
  get diagnostics v_feedback = row_count;

  delete from public.app_sessions where device_id = v_clean;
  get diagnostics v_sessions = row_count;

  return jsonb_build_object(
    'show_logs_storage', v_storage_objects,
    'show_logs', v_show_logs,
    'beta_beat_events', v_beat_events,
    'beta_dsp_log', v_dsp_log,
    'beta_session_ratings', v_ratings,
    'beta_testers', v_testers,
    'join_attempts', v_joins,
    'crash_reports', v_crashes,
    'feedback', v_feedback,
    'app_sessions', v_sessions
  );
end;
$$;

revoke all on function public.delete_device_data(text) from public;
grant execute on function public.delete_device_data(text) to anon, authenticated, service_role;

create or replace function public.lookup_event_public(p_code text)
returns table (
  code text,
  name text,
  icon text,
  description text,
  starts_at timestamptz,
  ends_at timestamptz,
  venue text,
  city text,
  genre text,
  lineup text[],
  notices jsonb,
  is_locked boolean,
  has_pin boolean,
  max_guests integer,
  created_at timestamptz
)
language sql
security definer
stable
set search_path = public, pg_temp
as $$
  select
    e.code,
    e.name,
    e.icon,
    e.description,
    e.starts_at,
    e.ends_at,
    e.venue,
    e.city,
    e.genre,
    e.lineup,
    e.notices,
    e.is_locked,
    (e.pin is not null and e.pin <> '') as has_pin,
    e.max_guests,
    e.created_at
  from public.events e
  where upper(e.code) = upper(btrim(coalesce(p_code, '')))
  limit 1;
$$;

create or replace function public.verify_event_pin(p_code text, p_pin text)
returns boolean
language sql
security definer
stable
set search_path = public, pg_temp
as $$
  select exists(
    select 1
    from public.events e
    where upper(e.code) = upper(btrim(coalesce(p_code, '')))
      and coalesce(e.pin, '') <> ''
      and e.pin = coalesce(p_pin, '')
  );
$$;

revoke all on function public.lookup_event_public(text) from public;
grant execute on function public.lookup_event_public(text) to anon, authenticated;

revoke all on function public.verify_event_pin(text, text) from public;
grant execute on function public.verify_event_pin(text, text) to anon, authenticated;

-- Revoke broad anon SELECT across sensitive & telemetry tables.
drop policy if exists "anon can read events" on public.events;

drop policy if exists "app select crash_reports" on public.crash_reports;
drop policy if exists "app read crash_reports" on public.crash_reports;

drop policy if exists "app select feedback" on public.feedback;
drop policy if exists "app read feedback" on public.feedback;

drop policy if exists "app select join_attempts" on public.join_attempts;

drop policy if exists "app select beta_session_ratings" on public.beta_session_ratings;

drop policy if exists "app select app_sessions" on public.app_sessions;
drop policy if exists "app update app_sessions" on public.app_sessions;
drop policy if exists "app delete sessions" on public.app_sessions;
drop policy if exists "app insert app_sessions" on public.app_sessions;
drop policy if exists "app select own app_sessions" on public.app_sessions;
drop policy if exists "app insert own app_sessions" on public.app_sessions;
drop policy if exists "app update own app_sessions" on public.app_sessions;

create policy "app select own app_sessions"
  on public.app_sessions for select to authenticated, anon
  using (device_id = public.crowd_request_device_id());

create policy "app insert own app_sessions"
  on public.app_sessions for insert to authenticated, anon
  with check (device_id = public.crowd_request_device_id());

create policy "app update own app_sessions"
  on public.app_sessions for update to authenticated, anon
  using (device_id = public.crowd_request_device_id())
  with check (device_id = public.crowd_request_device_id());

drop policy if exists "app select beta_testers" on public.beta_testers;
drop policy if exists "app insert beta_testers" on public.beta_testers;
drop policy if exists "app update beta_testers" on public.beta_testers;
drop policy if exists "app select own beta_testers" on public.beta_testers;
drop policy if exists "app insert own beta_testers" on public.beta_testers;
drop policy if exists "app update own beta_testers" on public.beta_testers;

create policy "app select own beta_testers"
  on public.beta_testers for select to authenticated, anon
  using (device_id = public.crowd_request_device_id());

create policy "app insert own beta_testers"
  on public.beta_testers for insert to authenticated, anon
  with check (device_id = public.crowd_request_device_id());

create policy "app update own beta_testers"
  on public.beta_testers for update to authenticated, anon
  using (device_id = public.crowd_request_device_id())
  with check (device_id = public.crowd_request_device_id());

drop policy if exists "app select beta_dsp_log" on public.beta_dsp_log;
drop policy if exists "app insert beta_dsp_log" on public.beta_dsp_log;
drop policy if exists "app update beta_dsp_log" on public.beta_dsp_log;
drop policy if exists "app select own beta_dsp_log" on public.beta_dsp_log;
drop policy if exists "app insert own beta_dsp_log" on public.beta_dsp_log;
drop policy if exists "app update own beta_dsp_log" on public.beta_dsp_log;

create policy "app select own beta_dsp_log"
  on public.beta_dsp_log for select to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_dsp_log.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app insert own beta_dsp_log"
  on public.beta_dsp_log for insert to authenticated, anon
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_dsp_log.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app update own beta_dsp_log"
  on public.beta_dsp_log for update to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_dsp_log.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  )
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_dsp_log.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

drop policy if exists "app select beat_events" on public.beta_beat_events;
drop policy if exists "app insert beat_events" on public.beta_beat_events;
drop policy if exists "app update beat_events" on public.beta_beat_events;
drop policy if exists "app select own beta_beat_events" on public.beta_beat_events;
drop policy if exists "app insert own beta_beat_events" on public.beta_beat_events;
drop policy if exists "app update own beta_beat_events" on public.beta_beat_events;

create policy "app select own beta_beat_events"
  on public.beta_beat_events for select to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_beat_events.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app insert own beta_beat_events"
  on public.beta_beat_events for insert to authenticated, anon
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_beat_events.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app update own beta_beat_events"
  on public.beta_beat_events for update to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_beat_events.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  )
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = beta_beat_events.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

drop policy if exists "app select show_logs" on public.show_logs;
drop policy if exists "app insert show_logs" on public.show_logs;
drop policy if exists "app update show_logs" on public.show_logs;
drop policy if exists "app select own show_logs" on public.show_logs;
drop policy if exists "app insert own show_logs" on public.show_logs;
drop policy if exists "app update own show_logs" on public.show_logs;

create policy "app select own show_logs"
  on public.show_logs for select to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = show_logs.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app insert own show_logs"
  on public.show_logs for insert to authenticated, anon
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = show_logs.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

create policy "app update own show_logs"
  on public.show_logs for update to authenticated, anon
  using (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = show_logs.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  )
  with check (
    exists (
      select 1 from public.app_sessions s
      where s.session_id = show_logs.session_id
        and s.device_id = public.crowd_request_device_id()
    )
  );

update storage.buckets
   set file_size_limit = 2097152,
       allowed_mime_types = array['application/gzip', 'application/octet-stream']
 where id = 'show-logs';

drop policy if exists "app insert show-logs parts" on storage.objects;
create policy "app insert show-logs parts"
  on storage.objects for insert to authenticated, anon
  with check (
    bucket_id = 'show-logs'
    and name like '%.jsonl.gz'
    and char_length(name) <= 200
  );

-- -----------------------------------------------------------------------------
-- 2. MS-11: Group Session Correlation (app_sessions.group_session_id)
-- -----------------------------------------------------------------------------

alter table public.app_sessions
  add column if not exists group_session_id text;

create index if not exists idx_app_sessions_group_session_id
  on public.app_sessions (group_session_id)
  where group_session_id is not null;

-- -----------------------------------------------------------------------------
-- 3. Landing Waitlist: Table, INSERT-only RLS & Safe Aggregate Counter RPC
-- -----------------------------------------------------------------------------

create table if not exists public.waitlist (
  id          bigserial primary key,
  email       text not null,
  role        text not null default 'user',
  event_size  text,
  event_freq  text,
  shows_month text,
  created_at  timestamptz not null default now(),
  constraint waitlist_email_unique unique (email)
);

create index if not exists idx_waitlist_email on public.waitlist(email);

alter table public.waitlist enable row level security;

drop policy if exists "Anyone can count waitlist" on public.waitlist;
drop policy if exists "Anyone can join waitlist" on public.waitlist;

create policy "Anyone can join waitlist"
  on public.waitlist
  for insert
  to anon
  with check (
    length(trim(email)) >= 5
    and position('@' in email) > 1
  );

create or replace function public.get_waitlist_count()
returns bigint
language sql
security definer
set search_path = public, pg_temp
as $$
  select count(*) from public.waitlist;
$$;

revoke all on function public.get_waitlist_count() from public;
grant execute on function public.get_waitlist_count() to anon, authenticated;

-- -----------------------------------------------------------------------------
-- 4. Webapp Scale RPCs & Views: SECURITY DEFINER + Revoke Anon Direct Execution
-- -----------------------------------------------------------------------------

do $$
begin
  if to_regclass('public.version_config_quality') is not null then
    execute 'revoke all on table public.version_config_quality from public, anon';
  end if;
end $$;

do $$
declare
  proc_sig text;
begin
  for proc_sig in
    select p.oid::regprocedure::text
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in (
         'get_overview_stats',
         'get_distinct_session_filters',
         'get_version_show_quality',
         'get_version_visual_sample',
         'get_fleet_cohort_summary',
         'get_db_size_bytes'
       )
  loop
    execute format('alter function %s security definer set search_path = public, pg_temp', proc_sig);
    execute format('revoke all on function %s from public, anon', proc_sig);
    execute format('grant execute on function %s to authenticated, service_role', proc_sig);
  end loop;
end $$;
