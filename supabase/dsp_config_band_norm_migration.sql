-- Migration: add band-normalization + tempo-dwell kill switches to
-- dsp_version_config. Boolean flags use 1.0 = on / 0.0 = off, consistent with
-- grid_sync_enabled / clar_enabled. Nullable — absent value keeps the Dart
-- default (band norm OFF, dwell guard ON).
--
-- native_band_norm_enabled (default 0.0 in Dart): per-band running-max
--   normalization in the native computeBands + ring-buffer sub-bass. bass_raw
--   telemetry shows p50~50 / max~108 against the 1.0 clamp, so every band pins
--   at 1.0 whenever music plays — a binary channel with no dynamics for
--   effects. Enable per version once A/B verified.
--
-- aa_tempo_dwell_enabled (default 1.0 in Dart): remote OFF-switch for the
--   fused-output tempo dwell guard (v2, app 1.2.6) in case it misbehaves at a
--   live event.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS native_band_norm_enabled DOUBLE PRECISION,
  ADD COLUMN IF NOT EXISTS aa_tempo_dwell_enabled DOUBLE PRECISION;

-- Enable band normalization for 1.2.6 (verified session 27b9bc3f showed the
-- dwell guard working; band norm is the next A/B step).
UPDATE dsp_version_config
   SET native_band_norm_enabled = 1.0
 WHERE app_version = '1.2.6';
