-- Join attempts + schema fixes migration
-- Run once in the Supabase SQL editor.
--
-- 1. join_attempts — group-join funnel telemetry. Until now join
--    attempt/success/failure only went to PostHog, so the web dashboard
--    could not see WHY users fail to join a group. One row per completed
--    join attempt (outcome known: success / reject reason / timeout /
--    no_network), inserted fire-and-forget by the mobile app.
-- 2. crash_reports.session_id type fix — was declared uuid referencing
--    app_sessions(id), but app_sessions has no id column (PK is
--    session_id text), so the FK never worked and crashes could not be
--    reliably joined to sessions.
-- 3. Missing indexes on app_sessions for dashboard time-range and
--    per-device queries.

-- ── 1. join_attempts ────────────────────────────────────────────────────────

create table if not exists public.join_attempts (
  id          bigserial   primary key,
  device_id   text        not null,
  event_code  text        null,
  method      text        not null,  -- 'qr' | 'code' | 'nearby'
  result      text        not null,  -- 'success' | 'wrong_pin' | 'not_found' | 'full'
                                     -- | 'late_join' | 'qr_only' | 'rejected'
                                     -- | 'timeout' | 'no_network'
  success     boolean     not null default false,
  latency_ms  integer     null,      -- tap-to-outcome duration
  transport   text        null,      -- 'nan' | 'udp' (success only)
  app_version text        not null,
  platform    text        not null check (platform in ('android', 'ios')),
  created_at  timestamptz not null default now()
);

create index if not exists idx_join_attempts_created_at
  on public.join_attempts (created_at desc);

create index if not exists idx_join_attempts_event_code
  on public.join_attempts (event_code);

alter table public.join_attempts enable row level security;

drop policy if exists "app insert join_attempts" on public.join_attempts;
create policy "app insert join_attempts"
  on public.join_attempts for insert to anon with check (true);

-- Dashboard reads with the anon key (same model as beta_dsp_log).
drop policy if exists "app select join_attempts" on public.join_attempts;
create policy "app select join_attempts"
  on public.join_attempts for select to anon using (true);

comment on table public.join_attempts is
  'Group-join funnel: one row per join attempt outcome. Inserted by mobile app via SupabaseService.sendJoinAttempt().';

-- ── 2. crash_reports.session_id fix (uuid → text, working FK) ──────────────

alter table public.crash_reports
  drop constraint if exists crash_reports_session_id_fkey;

alter table public.crash_reports
  alter column session_id type text using session_id::text;

-- Null out orphans so the FK can attach (crashes whose session row was
-- deleted or never created).
update public.crash_reports c
   set session_id = null
 where session_id is not null
   and not exists (
     select 1 from public.app_sessions s where s.session_id = c.session_id
   );

alter table public.crash_reports
  add constraint crash_reports_session_id_fkey
  foreign key (session_id) references public.app_sessions(session_id)
  on delete set null;

-- ── 3. Missing app_sessions indexes ────────────────────────────────────────

create index if not exists idx_app_sessions_started_at
  on public.app_sessions (started_at desc);

create index if not exists idx_app_sessions_device_id
  on public.app_sessions (device_id);
