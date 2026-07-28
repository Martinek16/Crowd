-- No-sub-bass mode (Phase 3) — 2026-07-27
--
-- Small speakers emit nothing below ~80–100 Hz, so bands[0] (20–60 Hz) is
-- empty → the spectral kick ratio pins spectralKickWeight at its 0.45 floor
-- for the entire session (permanently weakened locked-state phase
-- correction) and the downbeat accent (bands[0]) never learns the downbeat.
-- The sub-bass deficit compensation existed only in PulseDetector weights.
--
-- nsb_* blends BeatClock's kick evidence toward bands[1] (60–250 Hz, kick
-- fundamental, doubled) + a bounded spectral-flux term, and the downbeat
-- accent source from bands[0] toward bands[1]. Blend k = nsb_blend · deficit
-- is continuous in the measured sub-bass ratio EMA (no flip). k=0 (healthy
-- device or flag off) is bit-exact legacy (unit tests in
-- test/audio/no_sub_bass_test.dart).
-- A/B expectation: goff variance on devices with low sub-bass ratio drops;
-- on-beat % on them rises. Full-range devices must be unchanged.

alter table public.dsp_version_config
  add column if not exists nsb_enabled double precision,
  add column if not exists nsb_blend   double precision;

comment on column public.dsp_version_config.nsb_enabled is
  'Enable no-sub-bass kick-evidence reweighting (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.nsb_blend is
  'Max reweighting fraction at full sub-bass deficit (k = blend * deficit). Dart default 0.7, clamp [0, 1].';
