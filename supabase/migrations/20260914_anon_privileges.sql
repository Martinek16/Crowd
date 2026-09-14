-- Lock down the `anon` role — privileges only, no schema and no policy rewrite.
--
-- Why: the anon key is compiled into the APK (dart_defines SUPABASE_KEY) and is
-- also what the analytics dashboard uses from the browser. Measured 2026-09-14
-- against the production project: that key could INSERT, UPDATE and DELETE on
-- every base table, proven with an insert -> update -> delete cycle on a probe
-- row (the row was removed and verified gone).
--
-- Why this file only touches GRANTs:
--
--   bootstrap.sql already enables RLS on every table and creates the policies.
--   Most of them are written `to authenticated, anon` — a single policy object
--   serving both roles. Dropping those to narrow anon would silently strip
--   `authenticated` as well. Privileges are per-role and cut cleanly, so the
--   whole goal is reachable with GRANT/REVOKE alone:
--
--     * a missing POLICY makes DELETE affect zero rows and return HTTP 204,
--       which reads as success;
--     * a missing GRANT makes it fail loudly with 42501.
--
--   So after this migration the permissive policies below still exist, but for
--   anon they are unreachable — there is no privilege left for them to filter.
--   They stay in place because `authenticated` still needs them.
--
-- Two policies are dropped anyway, because leaving them would be a lie about
-- what the system allows:
--     "app delete sessions"            (app_sessions, delete, anon only)
--     "anon insert dsp_version_config" is kept — the release app needs it.
--
-- Who writes what (audited in the Flutter repo: lib/core/supabase_service.dart,
-- lib/features/org_event/org_event_repository.dart):
--
--   app_sessions          INSERT + UPDATE  release  (update = session close,
--                                                    progress patch, battery)
--   beta_dsp_log          UPSERT           release  (onConflict session_id)
--   beta_beat_events      UPSERT           release  (onConflict session_id)
--   beta_testers          UPSERT           release  (onConflict device_id)
--   dsp_version_config    UPSERT           release  (every visualizer start)
--   crash_reports         INSERT           release
--   feedback              INSERT           release
--   join_attempts         INSERT           release
--   beta_session_ratings  INSERT           release
--   org_events            INSERT/UPDATE/DELETE  NOT shipped — the 10-tap entry
--   org_sessions          INSERT/UPDATE         is disabled in home_screen.dart
--   org_session_logs      INSERT                (_orgEntryEnabled = false)
--   org_presets           unused by the app today
--   org_users, events, remote_config, dsp_config   SELECT only
--
-- PostgREST upsert is INSERT ... ON CONFLICT DO UPDATE and needs both
-- privileges — that is the whole reason UPDATE survives on five tables.
--
-- SELECT is deliberately left untouched except on the two tables holding
-- personal data, so the "same row counts before and after" checks cannot move.

begin;

-- ── 1. Take away every write privilege anon has ─────────────────────────────
-- Covers base tables and views alike, including any table added since.
revoke insert, update, delete, truncate, references, trigger
  on all tables in schema public from anon;

-- Future tables created by the migration owner must not hand anon writes back.
alter default privileges in schema public
  revoke insert, update, delete on tables from anon;

-- ── 2. Hand back exactly the release write paths ────────────────────────────
grant insert on table
  public.app_sessions,
  public.beta_beat_events,
  public.beta_dsp_log,
  public.beta_session_ratings,
  public.beta_testers,
  public.crash_reports,
  public.dsp_version_config,
  public.feedback,
  public.join_attempts
to anon;

-- UPDATE on exactly five tables. Removing any of these stops telemetry:
-- app_sessions never gets ended_at/duration_s/report, and the four upserts
-- cannot resolve their conflict.
grant update on table
  public.app_sessions,
  public.beta_beat_events,
  public.beta_dsp_log,
  public.beta_testers,
  public.dsp_version_config
to anon;

-- DELETE: nowhere. No release path deletes anything.

-- join_attempts.id is bigserial; INSERT needs the sequence.
grant usage, select on sequence public.join_attempts_id_seq to anon;

-- ── 3. Personal data: remove read access ────────────────────────────────────
-- feedback carries free text plus a contact e-mail; beta_testers carries device
-- fingerprints. The app only ever writes them, so this costs the app nothing.
-- The dashboard reads them through a server-side route with the service-role key.
revoke select on table public.feedback, public.beta_testers from anon;

-- These policies would still match if the privilege ever came back; drop the
-- read halves so the intent is visible in the catalogue too.
drop policy if exists "app select feedback"      on public.feedback;
drop policy if exists "app read feedback"        on public.feedback;
drop policy if exists "app select beta_testers"  on public.beta_testers;

-- ── 4. Drop the one policy that advertises anon deletion ────────────────────
drop policy if exists "app delete sessions" on public.app_sessions;

-- org_events deletion stays in the catalogue but is unreachable without the
-- privilege. Uncomment ONLY together with the grant below, and only once the
-- org feature ships (_orgEntryEnabled = true in home_screen.dart):
--
--   grant insert, update, delete on table public.org_events to anon;
--   grant insert, update on table public.org_sessions to anon;
--   grant insert on table public.org_session_logs to anon;
--
-- The matching policies already exist in bootstrap.sql:
--   "anon insert own org_events" / "anon update own org_events" /
--   "anon delete own org_events" / "anon all org_sessions" /
--   "anon all org_session_logs"

-- ── 5. Untouched on purpose ─────────────────────────────────────────────────
-- SELECT on remote_config, dsp_config, events, org_users, and on the views
-- device_summary / version_config_quality is exactly as before. RLS state and
-- every remaining policy are unchanged, so `authenticated` keeps what it had.
--
-- Note for whoever reads this next: the dsp_config read policy is
-- `using (active = true)`, so anon sees only the active row. That stays.

commit;

-- ── Rollback ────────────────────────────────────────────────────────────────
-- begin;
--   grant insert, update, delete on all tables in schema public to anon;
--   grant select on table public.feedback, public.beta_testers to anon;
--   alter default privileges in schema public grant insert, update, delete on tables to anon;
--   create policy "app delete sessions" on public.app_sessions for delete to anon using (true);
--   create policy "app select feedback" on public.feedback for select to anon using (true);
--   create policy "app read feedback" on public.feedback for select to public using (true);
--   create policy "app select beta_testers" on public.beta_testers for select to authenticated, anon using (true);
-- commit;
