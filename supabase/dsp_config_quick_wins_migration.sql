-- Migration: add 2026-06-22 audio quick-win tuning keys to dsp_version_config.
-- All nullable DOUBLE PRECISION; real defaults live in Dart. Boolean flags use
-- 1.0 = on / 0.0 = off, consistent with clar_enabled / dtn_enabled / grid_sync_enabled.
--
-- Quick wins:
--   * aa_pulse_win_* — on-beat alignment windows. aa_pulse_win_lo is the rollback
--     lever for the tightened 220->130ms default (ship 220.0 to revert in-field).
--     These aa_* columns were never plumbed before, so they are added here.
--   * aa_native_gate_*  — gate native PLL beat through conf+clarity floor.
--   * se_min_gap_*      — perceptual min-gap replaces stride beat-dropping.
--   * se_freeze_escape_gated / _clarity_min — hold freeze-escape in beat-less sections.
--
-- DARK LAUNCH: behavior flags default true in Dart. Ship the published field row
-- with each *_enabled / *_gated = 0.0 so behavior stays legacy until telemetry
-- confirms the change. Flip to 1.0 per app_version when ready.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS aa_pulse_win_hi              DOUBLE PRECISION,  -- default 85.0 in Dart
  ADD COLUMN IF NOT EXISTS aa_pulse_win_mid             DOUBLE PRECISION,  -- default 130.0 in Dart
  ADD COLUMN IF NOT EXISTS aa_pulse_win_lo              DOUBLE PRECISION,  -- default 130.0 in Dart; ship 220.0 to roll back
  ADD COLUMN IF NOT EXISTS aa_native_gate_enabled       DOUBLE PRECISION,  -- default 1.0 in Dart; ship 0.0
  ADD COLUMN IF NOT EXISTS aa_native_gate_conf          DOUBLE PRECISION,  -- default 0.40 in Dart
  ADD COLUMN IF NOT EXISTS aa_native_gate_clarity       DOUBLE PRECISION,  -- default 0.45 in Dart
  ADD COLUMN IF NOT EXISTS se_min_gap_enabled           DOUBLE PRECISION,  -- default 1.0 in Dart; ship 0.0
  ADD COLUMN IF NOT EXISTS se_min_gap_ms                DOUBLE PRECISION,  -- default 330.0 in Dart
  ADD COLUMN IF NOT EXISTS se_freeze_escape_gated       DOUBLE PRECISION,  -- default 1.0 in Dart; ship 0.0
  ADD COLUMN IF NOT EXISTS se_freeze_escape_clarity_min DOUBLE PRECISION;  -- default 0.20 in Dart
