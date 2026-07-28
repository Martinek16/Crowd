-- Ambiguous-passage "random switching" B-arm (1.3.0). Three independent levers,
-- each dark-launched (Dart default OFF / current) and meant to be enabled on a
-- SEPARATE evening so the A/B stays single-variable. Only the fold arm is turned
-- on live here; the other two UPDATEs are left commented for later nights.
--
-- Root cause recap (verified in code):
--   * Onset gate (beat_detector.dart:309) is purely loudness-based → a quiet
--     perceptual main-beat never becomes an onset; loud off-beats set the grid.
--   * gridTrust stays high ~6s after a lock is lost (clarity_estimator.dart) so
--     the unified chain keeps firing colour swaps on a stale/wrong grid.
--   * colorStride=1 + fold=0 → colour swaps on EVERY fire → looks random.
--
-- Levers:
--   1. se_color_fold_min_ms=380 — colour folds (skips a swap) on grids faster
--      than ~158 BPM, i.e. the octave-doubled range (session BPM p50 166 / p95
--      188). Calms doubled/half locks WITHOUT changing behaviour on a clean
--      in-range beat (fold=ceil(foldMs/beatMs), clamp 1..8 — a no-op at ≤158 BPM).
--   2. toa_enabled=1 — TempoOctaveArbiter time-hysteresis octave fold. The real
--      fix for the p50 166 doubling (histogram priors only nudge). Separate night.
--   3. clar_grid_trust_decay_ms=2500 — shortens how long the chain trusts a stale
--      grid after lock loss (default 6000). Blunts vzrok A. se_weak_grace_beats is
--      already 3 for 1.3.0, so part of vzrok A is already blunted. Separate night.
--
-- Guard metrics vs baseline: lock% ≥ 93, freeze ≤ 0.3%, wd ~0, swaps/min ≳ 55,
-- plus ucm-share ↓ and ugoff_sd ↓. All columns keep Dart defaults when NULL.

alter table public.dsp_version_config
  add column if not exists se_color_fold_min_ms   double precision,
  add column if not exists toa_enabled            double precision,
  add column if not exists clar_grid_trust_decay_ms double precision;

comment on column public.dsp_version_config.se_color_fold_min_ms is
  'SwapEffect colour fold: min ms between colour swaps → folds (skips) swaps on grids faster than 60000/value BPM. 0 disables. Calms octave-doubled locks. Dart clamp 0..800; NULL leaves it 0.';
comment on column public.dsp_version_config.toa_enabled is
  'TempoOctaveArbiter: folds 2x/1.5x/3x challenger octaves back onto the current tempo with time hysteresis. Dark-launched; >=0.5 on. NULL leaves it off.';
comment on column public.dsp_version_config.clar_grid_trust_decay_ms is
  'ClarityEstimator: ms over which gridTrust decays to ~0 after a high-confidence lock is lost. Lower = chain stops firing on a stale grid sooner. Dart default 6000; NULL leaves it 6000.';

-- Night 1 (live): colour fold only.
update public.dsp_version_config
  set se_color_fold_min_ms = 380 where app_version = '1.3.0';

-- Night 2 (run alone): TempoOctaveArbiter.
-- update public.dsp_version_config
--   set toa_enabled = 1 where app_version = '1.3.0';

-- Night 3 (run alone): faster grid-trust decay.
-- update public.dsp_version_config
--   set clar_grid_trust_decay_ms = 2500 where app_version = '1.3.0';
