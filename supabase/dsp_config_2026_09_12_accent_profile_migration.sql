-- 2026-09-12 — AccentProfile: which beat carries the main drum.
--
-- Motivation, session 0d5a1cae (8 min, 506 beats, rock):
--   sdb = 2 vs sob = 351  -> 0.6 % of colour swaps landed on a downbeat.
--   sphase = [26,27,23,19,13,46,143,56] -> 70 % sat in buckets 5-7, i.e. the
--   PHASE was right (the fire lead works) while the bar position was random.
-- The cadence contained no music: with cm_target_ms set it is
-- `round(target / beatMs)`, a function of tempo and nothing else.
--
-- Two flags on purpose — measure before acting:
--
--   ap_enabled = 1   starts MEASURING only. AccentProfile learns the accent
--                    group length from the same per-beat sub-bass BeatClock
--                    already feeds its downbeat anchor, and the verdict is
--                    published in beat_sample as `acyc` (cycle), `acon`
--                    (contrast) and `apct` (share of frames with a verdict).
--                    No colour moves because of it.
--
--   cm_accent  = 1   hands ColorMetronome the RATE: while a verdict exists the
--                    colour changes on the accent beat, every `acyc` beats,
--                    instead of on round(cm_target_ms / beatMs). No verdict
--                    (flat material, pad, intro) falls straight back to the
--                    target stride, so the module can never block the colour.
--
-- Read `acyc`/`acon`/`apct` from one field session BEFORE setting cm_accent.
-- What good looks like: `acyc` stable across a song and changing between
-- songs, `acon` >= 1.6, `apct` >= 0.6. If `acyc` flips inside one song the
-- module is chasing noise and ap_hold_ms / ap_switch_margin are too loose.
--
-- After cm_accent: gap_p05 ~ gap_p50 (equal gaps, because the interval is the
-- pattern), sphase unchanged (phase was never the problem), and sdb/sob must
-- move decisively toward sdb.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS ap_enabled          double precision,
  ADD COLUMN IF NOT EXISTS ap_alpha            double precision,
  ADD COLUMN IF NOT EXISTS ap_min_contrast     double precision,
  ADD COLUMN IF NOT EXISTS ap_switch_margin    double precision,
  ADD COLUMN IF NOT EXISTS ap_hold_ms          double precision,
  ADD COLUMN IF NOT EXISTS ap_min_beats        double precision,
  ADD COLUMN IF NOT EXISTS ap_max_slot_gap_ms  double precision,
  ADD COLUMN IF NOT EXISTS cm_accent           double precision;

COMMENT ON COLUMN dsp_version_config.ap_enabled IS
  'AccentProfile measurement on. Publishes acyc/acon/apct in beat_sample; changes no behaviour on its own.';
COMMENT ON COLUMN dsp_version_config.cm_accent IS
  'ColorMetronome takes its rate from AccentProfile when a verdict exists. Requires ap_enabled.';

-- Measurement arm only. cm_accent stays NULL until one session has been read.
UPDATE dsp_version_config
SET ap_enabled = 1,
    notes = 'ap_enabled=1 (measure only): AccentProfile learns the accent group length and reports acyc/acon/apct. cm_accent stays dark until a session is read. Session 0d5a1cae showed sdb=2 vs sob=351.'
WHERE app_version IN ('1.4.9', '1.5.0');

-- REVERT:
--   UPDATE dsp_version_config SET ap_enabled = NULL, cm_accent = NULL WHERE app_version IN ('1.4.9','1.5.0');
