-- Migration: add SP1 clarity-gating + device-threshold remote-config columns
-- to dsp_version_config. Drives the clarity-gated low beat tier (clar_*) and
-- the per-device OSF/sub-bass threshold normalizer (dtn_*). All columns are
-- nullable DOUBLE PRECISION; defaults live in Dart (?? fallback). Boolean
-- flags use 1.0 = on / 0.0 = off, consistent with se_groove_enabled.

ALTER TABLE dsp_version_config
  -- Clarity-gated low-confidence beat trigger
  ADD COLUMN IF NOT EXISTS clar_enabled              DOUBLE PRECISION,  -- default 1.0 (on)
  ADD COLUMN IF NOT EXISTS clar_high_clarity         DOUBLE PRECISION,  -- default 0.5
  ADD COLUMN IF NOT EXISTS clar_grid_trust_min       DOUBLE PRECISION,  -- default 0.5
  ADD COLUMN IF NOT EXISTS clar_grid_trust_decay_ms  DOUBLE PRECISION,  -- default 6000
  ADD COLUMN IF NOT EXISTS clar_quiet_snr            DOUBLE PRECISION,  -- default 0.35
  ADD COLUMN IF NOT EXISTS clar_loud_snr             DOUBLE PRECISION,  -- default 0.65

  -- Device threshold normalizer (per-device OSF/sub-bass triggers)
  ADD COLUMN IF NOT EXISTS dtn_enabled               DOUBLE PRECISION,  -- default 1.0 (on)
  ADD COLUMN IF NOT EXISTS dtn_osf_percentile        DOUBLE PRECISION,  -- default 0.85
  ADD COLUMN IF NOT EXISTS dtn_osf_floor             DOUBLE PRECISION;  -- default 0.78
