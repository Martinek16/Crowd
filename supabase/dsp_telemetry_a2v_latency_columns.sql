-- Audio-to-visual (A2V) latency telemetry columns for beta_dsp_log.
-- Run in Supabase SQL Editor after deploying the app build that sends these fields.
--
-- These measure the perceived "swap lags slightly behind the beat" delay. The
-- device already samples (nowMs - audioFrameTimestamp) per swap and aggregates
-- per 2s window; until now the values were used only on-device (DspLearner) and
-- never persisted. The app build pairing with this migration forwards them.
--
--   a2v_lat_avg_ms  : mean audio-to-visual latency per 2s window (ms, real[])
--   a2v_lat_max_ms  : peak audio-to-visual latency per 2s window (ms, real[])
--   a2v_lat_samples : number of latency samples per 2s window (integer[])
--
-- Safe to run even if columns already exist — IF NOT EXISTS guards duplicates.
ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS a2v_lat_avg_ms  real[]    NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS a2v_lat_max_ms  real[]    NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS a2v_lat_samples integer[] NOT NULL DEFAULT '{}';
