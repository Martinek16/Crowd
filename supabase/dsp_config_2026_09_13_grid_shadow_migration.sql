-- Phase 4, stage B: GridEngine shadow run and the attack detector that feeds it.
--
-- Additive only. Every column defaults to NULL, and NULL means the Dart default,
-- which is OFF for both flags. Nothing here changes what any running build does.
--
-- grid_shadow = 1 makes GridEngine run beside the live path and record what it
-- WOULD have done. It draws nothing: the swap decision still belongs entirely to
-- the old path. One field session then yields the baseline of the old path AND
-- the grid's answer on the same audio, from the same build.
--
-- ANDROID ONLY, enforced in the code and not by this row: on iOS the OSF is not
-- whitened (so the 0.25 attack floor is uncalibrated), the tempo has no octave
-- guard, the native timestamp is the emit instant rather than the capture
-- instant, and the capture latency is never sent. Setting this to 1 on a version
-- that iOS also runs is therefore harmless — the runner ignores it there.

alter table public.dsp_version_config
  add column if not exists grid_shadow     double precision,
  add column if not exists atk_enabled     double precision,
  add column if not exists atk_floor       double precision,
  add column if not exists atk_median_mult double precision,
  add column if not exists atk_decay_frac  double precision;

comment on column public.dsp_version_config.grid_shadow is
  'GridEngine shadow run (phase 4 stage B). Computes and logs shadow_* metrics; draws nothing. Android only, enforced in code. Dart default OFF; NULL leaves it off.';
comment on column public.dsp_version_config.atk_enabled is
  'AttackDetector (spec 4.3). Four clauses: absolute floor, local maximum over +/-3 frames, 1.6x the median of the previous five, decay to under half within three frames. Dart default OFF; NULL leaves it off.';
comment on column public.dsp_version_config.atk_floor is
  'AttackDetector absolute floor on the mel-weighted OSF. Dart default 0.25, clamped 0..1. Calibrated on the ANDROID OSF, which is whitened; iOS has no whitening implementation.';
comment on column public.dsp_version_config.atk_median_mult is
  'AttackDetector: multiple of the median of the previous five frames a candidate must exceed. Dart default 1.6, clamped 1..5.';
comment on column public.dsp_version_config.atk_decay_frac is
  'AttackDetector: fraction of the peak the OSF must fall below within three frames. Dart default 0.5, clamped 0.1..1.';

-- No UPDATE. Both flags stay off everywhere until a build with this code exists
-- and the owner asks for the B arm.
