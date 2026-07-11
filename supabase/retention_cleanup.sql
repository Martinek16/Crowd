-- ═══════════════════════════════════════════════════════════════════════════
-- Crowd — Retention cleanup (run manually when the storage banner appears,
-- or roughly once a month). Paste in Supabase → SQL Editor → Run.
--
-- Safe to re-run any time. Requires app_sessions_cascade_delete.sql to have
-- been applied (beta_* tables cascade when their app_sessions row is deleted).
--
-- Retention policy:
--   • Heavy beta arrays (beta_dsp_log, beta_beat_events)  → 60 days
--   • beat_sample bulk inside app_sessions.events         → 60 days
--   • crash_reports, join_attempts                        → 90 days
--   • Whole sessions (app_sessions + cascaded children)   → 180 days
-- Adjust the intervals below if you want to keep more/less.
-- ═══════════════════════════════════════════════════════════════════════════

BEGIN;

-- 1. Heavy DSP / beat arrays older than 60 days (biggest space consumers)
DELETE FROM beta_dsp_log d
 USING app_sessions s
 WHERE d.session_id = s.session_id
   AND s.started_at < now() - interval '60 days';

DELETE FROM beta_beat_events b
 USING app_sessions s
 WHERE b.session_id = s.session_id
   AND s.started_at < now() - interval '60 days';

-- 2. Trim beat_sample events (10 s cadence — the bulk of the JSONB timeline)
--    from sessions older than 60 days. Milestone events (session_start,
--    effect_change, session_end, errors…) are kept, so graphs still work.
UPDATE app_sessions
   SET events = (
         SELECT coalesce(jsonb_agg(e), '[]'::jsonb)
           FROM jsonb_array_elements(events) e
          WHERE e->>'e' <> 'beat_sample'
       )
 WHERE started_at < now() - interval '60 days'
   AND events IS NOT NULL
   AND jsonb_array_length(events) > 0;

-- 3. Diagnostic logs older than 90 days
DELETE FROM crash_reports WHERE created_at < now() - interval '90 days';
DELETE FROM join_attempts WHERE created_at < now() - interval '90 days';

-- 4. Whole sessions older than 180 days.
--    Cascades: beta_dsp_log / beta_beat_events / beta_session_ratings deleted,
--    feedback.session_id and crash_reports.session_id set to NULL (rows kept).
DELETE FROM app_sessions WHERE started_at < now() - interval '180 days';

COMMIT;

-- Note: PostgreSQL reclaims the freed space in the background (autovacuum);
-- the dashboard size number can take a while to drop after cleanup.
