-- Migration: add 2026-06-29 textural-novelty (beat-less swap path) keys to
-- dsp_version_config. All nullable DOUBLE PRECISION; real defaults live in Dart.
-- Boolean flags use 1.0 = on / 0.0 = off, consistent with the existing
-- clar_enabled / dtn_enabled / se_min_gap_enabled flags.
--
-- Textural novelty (Part B):
--   * se_textural_novelty_enabled — master flag for the streaming Foote-style
--     novelty path that derives segment length from timbral change when the beat
--     path is NOT authoritative (BeatClock searching with audio present). It is
--     the sole swap authority in exactly that beat-less window and subsumes the
--     freeze-escape timer there.
--   * tx_min_hold_ms — segment floor; no boundary may swap sooner (clamp 2000-12000).
--   * tx_max_hold_ms — segment ceiling; force a gentle change so the visual never
--     freezes (clamp 8000-45000).
--   * tx_ring        — feature-ring length = the segment time scale (clamp 24-128).
--   * tx_peak_k      — k in median + k*MAD adaptive threshold; higher = fewer,
--     stronger boundaries (clamp 1.0-4.0).
--
-- DARK LAUNCH: unlike most flags this one defaults OFF in Dart, so flag-off
-- behaviour is byte-identical to the current ship. Ship the published field row
-- with se_textural_novelty_enabled = 0.0 (legacy baseline + kill switch); flip to
-- 1.0 per app_version once the on-device A/B confirms the change.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS se_textural_novelty_enabled DOUBLE PRECISION,  -- default 0.0 in Dart (OFF); flip 1.0 to A/B
  ADD COLUMN IF NOT EXISTS tx_min_hold_ms              DOUBLE PRECISION,  -- default 6000.0 in Dart (clamp 2000-12000)
  ADD COLUMN IF NOT EXISTS tx_max_hold_ms              DOUBLE PRECISION,  -- default 24000.0 in Dart (clamp 8000-45000)
  ADD COLUMN IF NOT EXISTS tx_ring                     DOUBLE PRECISION,  -- default 64.0 in Dart (clamp 24-128)
  ADD COLUMN IF NOT EXISTS tx_peak_k                   DOUBLE PRECISION;  -- default 2.0 in Dart (clamp 1.0-4.0)
