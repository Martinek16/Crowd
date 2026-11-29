-- =============================================================================
-- MS-11 — Group Session Correlation (`group_session_id` on app_sessions)
-- Date: 2026-11-29
-- =============================================================================

alter table public.app_sessions
  add column if not exists group_session_id text;

create index if not exists idx_app_sessions_group_session_id
  on public.app_sessions (group_session_id)
  where group_session_id is not null;
