-- DTN session-percentile extension (Phase 5, device parity) — 2026-07-27
--
-- Fixed gate constants produce wildly different pass rates across phone
-- models (v1.3.0: ucm 20–55 % of sessions, goff spread model-dependent)
-- because each mic's clarity / native-conf / rms distributions sit in
-- different ranges. DeviceThresholdNormalizer already self-normalizes
-- osfTrigger/subBassTrigger; this extension applies the same
-- baseline+running-max percentile pattern to three more thresholds:
--   * clarity gate floor      (native gate, capped at aa_native_gate_clarity)
--   * raw native-conf floor   (native gate, capped at aa_native_gate_conf)
--   * noise-floor abs minimum (replaces aa_nf_abs_min when active)
-- Activation requires dtn_min_samples sightings; before that (and with the
-- flag off) all static thresholds are bit-exact (unit tests in
-- test/audio/dtn_extension_test.dart).
-- A/B expectation: cross-model variance of ucm share and goff drops; good
-- devices unchanged (caps allow relax-only).

alter table public.dsp_version_config
  add column if not exists dtn_ext_enabled     double precision,
  add column if not exists dtn_clar_percentile double precision,
  add column if not exists dtn_clar_floor      double precision,
  add column if not exists dtn_conf_percentile double precision,
  add column if not exists dtn_conf_floor      double precision,
  add column if not exists dtn_nf_percentile   double precision,
  add column if not exists dtn_min_samples     double precision;

comment on column public.dsp_version_config.dtn_ext_enabled is
  'Enable DTN session-percentile extension for clarity/native-conf/nf-abs-min (>=0.5 = on). Dart default OFF.';
comment on column public.dsp_version_config.dtn_clar_percentile is
  'Percentile of the device clarity range used as the relative gate floor. Dart default 0.85, clamp [0.5, 0.99].';
comment on column public.dsp_version_config.dtn_clar_floor is
  'Absolute floor for the relative clarity gate. Dart default 0.25, clamp [0.10, 0.45].';
comment on column public.dsp_version_config.dtn_conf_percentile is
  'Percentile of the device raw native-conf range used as the relative gate floor. Dart default 0.85, clamp [0.5, 0.99].';
comment on column public.dsp_version_config.dtn_conf_floor is
  'Absolute floor for the relative native-conf gate. Dart default 0.08, clamp [0.03, 0.40].';
comment on column public.dsp_version_config.dtn_nf_percentile is
  'Fraction from the device quietest rms toward its baseline used as nf abs-min. Dart default 0.10, clamp [0, 0.5]. Output clamped [0.0005, 0.005].';
comment on column public.dsp_version_config.dtn_min_samples is
  'Frames of session distribution required before the extension activates. Dart default 300, clamp [50, 3000].';
