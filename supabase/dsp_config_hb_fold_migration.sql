-- Migration: high-band octave fold (hb_fold_*) keys on dsp_version_config.
-- All nullable DOUBLE PRECISION; real defaults live in Dart (beat_detector.dart).
-- Flag convention: 1.0 = on / 0.0 = off, consistent with toa_enabled etc.
--
-- Motivation (v1.2.7 telemetry): flow-style sessions 8afe1241 + 3cc07561 sat
-- pinned at 185/192 BPM (= bpm_range_max) with p25=p50=p75 identical for up
-- to 22 min — suspected 2x octave lock of true ~92-96 BPM material. The fold
-- prefers the half tempo when consecutive inter-onset intervals prove direct
-- support at the half period; clean fast music (174 D&B) is unaffected.
--
-- DARK LAUNCH: hb_fold_enabled defaults OFF in Dart. Ship this migration, run
-- the controlled test (same ~90-100 BPM song, basic vs flow), and only then
-- flip hb_fold_enabled = 1.0 for app_version '1.2.8' — no app release needed.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS hb_fold_enabled   DOUBLE PRECISION,  -- default 0.0 in Dart (OFF)
  ADD COLUMN IF NOT EXISTS hb_fold_min_bpm   DOUBLE PRECISION,  -- default 165.0; clamp 140-200
  ADD COLUMN IF NOT EXISTS hb_fold_min_frac  DOUBLE PRECISION,  -- default 0.35;  clamp 0.15-0.90
  ADD COLUMN IF NOT EXISTS hb_fold_half_min  DOUBLE PRECISION,  -- default 75.0;  clamp 60-100
  ADD COLUMN IF NOT EXISTS hb_fold_half_max  DOUBLE PRECISION;  -- default 130.0; clamp 100-160

-- Carryover: keep native band normalization ON for the new version (the app's
-- own upsert never touches this field). hb_fold_enabled ships 0.0 = dark.
INSERT INTO dsp_version_config (app_version, native_band_norm_enabled, hb_fold_enabled)
VALUES ('1.2.8', 1, 0.0)
ON CONFLICT (app_version)
DO UPDATE SET native_band_norm_enabled = 1, hb_fold_enabled = 0.0;
