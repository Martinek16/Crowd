-- Degradation index (Phase 2) — 2026-07-27
--
-- Continuous 0–1 acoustic-degradation index (0 = close/sharp, 1 = far/
-- smeared) fused from gateSnr, OSF peak sharpness (p95/median over ~4 s)
-- and clarity — each EMA/window smoothed, output rate-limited. Consumers
-- relieve their thresholds proportionally (threshold · (1 − relief · idx)):
--   * UnifiedBeatChain fire-clarity floor  (dgi_fire_relief, SwapEffect)
--   * aa_native_gate_conf / _clarity floors (dgi_native_relief, AudioAnalyzer)
--   * BeatDetector adaptive onset compare   (dgi_onset_relief)
--
-- Motivation: v1.3.0 fleet — 51.6 % of beats clear all gates, OSF
-- single-gate failure 46.6 %, ucm (grid-forced) swaps 20–55 % of sessions;
-- gate constants are identical at 5 cm and 5 m while reverb smears onsets.
--
-- The index is hard 0.0 while dgi_enabled is off, making every relief term
-- a bit-exact no-op (proven by unit tests in test/audio/degradation_index_test.dart).
-- A/B expectation: true-FIRE share at low gateSnr ↑, ucm share ↓; on-beat %
-- in good conditions must NOT regress.

alter table public.dsp_version_config
  add column if not exists dgi_enabled        double precision,
  add column if not exists dgi_w_snr          double precision,
  add column if not exists dgi_w_sharp        double precision,
  add column if not exists dgi_w_clar         double precision,
  add column if not exists dgi_max_step_per_s double precision,
  add column if not exists dgi_fire_relief    double precision,
  add column if not exists dgi_native_relief  double precision,
  add column if not exists dgi_onset_relief   double precision;

comment on column public.dsp_version_config.dgi_enabled is
  'Enable the acoustic degradation index (>=0.5 = on). Dart default OFF; index pinned to 0 while off (all reliefs no-op).';
comment on column public.dsp_version_config.dgi_w_snr is
  'Fusion weight of the gateSnr component. Dart default 1.0, clamp [0, 5].';
comment on column public.dsp_version_config.dgi_w_sharp is
  'Fusion weight of the OSF p95/median sharpness component. Dart default 1.0, clamp [0, 5].';
comment on column public.dsp_version_config.dgi_w_clar is
  'Fusion weight of the clarity component. Dart default 1.0, clamp [0, 5].';
comment on column public.dsp_version_config.dgi_max_step_per_s is
  'Max index movement per second (rate limit, both directions). Dart default 0.25, clamp [0.02, 1.0].';
comment on column public.dsp_version_config.dgi_fire_relief is
  'UnifiedBeatChain fire-clarity relief coefficient: floor = kChainFireClarity*(1 - relief*index). Dart default 0.30, clamp [0, 0.5].';
comment on column public.dsp_version_config.dgi_native_relief is
  'Native-gate relief coefficient on aa_native_gate_conf/_clarity floors. Dart default 0.30, clamp [0, 0.5].';
comment on column public.dsp_version_config.dgi_onset_relief is
  'BeatDetector onset-threshold relief coefficient (compare-site multiplier 1 - relief*index, clamped >= 0.5). Dart default 0.15, clamp [0, 0.3].';
