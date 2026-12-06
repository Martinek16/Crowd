-- =============================================================================
-- Hotfix: GDPR Storage Erasure via Purge Queue + Scale RPC/View Hardening
-- Date: 2026-12-06
--
-- Hosted Supabase Storage v2+ blocks direct SQL `DELETE FROM storage.objects`
-- (`42501: Direct deletion from storage tables is not allowed. Use the Storage API instead.`).
-- `delete_device_data()` queues Storage object names into `gdpr_storage_purge_queue`
-- and deletes all relational user/device rows synchronously, while
-- `tools/purge_gdpr_storage.py` or `/api/gdpr-purge` deletes queued Storage objects
-- through the official Storage HTTP API.
-- =============================================================================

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

-- Harden telemetry views & scale RPCs regardless of historical parameter types.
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
