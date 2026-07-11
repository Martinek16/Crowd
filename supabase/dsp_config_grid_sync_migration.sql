-- Migration: add SP2 group shared-grid kill switch to dsp_version_config.
-- Drives the host-driven shared beat-grid feature (ClockSync + GridDescriptor +
-- SwapScheduler) that makes all grouped phones swap effect at the same absolute
-- host-clock instant. Nullable DOUBLE PRECISION; default lives in Dart
-- (_gridSyncEnabled = true). Boolean flag uses 1.0 = on / 0.0 = off, consistent
-- with clar_enabled / dtn_enabled.
--
-- DARK LAUNCH: ship the published field row with grid_sync_enabled = 0.0 so the
-- grid stays measured-only until telemetry confirms cross-device spread. Flip to
-- 1.0 per app_version when ready.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS grid_sync_enabled DOUBLE PRECISION;  -- default 1.0 in Dart; ship 0.0
