-- Migration: swap-quality monitor (swq_*) config for dsp_version_config.
-- Per-session quality of the "basic" SwapEffect colour flips. Answers two
-- product questions telemetry could not cleanly answer before:
--   1. TIMING — when a swap fires, is it early / on-time / late vs the beat, and
--      by how many ms (phase → signed ms via live bpm; + = late, - = early).
--   2. COVERAGE — is it firing on every beat? Gap between consecutive counted
--      swaps measured IN BEATS (robust to the adaptive 2/4/8/16 cadence).
-- Only locked, high-confidence swaps are counted; emits one swap_quality event
-- per session. See lib/audio/swap_quality_monitor.dart.
--
-- DARK LAUNCH: default OFF in Dart (swq_enabled = 0). Enable per app_version
-- with swq_enabled = 1.0. All values clamped in Dart applyRemoteConfig.
--
-- NOTE: these keys can also ship via the dsp_config v2 JSONB overrides without
-- this migration; the columns below exist for the legacy per-version path.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS swq_enabled  DOUBLE PRECISION,  -- 1.0 = on; Dart default OFF
  ADD COLUMN IF NOT EXISTS swq_tol_ms   DOUBLE PRECISION,  -- |offset| <= tol => on-time; clamp 5–100, default 25
  ADD COLUMN IF NOT EXISTS swq_min_conf DOUBLE PRECISION;  -- ignore swaps below this bpm confidence; clamp 0–1, default 0.5
