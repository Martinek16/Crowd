-- Mid-session quiet-window re-calibration (Phase 4) — 2026-07-27
--
-- Field reality: the app usually starts while music already plays, so the
-- 5 s startup scan captures music RMS → calibration is unreliable and the
-- whole session runs on the 0.015 noise-floor fallback + live minimum.
-- When a genuine quiet window (band break, DJ pause) of >= min_silence_ms
-- appears, VenueCalibrator re-samples the ambient floor from it and steps a
-- dedicated recal floor toward p80·1.25 of the window — at most max_step per
-- completed window (never a lurch). AudioAnalyzer consumes it ONLY on the
-- unreliable-fallback path; reliable sessions and the existing 60 s drift
-- re-calibration are untouched. Flag off ⇒ bit-exact legacy (unit tests in
-- test/audio/venue_recal_test.dart).
-- A/B expectation: on sessions with vcal_unreliable, gate_pass at low rms ↑
-- and false-silence share ↓ after the first real break.

alter table public.dsp_version_config
  add column if not exists vcal_recal_enabled        double precision,
  add column if not exists vcal_recal_min_silence_ms double precision,
  add column if not exists vcal_recal_max_step       double precision;

comment on column public.dsp_version_config.vcal_recal_enabled is
  'Enable mid-session quiet-window noise-floor re-calibration (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.vcal_recal_min_silence_ms is
  'Continuous ms below 0.02 rms required before a quiet window re-samples the floor. Dart default 2000, clamp [500, 10000].';
comment on column public.dsp_version_config.vcal_recal_max_step is
  'Max |noise-floor change| (rms units) per completed quiet window. Dart default 0.005, clamp [0.0005, 0.02].';
