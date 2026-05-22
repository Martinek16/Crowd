-- Crash reports table
-- Run once. Stores Flutter + platform crash stack traces sent from the app
-- via SupabaseService.sendCrashReport (called from FlutterError.onError and
-- PlatformDispatcher.instance.onError in lib/main.dart).
--
-- PostHog receives only the error message; full stack trace is stored here
-- so we can debug crashes without exposing sensitive data to a 3rd party.

create table if not exists public.crash_reports (
  id            bigserial primary key,
  device_id     text        not null,
  session_id    uuid        null references public.app_sessions(id) on delete set null,
  screen        text        not null,
  error         text        not null,
  stack_trace   text        not null,
  app_version   text        not null,
  platform      text        not null check (platform in ('android', 'ios')),
  device_model  text        null,
  os_version    text        null,
  created_at    timestamptz not null default now()
);

-- Indexes for the most common dashboard queries:
--   1) "show me crashes for app version X"
--   2) "show me recent crashes"
--   3) "group crashes by error message" (dedup)
create index if not exists crash_reports_app_version_idx
  on public.crash_reports (app_version, created_at desc);

create index if not exists crash_reports_created_at_idx
  on public.crash_reports (created_at desc);

create index if not exists crash_reports_error_idx
  on public.crash_reports (error);

create index if not exists crash_reports_device_id_idx
  on public.crash_reports (device_id, created_at desc);

-- Row-Level Security: app inserts via the anon key, but nobody (anon or
-- authenticated end-user) should be able to read other devices' crashes.
-- Service role bypasses RLS, so the dashboard / SQL editor works as expected.
alter table public.crash_reports enable row level security;

drop policy if exists "anon can insert crash reports" on public.crash_reports;
create policy "anon can insert crash reports"
  on public.crash_reports
  for insert
  to anon, authenticated
  with check (true);

-- No SELECT/UPDATE/DELETE policies for anon — only service role can read.

-- Convenience view: crashes grouped by error message + app version, with
-- a count and last-seen timestamp. Useful as a "top crashes" dashboard.
create or replace view public.crash_reports_summary as
select
  app_version,
  platform,
  error,
  count(*)                 as occurrences,
  count(distinct device_id) as affected_devices,
  min(created_at)          as first_seen,
  max(created_at)          as last_seen
from public.crash_reports
group by app_version, platform, error
order by max(created_at) desc;

comment on table public.crash_reports is
  'Flutter / platform crash stack traces. Inserted by mobile app via SupabaseService.sendCrashReport().';
comment on view public.crash_reports_summary is
  'Top-crashes dashboard: error message grouped by app_version + platform with occurrence + device counts.';
