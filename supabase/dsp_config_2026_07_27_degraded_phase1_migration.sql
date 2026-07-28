-- Degraded-conditions Phase 1 — 2026-07-27
--
-- 1a. Regime hysteresis (rgm_*): the chain↔textural swap routing flips on a
--     single bpmConfidence compare against kChainResetBpmConf (0.15). In
--     degraded conditions (v1.3.0 fleet: only 51.6 % of beats clear all
--     gates) the confidence hovers at that line and the regime flaps every
--     few frames — each flap resets textural segment state and re-seats the
--     chain schedule. Time hysteresis debounces the boundary.
--     A/B expectation: regime transitions per session drop; swap churn in
--     low-conf passages drops; on-beat % must not regress in good conditions.
--
-- 1b. Saturation countermeasure (sat_*): isSaturating exists but had no
--     consumer — the hardware limiter flattens OSF peaks and the grid chases
--     them. While saturating, BeatClock native steer + onset phase correction
--     are scaled by sat_gain_mult so the grid coasts on the last good tempo.
--     A/B expectation: goff variance in loud sessions drops.
--
-- All keys parsed by Dart (SwapEffect / AudioAnalyzer), dark-launched OFF.

alter table public.dsp_version_config
  add column if not exists rgm_hyst_enabled  double precision,
  add column if not exists rgm_hyst_ms       double precision,
  add column if not exists rgm_hyst_delta    double precision,
  add column if not exists sat_enabled       double precision,
  add column if not exists sat_gain_mult     double precision;

comment on column public.dsp_version_config.rgm_hyst_enabled is
  'Enable time hysteresis on the chain<->textural regime boundary (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.rgm_hyst_ms is
  'Continuous ms of contrary bpmConf evidence required before a regime switch. Dart default 1500, clamp [250, 8000].';
comment on column public.dsp_version_config.rgm_hyst_delta is
  'Extra bpmConf above kChainResetBpmConf required to RETURN to the chain (Schmitt dead band). Dart default 0.05, clamp [0, 0.30].';
comment on column public.dsp_version_config.sat_enabled is
  'Enable the saturation countermeasure: scale BeatClock steer + onset phase correction while AutoGain is pinned at its floor (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.sat_gain_mult is
  'Multiplier on BeatClock native steer + onset phase-correction gains while saturating. Dart default 0.5, clamp [0.2, 1.0].';
