-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Cascade delete migration for app_sessions
-- Paste in Supabase → SQL Editor → Run
-- ═══════════════════════════════════════════════════════════════════════════
--
-- Problem
--   Deleting a row in app_sessions failed with:
--     update or delete on table "app_sessions" violates foreign key constraint
--     "beta_dsp_log_session_id_fkey" on table "beta_dsp_log"
--
-- Root cause
--   1. Child tables (beta_dsp_log, beta_beat_events, beta_session_ratings,
--      feedback) reference app_sessions(session_id) WITHOUT ON DELETE CASCADE.
--   2. Child tables had INSERT/UPDATE/SELECT RLS policies for anon, but NO
--      DELETE policy, so the webapp's `from('beta_dsp_log').delete()` was
--      silently filtered (0 rows deleted, no error) before the parent
--      app_sessions delete attempted to fire — which then failed on the FK.
--   3. Past manual deletes on app_sessions left orphan rows in child tables
--      (session_id present in child, missing in parent). Re-adding the FK
--      with PostgreSQL's default validation refuses to attach until those
--      orphans are removed.
--
-- Fix
--   • Wrap everything in one transaction.
--   • Delete orphan rows from each child table.
--   • Recreate each child FK with ON DELETE CASCADE so future deletes of an
--     app_sessions row automatically clean up child rows.
--   • Webapp delete code is simplified to a single DELETE on app_sessions
--     (see app/(analytics)/sessions/page.tsx).
--   • DELETE RLS policies are NOT required on child tables — the cascade is
--     executed by the database engine, not by the anon role.
-- ═══════════════════════════════════════════════════════════════════════════

BEGIN;

-- ── 0. One-time orphan cleanup ───────────────────────────────────────────────
-- Remove child rows whose session_id no longer exists in app_sessions.
-- Without this, re-adding the FK fails with 23503 because PostgreSQL
-- validates existing data when attaching a foreign-key constraint.

DELETE FROM beta_dsp_log
 WHERE session_id NOT IN (SELECT session_id FROM app_sessions);

DELETE FROM beta_beat_events
 WHERE session_id NOT IN (SELECT session_id FROM app_sessions);

DELETE FROM beta_session_ratings
 WHERE session_id NOT IN (SELECT session_id FROM app_sessions);

-- feedback.session_id is nullable — null out broken references instead of
-- deleting the row (user-written feedback is more valuable than the session).
UPDATE feedback
   SET session_id = NULL
 WHERE session_id IS NOT NULL
   AND session_id NOT IN (SELECT session_id FROM app_sessions);

-- ── 1. beta_dsp_log ──────────────────────────────────────────────────────────
ALTER TABLE beta_dsp_log
  DROP CONSTRAINT IF EXISTS beta_dsp_log_session_id_fkey;

ALTER TABLE beta_dsp_log
  ADD CONSTRAINT beta_dsp_log_session_id_fkey
  FOREIGN KEY (session_id)
  REFERENCES app_sessions(session_id)
  ON DELETE CASCADE;

-- ── 2. beta_beat_events ──────────────────────────────────────────────────────
ALTER TABLE beta_beat_events
  DROP CONSTRAINT IF EXISTS beta_beat_events_session_id_fkey;

ALTER TABLE beta_beat_events
  ADD CONSTRAINT beta_beat_events_session_id_fkey
  FOREIGN KEY (session_id)
  REFERENCES app_sessions(session_id)
  ON DELETE CASCADE;

-- ── 3. beta_session_ratings ──────────────────────────────────────────────────
ALTER TABLE beta_session_ratings
  DROP CONSTRAINT IF EXISTS beta_session_ratings_session_id_fkey;

ALTER TABLE beta_session_ratings
  ADD CONSTRAINT beta_session_ratings_session_id_fkey
  FOREIGN KEY (session_id)
  REFERENCES app_sessions(session_id)
  ON DELETE CASCADE;

-- ── 4. feedback (session_id is nullable — use SET NULL so feedback survives) ─
-- Feedback is more valuable than the session itself (a user wrote a complaint
-- about a specific session). Keep the feedback row but null out the FK.
ALTER TABLE feedback
  DROP CONSTRAINT IF EXISTS feedback_session_id_fkey;

ALTER TABLE feedback
  ADD CONSTRAINT feedback_session_id_fkey
  FOREIGN KEY (session_id)
  REFERENCES app_sessions(session_id)
  ON DELETE SET NULL;

COMMIT;

-- ── 5. Verify constraints are in place ───────────────────────────────────────
-- Run this read-only block separately to confirm the cascade is wired up:
--
--   SELECT
--     tc.table_name,
--     kcu.column_name,
--     rc.delete_rule
--   FROM information_schema.referential_constraints rc
--   JOIN information_schema.table_constraints tc
--     ON tc.constraint_name = rc.constraint_name
--   JOIN information_schema.key_column_usage kcu
--     ON kcu.constraint_name = rc.constraint_name
--   WHERE tc.constraint_name IN (
--     'beta_dsp_log_session_id_fkey',
--     'beta_beat_events_session_id_fkey',
--     'beta_session_ratings_session_id_fkey',
--     'feedback_session_id_fkey'
--   );
--
-- Expected:
--   beta_dsp_log         | session_id | CASCADE
--   beta_beat_events     | session_id | CASCADE
--   beta_session_ratings | session_id | CASCADE
--   feedback             | session_id | SET NULL
