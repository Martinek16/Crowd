-- Loudness-adaptivity knobs — 2026-07-25
--
-- Session 1f9983ac (1.3.1, SM-G780G) swept rms_db from -25 to -52 in one run.
-- The relative machinery tracked it well: noise floor 0.029 -> 0.0016 (18x),
-- SNR stayed 1.1-2.3 across the whole sweep, gate_pass degraded smoothly
-- 0.98 -> 0.59 with no cliff, lock held 1.000 down to -42 dB.
--
-- What did NOT adapt: swaps collapsed 3.15 -> 0.40 per sample below -45 dB
-- while gate_pass was still 0.86 and locked_pct 1.000. The driver is
-- silent_pct 0.72-0.86 — i.e. the FIXED absolute silence gate, not the
-- SNR gate and not the beat grid.
--
-- Root cause: native_silence_rms exists in the DspParams registry but has no
-- column in dsp_version_config, so it is pinned to the Dart default 0.003 in
-- the field and cannot be tuned. 79 of 129 registry keys are in that state;
-- this migration unlocks the loudness family only.
--
-- All keys are already parsed by Dart/Kotlin/Swift — no app change required.

alter table public.dsp_version_config
  add column if not exists native_silence_rms      double precision,
  add column if not exists native_adaptive_osf_k   double precision,
  add column if not exists aa_ng_slope             double precision,
  add column if not exists ae_silence_thresh       double precision,
  add column if not exists ae_presence_thresh      double precision,
  add column if not exists vs_noise_gate_cutoff    double precision;

comment on column public.dsp_version_config.native_silence_rms is
  'RMS below which native audio counts as silent (gates OSF). Dart default 0.003, clamp [0.002, 0.030]. Binding constraint below -45 dB.';
comment on column public.dsp_version_config.native_adaptive_osf_k is
  'Spread multiplier in adaptive OSF thresh = p50 + k*(p90-p50). Dart default 1.5, clamp [0.5, 3.0].';
comment on column public.dsp_version_config.aa_ng_slope is
  'SNR ramp width of the Dart noise gate above aa_ng_knee. Dart default 0.5, clamp [0.2, 1.5].';
comment on column public.dsp_version_config.ae_silence_thresh is
  'Short-EMA energy below which AcousticEvidence calls silence. Dart default 0.03, clamp [0.005, 0.08].';
comment on column public.dsp_version_config.ae_presence_thresh is
  'Short-EMA energy above which music is present. Dart default 0.08, clamp [0.03, 0.20].';
comment on column public.dsp_version_config.vs_noise_gate_cutoff is
  'Noise-gate mask above which isBeat is accepted. Dart default 0.6, clamp [0.3, 0.9].';

-- B-arm for 1.3.1: only the lever the sweep actually implicated.
-- The others stay NULL (= Dart default) so this stays a single-lever test.
-- Guard: silent_pct at loud levels must stay ~0, force_swaps must stay 0,
-- and swaps/min in true silence must stay near 0. If false beats appear in
-- breakdowns, raise back to 0.003.
update public.dsp_version_config set
    native_silence_rms = 0.002
  where app_version = '1.3.1';
