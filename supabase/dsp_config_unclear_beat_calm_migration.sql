-- Unclear-beat colour churn (2026-07-20): expose the three already-built
-- calming levers as per-version remote config, staged as separate A/B arms.
--
-- Fleet evidence (v1.3.0, 14 sessions / 79,557 beats):
--   * 87 colour swaps/min typical at BPM p50 166 / p95 188 (bpm_range_max
--     192) -- strong octave-doubled-lock signature on ~83-94 BPM material.
--   * Only 51.6% good beats (OSF single-gate failure 46.6%): in unclear
--     passages a large share of chain FIREs are grid-forced ('ucm') with no
--     live confirmation -> colour churn users read as random.
--
-- Arms (enable ONE per test evening, compare vs baseline):
--   ARM 1  se_color_fold_min_ms = 380  -- colour folds to every 2nd FIRE when
--          the locked beat interval is under 380 ms (octave-high / very fast
--          locks); brightness still pulses on every beat. Dart default 0=off.
--   ARM 2  toa_enabled = 1             -- TempoOctaveArbiter folds double/half
--          -tempo locks with time hysteresis. Other toa_* keep Dart defaults.
--   ARM 3  se_ucm_pulse_only = 1       -- grid-forced ('ucm') FIREs pulse the
--          brightness but hold the colour; guaranteed colour swap after
--          se_ucm_max_hold_fires forced fires (default 6, clamp 2..16).
--   ARM 4  clar_grid_trust_decay_ms = 2500 -- stale-grid firing window after
--          losing a high-confidence lock shrinks 6 s -> 2.5 s. (Column exists
--          since SP1 -- value-only arm, no DDL needed.)
--
-- Guard metrics that must NOT regress in any arm: lock% >= 93,
-- freeze <= 0.3%, wd ~ 0, boredom forces ~ 0, swaps/min not below ~55.
-- Expected movement: swaps/min p90 down, 'ucm' share of colour swaps down,
-- 'up' block tag appears (arm 3), BPM p50 toward ~85 band (arm 2),
-- ugoff_sd down.

alter table public.dsp_version_config
  add column if not exists se_color_fold_min_ms  double precision,
  add column if not exists se_color_stride_beats double precision,
  add column if not exists toa_enabled           double precision,
  add column if not exists toa_tol               double precision,
  add column if not exists toa_hold_ms           double precision,
  add column if not exists toa_refractory_ms     double precision,
  add column if not exists toa_min_conf          double precision,
  add column if not exists toa_gap_ms            double precision,
  add column if not exists se_ucm_pulse_only     double precision,
  add column if not exists se_ucm_max_hold_fires double precision;

comment on column public.dsp_version_config.se_color_fold_min_ms is
  'SwapEffect colour fold: when beat interval < this (ms), colour swaps every Nth chain FIRE so the effective colour rate stays comfortable; brightness pulses every FIRE. Dart default 0 = off; clamp 0..800.';
comment on column public.dsp_version_config.se_color_stride_beats is
  'SwapEffect colour stride: colour swaps every Nth chain FIRE regardless of tempo (pulse still per FIRE). Dart default 1; clamp 1..16. Effective stride = max(fold, stride) - the two do NOT multiply.';
comment on column public.dsp_version_config.toa_enabled is
  'TempoOctaveArbiter: time-hysteresis fold of double/half-tempo BPM locks onto the perceptual octave. Dart default OFF; NULL leaves it off.';
comment on column public.dsp_version_config.toa_tol is
  'TOA octave-match tolerance (ratio). Dart default kept when NULL; clamp 0.02..0.12.';
comment on column public.dsp_version_config.toa_hold_ms is
  'TOA challenger hold before folding (ms). Dart default kept when NULL.';
comment on column public.dsp_version_config.toa_refractory_ms is
  'TOA refractory after a fold (ms). Dart default kept when NULL.';
comment on column public.dsp_version_config.toa_min_conf is
  'TOA minimum BPM confidence to consider folding. Dart default kept when NULL; clamp 0..1.';
comment on column public.dsp_version_config.toa_gap_ms is
  'TOA evidence-gap reset window (ms). Dart default kept when NULL; clamp 500..10000.';
comment on column public.dsp_version_config.se_ucm_pulse_only is
  'ucm->pulse demotion: grid-forced chain FIREs (weak live evidence) pulse brightness but hold the colour; colour swaps only on live-confirmed beats or at the max-hold rescue. Dart default OFF; NULL leaves it off.';
comment on column public.dsp_version_config.se_ucm_max_hold_fires is
  'Never-freeze bound for se_ucm_pulse_only: after this many consecutive grid-forced fires without a colour swap, one forced fire swaps anyway. Dart default 6; clamp 2..16.';

-- ARM 1 (first test evening): calm octave-high locks only; clear-beat
-- behaviour at sane tempos is untouched (beat interval >= 380 ms -> stride 1).
update public.dsp_version_config set se_color_fold_min_ms = 380 where app_version = '1.3.0';

-- Later arms: run ONE of these per evening once the previous arm is judged.
-- update public.dsp_version_config set toa_enabled = 1              where app_version = '1.3.0';  -- ARM 2
-- update public.dsp_version_config set se_ucm_pulse_only = 1        where app_version = '1.3.0';  -- ARM 3
-- update public.dsp_version_config set clar_grid_trust_decay_ms = 2500 where app_version = '1.3.0';  -- ARM 4
-- Kill switches: set the same key to 0 (or NULL) to revert instantly.
