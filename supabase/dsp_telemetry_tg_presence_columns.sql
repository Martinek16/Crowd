-- v1.2.7 telemetry columns for beta_dsp_log.
-- Run in Supabase SQL Editor BEFORE deploying the app build that sends these
-- fields (the full-payload upsert fails on unknown columns and falls back to
-- the v2 layout, silently dropping the new channels).
--
-- These four channels have been collected per 2 s window since v1.0.2
-- (beta_telemetry_service.dart) but were never included in the upload payload
-- — the version report showed "no telemetry" for TransientGuard and Presence.
--
--   tg_rejects     : transient-guard rejected onsets per 2s window (integer)
--   presence_avg   : mean acoustic presence 0..1 per 2s window (real);
--                    presence < 0.60 means presence-damping was active
--   bass_ratio_avg : spectral kick classifier, avg bass ratio 0..1 per window
--                    (> 0.30 kick-dominated, < 0.18 clap/broadband-dominated)
--   force_swaps    : forced (watchdog/liveness) swaps per 2s window (integer)

ALTER TABLE beta_dsp_log
  ADD COLUMN IF NOT EXISTS tg_rejects     integer[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS presence_avg   real[]    NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS bass_ratio_avg real[]    NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS force_swaps    integer[] NOT NULL DEFAULT '{}';

-- v1.2.7 remote-config carryover. The app auto-upserts its own
-- dsp_version_config row on first session, but that upsert does NOT include
-- native_band_norm_enabled (it was set manually for 1.2.6). Carry it over so
-- 1.2.7 runs the same DSP arm as 1.2.6 and version cohorts stay comparable.
-- The app-side upsert never touches this column, so the value survives.
INSERT INTO dsp_version_config (app_version, native_band_norm_enabled)
VALUES ('1.2.7', 1)
ON CONFLICT (app_version)
DO UPDATE SET native_band_norm_enabled = 1;
