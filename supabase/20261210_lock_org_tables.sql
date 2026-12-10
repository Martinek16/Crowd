-- =============================================================================
-- Lock the org_* tables before the 1.0.0 public release (work/issue-101.md)
-- Date: 2026-12-10
-- =============================================================================
--
-- Measured 2026-12-10 against production (imnamasuyayjhpnujrdj):
--   * org_events, org_presets, org_sessions, org_session_logs, org_users have
--     RLS on, but every policy is `using (true)` / `with check (true)` for
--     anon + authenticated (bootstrap.sql), and anon still holds ALL table
--     privileges (20260914_anon_privileges.sql was never applied there).
--     Anyone holding the anon key — it ships inside every APK — could read,
--     insert, update and delete these rows.
--   * All five tables hold 0 rows. No view and no public function reads them.
--
-- Who uses them:
--   * Mobile app: only SupabaseService.validateOrgUsername (SELECT org_users),
--     which has no caller since the org entry was disabled. If it ever runs it
--     fails closed (returns false) — the intended behaviour without a backend.
--     The debug-only schema probe sees 42501, not "missing", so stays quiet.
--   * Webapp (crowd-webapp): no code path touches org_*; it uses the
--     service-role key, which bypasses RLS anyway.
--
-- Design (same shape as 20261128_stage4_rls_and_gdpr.sql): drop the permissive
-- policies and revoke the privileges, so a request fails loudly (42501)
-- instead of silently matching. RLS stays enabled; service_role keeps access.
-- When the org feature ships, it gets scoped policies in its own migration.

begin;

drop policy if exists "anon read own org_events"   on public.org_events;
drop policy if exists "anon insert own org_events" on public.org_events;
drop policy if exists "anon update own org_events" on public.org_events;
drop policy if exists "anon delete own org_events" on public.org_events;
drop policy if exists "anon all org_presets"       on public.org_presets;
drop policy if exists "anon all org_sessions"      on public.org_sessions;
drop policy if exists "anon all org_session_logs"  on public.org_session_logs;
drop policy if exists "anon can validate username" on public.org_users;

alter table public.org_events       enable row level security;
alter table public.org_presets      enable row level security;
alter table public.org_sessions     enable row level security;
alter table public.org_session_logs enable row level security;
alter table public.org_users        enable row level security;

revoke all on table
  public.org_events,
  public.org_presets,
  public.org_sessions,
  public.org_session_logs,
  public.org_users
from public, anon, authenticated;

grant all on table
  public.org_events,
  public.org_presets,
  public.org_sessions,
  public.org_session_logs,
  public.org_users
to service_role;

commit;

-- ── Verify (expect 0 policies and no anon/authenticated privileges) ─────────
-- select tablename, policyname from pg_policies
--   where schemaname = 'public' and tablename like 'org\_%';
-- select table_name, grantee, privilege_type from information_schema.role_table_grants
--   where table_schema = 'public' and table_name like 'org\_%'
--     and grantee in ('anon', 'authenticated');

-- ── Rollback (restores the open state of bootstrap.sql) ─────────────────────
-- begin;
--   grant all on table public.org_events, public.org_presets, public.org_sessions,
--     public.org_session_logs, public.org_users to anon, authenticated;
--   create policy "anon read own org_events"   on public.org_events for select to authenticated, anon using (true);
--   create policy "anon insert own org_events" on public.org_events for insert to authenticated, anon with check (true);
--   create policy "anon update own org_events" on public.org_events for update to authenticated, anon using (true) with check (true);
--   create policy "anon delete own org_events" on public.org_events for delete to authenticated, anon using (true);
--   create policy "anon all org_presets"      on public.org_presets      for all to authenticated, anon using (true) with check (true);
--   create policy "anon all org_sessions"     on public.org_sessions     for all to authenticated, anon using (true) with check (true);
--   create policy "anon all org_session_logs" on public.org_session_logs for all to authenticated, anon using (true) with check (true);
--   create policy "anon can validate username" on public.org_users for select to public using (true);
-- commit;
