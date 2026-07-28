-- SuperFlux onset isolation re-test B-arm (1.3.1).
--
-- The SuperFlux max-filter (radius 2, lag 1) already ships in
-- AudioReactivePlugin.kt (computeMelWeightedOsf, behind `superfluxEnabled`),
-- but was parked OFF after the 2026-07-06 v1.2.3 live A/B showed BPM thrash
-- (60-80 jumps/min, 88-195 BPM wander) + swap-phase smear vs v1.2.2.
--
-- That test was CONFOUNDED: SuperFlux ran together with per-bin whitening AND
-- during the Dart BPM-source selector flap. That flap was fixed with hysteresis
-- on 2026-07-07 (the same fix that let adaptive OSF back in, in isolation).
-- SuperFlux has NEVER been judged on its own after the flap fix.
--
-- The DB never carried a column for the flag, so config could not push it — it
-- stayed at the Dart default (0) no matter what. This migration adds the column
-- and enables it for 1.3.1 ONLY, with whitening left OFF, so the A/B is
-- single-variable.
--
-- Mechanism recap: SuperFlux diffs each bin against the MAX over +-2 bins of the
-- PREVIOUS frame, so vibrato / pitch-slide energy that merely shifts one bin
-- over no longer reads as a new onset. Expected to help acoustic / vocal /
-- string material; near no-op on kick-driven EDM (kick dominates, little vibrato).
--
-- Guard metrics vs baseline (the exact ones that regressed in v1.2.3):
--   * BPM jumps/min must NOT rise (bad arm hit 60-80)
--   * goff / swap-phase smear sd must NOT widen
--   * lock% >= 93, freeze <= 0.3%, wd ~0, swaps/min >~ 55
-- If any regress -> SuperFlux genuinely feeds the estimator bad onsets on our
-- music -> set back to NULL and retire it. If neutral/better -> promote, then
-- port to iOS behind a native_superflux_ios gate (mirrors native_adaptive_osf_ios).
--
-- Dark-launch safety: the column is nullable; NULL leaves the Dart default OFF
-- for every other version and until the UPDATE below runs. The app's
-- upsertDspVersionConfig does not write this column, so a session start will not
-- clobber the value.

alter table public.dsp_version_config
  add column if not exists native_superflux_enabled double precision;

comment on column public.dsp_version_config.native_superflux_enabled is
  'SuperFlux max-filter (radius 2, lag 1) on the previous frame in the mel-weighted OSF diff - suppresses vibrato false onsets. Dark-launched; >=0.5 on. NULL leaves it 0 (Dart default). Whitening (native_whitening_enabled) is a SEPARATE lever - keep OFF for a single-variable A/B.';

-- B-arm: enable SuperFlux in isolation for the current build only.
update public.dsp_version_config
  set native_superflux_enabled = 1 where app_version = '1.3.1';
