-- Migration: ts2 two-way (NTP-style) clock sync config for dsp_version_config.
-- Replaces the client's one-way offset (which absorbs each device's own min
-- network delay → 5–15 ms cross-device spread between NAN and broadcast
-- clients) with a ping/pong round-trip estimate whose residual error is only
-- the path asymmetry / 2. One flag gates both sides: host answers pings,
-- client sends them. Old versions ignore the unknown packet types.
--
-- DARK LAUNCH: default OFF in Dart (ts2_enabled = 0). Enable per app_version
-- with ts2_enabled = 1.0 once grid_swap cross-device spread confirms the win.
-- All values are clamped in Dart (lib/audio/time_sync.dart applyRemoteConfig).
--
-- NOTE: these keys can also ship via the dsp_config v2 JSONB overrides without
-- this migration; the columns below exist for the legacy per-version path.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS ts2_enabled          DOUBLE PRECISION,  -- 1.0 = on; Dart default OFF
  ADD COLUMN IF NOT EXISTS ts2_window_ms        DOUBLE PRECISION,  -- min-RTT sliding window; clamp 2000–60000, default 10000
  ADD COLUMN IF NOT EXISTS ts2_max_rtt_ms       DOUBLE PRECISION,  -- discard stragglers above; clamp 100–5000, default 1500
  ADD COLUMN IF NOT EXISTS ts2_slew_ms_per_s    DOUBLE PRECISION,  -- max exposed-offset drift rate; clamp 0.5–50, default 3
  ADD COLUMN IF NOT EXISTS ts2_jump_ms          DOUBLE PRECISION,  -- snap threshold (OS clock step); clamp 5–200, default 25
  ADD COLUMN IF NOT EXISTS ts2_burst_count      DOUBLE PRECISION,  -- join-burst pings; clamp 1–20, default 8
  ADD COLUMN IF NOT EXISTS ts2_burst_spacing_ms DOUBLE PRECISION,  -- join-burst spacing; clamp 20–500, default 60
  ADD COLUMN IF NOT EXISTS ts2_interval_ms      DOUBLE PRECISION;  -- steady-state ping period; clamp 250–10000, default 1000
