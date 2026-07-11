-- Public-launch black-box telemetry
-- Run once. Adds device/audio context columns to app_sessions, per-window
-- frame metrics to beta_dsp_log, seeds remote_config tiering flags, and
-- extends the session_quality view with report v3 fields.
--
-- Tiering model:
--   Tier 0 (every session): app_sessions row + events JSONB + report v3 + crashes.
--   Tier 1 (heavy: beta_dsp_log + beta_beat_events) uploaded iff
--     telemetry_heavy_enabled && (anomaly || sampled || beta opt-in).
--   telemetry_tier: 0 = light only, 1 = heavy uploaded.
--   heavy_reasons: why heavy was uploaded, e.g. {sampled,freeze,soft_reset}.

-- ── app_sessions: device + audio context, tier bookkeeping ──────────────────

ALTER TABLE app_sessions
  ADD COLUMN IF NOT EXISTS manufacturer       TEXT,
  ADD COLUMN IF NOT EXISTS api_level          INT,
  ADD COLUMN IF NOT EXISTS audio_sample_rate  INT,
  ADD COLUMN IF NOT EXISTS audio_buffer_size  INT,
  ADD COLUMN IF NOT EXISTS audio_source       TEXT,
  ADD COLUMN IF NOT EXISTS telemetry_tier     SMALLINT,
  ADD COLUMN IF NOT EXISTS heavy_reasons      TEXT[];

-- ── beta_dsp_log: per-2s-window frame render metrics ────────────────────────

ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS frame_p95_ms   REAL[],
  ADD COLUMN IF NOT EXISTS frame_drop_pct REAL[];

-- ── remote_config: tiering flags (all switchable without an app release) ────

INSERT INTO remote_config (key, value) VALUES
  ('telemetry_heavy_enabled', 'true'),
  ('telemetry_sample_pct',    '100'),
  ('telemetry_pause_flush',   'true')
ON CONFLICT (key) DO NOTHING;

-- ── Indexes ─────────────────────────────────────────────────────────────────

CREATE INDEX IF NOT EXISTS idx_app_sessions_heavy_uploaded
  ON app_sessions USING btree ((report->'tier'->>'heavy_uploaded'));

CREATE INDEX IF NOT EXISTS idx_app_sessions_telemetry_tier
  ON app_sessions USING btree (telemetry_tier);

-- ── session_quality view: add report v3 fields ──────────────────────────────

CREATE OR REPLACE VIEW session_quality AS
SELECT
  session_id,
  app_version,
  role,
  started_at,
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
  (report->'meta'->>'beat_event_n')::int           AS beat_event_n,
  -- v3 additions (NULL for v2 reports)
  (report->>'v')::int                              AS report_version,
  jsonb_array_length(COALESCE(report->'findings', '[]'::jsonb)) AS finding_n,
  (report->'tier'->>'heavy_uploaded')::boolean     AS heavy_uploaded,
  report->'device'->>'manufacturer'                AS r_manufacturer,
  (report->'perf'->>'frame_drop_pct')::float       AS r_frame_drop_pct
FROM app_sessions
WHERE report IS NOT NULL;
