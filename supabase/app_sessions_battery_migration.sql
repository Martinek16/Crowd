-- Migration: add battery / power-telemetry columns to app_sessions.
-- Run once. These columns are written by SupabaseService.insertAppSession
-- (battery_start) and SupabaseService.patchSessionBattery (the rest).
--
-- ROOT CAUSE THIS FIXES: insertAppSession started writing `battery_start`
-- without this column existing in the schema. PostgREST rejects an insert that
-- references an unknown column, so the whole app_sessions row was never
-- created — and because beta_dsp_log / beta_beat_events / session-event updates
-- all key off that session row, NOTHING was logged for the session. Applying
-- this migration restores all session logging.
--
--   * battery_start         — battery level 0..1 at session start.
--   * battery_end           — battery level 0..1 at session end.
--   * battery_drain_pct_hr  — normalised drain rate %/hr (null if session < 1 min).
--   * thermal_peak          — highest thermal state name: nominal/fair/serious/critical.
--   * low_power_mode        — true if low-power mode was active at any sample.

ALTER TABLE app_sessions
  ADD COLUMN IF NOT EXISTS battery_start        DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS battery_end          DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS battery_drain_pct_hr DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS thermal_peak         TEXT,
  ADD COLUMN IF NOT EXISTS low_power_mode        BOOLEAN;

-- Per-window battery/thermal time-series on beta_dsp_log. Unlike the columns
-- above these do NOT block logging (sendBetaDspBatch falls back to a layout
-- that omits them), but without these columns the per-window battery_pct /
-- thermal arrays are silently dropped. Add them so the full payload upserts.
--   * battery_pct — battery level 0..1 per 2-s window (null before first sample).
--   * thermal     — thermal index 0=nominal..3=critical per window.
ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS battery_pct REAL[],
  ADD COLUMN IF NOT EXISTS thermal     SMALLINT[];
