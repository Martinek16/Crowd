-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — RLS policies for org tables (Anonymous Auth)
-- Run AFTER: org_events_migration.sql
-- Prerequisite: Anonymous Auth enabled in Supabase Dashboard → Auth → Providers
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Each device signs in anonymously via signInAnonymously() in SupabaseService.
-- auth.uid() returns that device's stable UUID, which matches device_id columns.
-- org_sessions / org_session_logs have no device_id — ownership is via JOIN.
-- ═══════════════════════════════════════════════════════════════════════════

-- 1. org_events — device_id column directly on table ─────────────────────────
alter table org_events enable row level security;

create policy "org_events: owner all"
  on org_events for all
  using  (device_id = auth.uid()::text)
  with check (device_id = auth.uid()::text);


-- 2. org_sessions — ownership via JOIN on org_events ──────────────────────────
alter table org_sessions enable row level security;

create policy "org_sessions: owner select"
  on org_sessions for select
  using (exists (
    select 1 from org_events
    where org_events.id = org_sessions.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_sessions: owner insert"
  on org_sessions for insert
  with check (exists (
    select 1 from org_events
    where org_events.id = org_sessions.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_sessions: owner update"
  on org_sessions for update
  using (exists (
    select 1 from org_events
    where org_events.id = org_sessions.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_sessions: owner delete"
  on org_sessions for delete
  using (exists (
    select 1 from org_events
    where org_events.id = org_sessions.event_id
      and org_events.device_id = auth.uid()::text
  ));


-- 3. org_session_logs — ownership via JOIN on org_events ──────────────────────
alter table org_session_logs enable row level security;

create policy "org_session_logs: owner select"
  on org_session_logs for select
  using (exists (
    select 1 from org_events
    where org_events.id = org_session_logs.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_session_logs: owner insert"
  on org_session_logs for insert
  with check (exists (
    select 1 from org_events
    where org_events.id = org_session_logs.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_session_logs: owner update"
  on org_session_logs for update
  using (exists (
    select 1 from org_events
    where org_events.id = org_session_logs.event_id
      and org_events.device_id = auth.uid()::text
  ));

create policy "org_session_logs: owner delete"
  on org_session_logs for delete
  using (exists (
    select 1 from org_events
    where org_events.id = org_session_logs.event_id
      and org_events.device_id = auth.uid()::text
  ));
