-- The three AttackDetector thresholds. The 2026-09-13 grid migration was written
-- from spec §12, which names the flags and not the thresholds, so these three
-- columns do not exist and `remote_cfg.miss` names them every session.
--
-- Additive, all NULL. NULL means the Dart default, which is the value the
-- measurements in §4.3 were taken at. Nothing changes by adding them; what
-- changes is that `miss` goes quiet and the thresholds become tunable without a
-- release, which is the point of having them remote at all.

alter table public.dsp_version_config
  add column if not exists atk_floor       double precision,
  add column if not exists atk_median_mult double precision,
  add column if not exists atk_decay_frac  double precision;

comment on column public.dsp_version_config.atk_floor is
  'AttackDetector absolute floor on the mel-weighted OSF (spec 4.3, clause 1). Dart default 0.25, clamped 0..1. Calibrated on the ANDROID OSF, which is whitened; iOS has no whitening implementation, so the floor is not calibrated there.';
comment on column public.dsp_version_config.atk_median_mult is
  'AttackDetector: multiple of the median of the previous five frames a candidate must exceed (spec 4.3, clause 3). Dart default 1.6, clamped 1..5. Median and not mean: the five frames behind a second hit contain the first one.';
comment on column public.dsp_version_config.atk_decay_frac is
  'AttackDetector: fraction of the peak the OSF must fall below within three frames (spec 4.3, clause 4). Dart default 0.5, clamped 0.1..1. This clause is what separates a transient from the onset of a sustained note.';

-- No UPDATE: NULL is the calibrated default.
