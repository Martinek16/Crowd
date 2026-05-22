-- Migration: add SwapEffect extended remote-config columns to dsp_version_config
-- These columns were implemented in visualizer_effects.dart but never wired
-- into the Supabase fetch/upsert, so they were dead config until now.
--
-- Groups:
--   Strong-beat bypass   : se_strong_osf, se_strong_conf, se_strong_sub_bass, se_strong_min_gap
--   Groove follower      : se_groove_enabled, se_groove_intensity_scale, se_groove_min_stability
--   Presence damping     : se_presence_damp_thresh, se_presence_damp_scale
--   Freeze energy gate   : se_freeze_escape_energy

ALTER TABLE dsp_version_config
  -- Strong-beat bypass (P0 force-swap path)
  ADD COLUMN IF NOT EXISTS se_strong_osf           DOUBLE PRECISION,  -- default 0.78
  ADD COLUMN IF NOT EXISTS se_strong_conf          DOUBLE PRECISION,  -- default 0.40 (was 0.55)
  ADD COLUMN IF NOT EXISTS se_strong_sub_bass      DOUBLE PRECISION,  -- default 0.30
  ADD COLUMN IF NOT EXISTS se_strong_min_gap       DOUBLE PRECISION,  -- default 180.0 ms

  -- Groove follower (flywheel-only swaps for quiet/ambient music)
  ADD COLUMN IF NOT EXISTS se_groove_enabled           DOUBLE PRECISION,  -- default 1.0 (on)
  ADD COLUMN IF NOT EXISTS se_groove_intensity_scale   DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS se_groove_min_stability     DOUBLE PRECISION,

  -- Presence damping (visual rate follows music energy)
  ADD COLUMN IF NOT EXISTS se_presence_damp_thresh DOUBLE PRECISION,  -- default 0.60
  ADD COLUMN IF NOT EXISTS se_presence_damp_scale  DOUBLE PRECISION,  -- default 3.0

  -- Freeze escape energy gate (min energy to count toward freeze counter)
  ADD COLUMN IF NOT EXISTS se_freeze_escape_energy DOUBLE PRECISION;  -- default 0.25

-- Set se_strong_conf = 0.28 for v1.0.7:
-- avg BPM confidence for that version is ~0.307, below the default 0.40 threshold,
-- which means the strong-beat bypass (force-swap on unambiguous kicks) never fires.
-- Lowering to 0.28 enables bypass for confident kicks even in low-BPM-conf sessions.
UPDATE dsp_version_config
  SET se_strong_conf = 0.28
  WHERE app_version = '1.0.7';
