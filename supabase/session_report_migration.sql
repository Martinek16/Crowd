-- Session quality report column
-- Run once. Adds a JSONB `report` column to app_sessions for post-session
-- quality analysis. The column is nullable — older sessions have no report.
--
-- Report structure (v2):
-- {
--   "v": 2,
--   "app_version": "1.0.7",
--   "duration_s": 1800,
--   "role": "solo",
--   "venue": "moderate",
--   "score": 74,                  -- 0-100 composite quality score
--   "audio_input": {
--     "avg_rms": 0.142,
--     "avg_rms_db": -16.9,
--     "silence_pct": 0.031,
--     "clarity_score": 0.783,     -- fraction of beats with OSF > 0.60
--     "bass_ratio": 0.421,
--     "snr_est": 23.6,
--     "level": "MODERATE"         -- QUIET / MODERATE / LOUD
--   },
--   "beat": {
--     "good_ratio": 0.619,
--     "good_beats": 1842,
--     "total_beats": 2975,
--     "avg_bpm_conf": 0.712,
--     "high_conf_pct": 0.681,
--     "low_conf_pct": 0.087,
--     "avg_bpm": 124.3,
--     "freeze_pct": 0.024,
--     "osf_avg": 0.487,
--     "osf_max_avg": 0.891
--   },
--   "lock": {
--     "locked_pct": 0.841,
--     "drifting_pct": 0.112,
--     "searching_pct": 0.047,
--     "swaps_total": 4321,
--     "freeze_escapes": 12,
--     "quality": "EXCELLENT"      -- EXCELLENT / GOOD / FAIR / POOR
--   },
--   "meta": {
--     "snapshot_n": 2700,
--     "beat_event_n": 2975
--   }
-- }

ALTER TABLE app_sessions
  ADD COLUMN IF NOT EXISTS report JSONB;

-- Index for filtering by score or lock quality in the webapp
CREATE INDEX IF NOT EXISTS idx_app_sessions_report_score
  ON app_sessions USING btree ((report->>'score'));

CREATE INDEX IF NOT EXISTS idx_app_sessions_report_lock
  ON app_sessions USING btree ((report->'lock'->>'quality'));

-- Convenience view: sessions with key report fields as columns
CREATE OR REPLACE VIEW session_quality AS
SELECT
  session_id,
  app_version,
  role,
  created_at,
  duration_s,
  (report->>'score')::int                          AS quality_score,
  report->'audio_input'->>'level'                  AS audio_level,
  (report->'audio_input'->>'avg_rms_db')::float    AS avg_rms_db,
  (report->'audio_input'->>'silence_pct')::float   AS silence_pct,
  (report->'audio_input'->>'clarity_score')::float AS clarity_score,
  (report->'beat'->>'good_ratio')::float           AS good_ratio,
  (report->'beat'->>'avg_bpm_conf')::float         AS avg_bpm_conf,
  (report->'beat'->>'avg_bpm')::float              AS avg_bpm,
  (report->'beat'->>'freeze_pct')::float           AS freeze_pct,
  (report->'lock'->>'locked_pct')::float           AS locked_pct,
  report->'lock'->>'quality'                       AS lock_quality,
  (report->'meta'->>'beat_event_n')::int           AS beat_event_n
FROM app_sessions
WHERE report IS NOT NULL;
