-- Migration: tempo floor-collapse guard (tfg_*) config for dsp_version_config.
-- Suppresses breakdown-driven collapses of the fused tempo toward the BPM floor
-- (v1.3.0 fleet: 31/91 bpm_jump drops land <=72 BPM, 18 are fast-track -> floor
-- collapses during breakdowns). While the music is in a soft passage (breakdown
-- / falling energy) a big DROP toward the floor is held at the committed tempo
-- until energy returns; the existing tempo-dwell guard then validates any real
-- change. The guard only ever HOLDS — it never proposes a tempo — so the worst
-- case is "keep the current tempo" (EVERY-BEAT intent). See
-- lib/audio/tempo_floor_guard.dart.
--
-- DARK LAUNCH: default OFF in Dart (tfg_enabled = 0). Enable per app_version
-- with tfg_enabled = 1.0. All values clamped in Dart applyRemoteConfig.
--
-- A/B expectation: bpm_jump drops to <=72 BPM fall toward 0; report good_ratio
-- rises; steady loud sets (which never enter a soft passage) are unchanged.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS tfg_enabled      DOUBLE PRECISION,  -- 1.0 = on; Dart default OFF
  ADD COLUMN IF NOT EXISTS tfg_drop_ratio   DOUBLE PRECISION,  -- candidate/committed below this = big drop; clamp 0.50–0.92, default 0.80
  ADD COLUMN IF NOT EXISTS tfg_min_hold_ms  DOUBLE PRECISION,  -- min hold before energy-return can release; clamp 500–5000, default 1500
  ADD COLUMN IF NOT EXISTS tfg_release_frac DOUBLE PRECISION,  -- candidate back to this frac of committed releases early; clamp 0.80–0.98, default 0.92
  ADD COLUMN IF NOT EXISTS tfg_max_hold_ms  DOUBLE PRECISION;  -- absolute cap on a single hold; clamp 5000–60000, default 20000
