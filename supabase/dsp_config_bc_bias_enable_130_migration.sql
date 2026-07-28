-- Enable the integral grid-phase-bias corrector (bc_bias) for 1.3.0.
-- BeatClock's phase corrector is proportional-only and leaves a steady-state
-- grid-early offset that is a ~constant fraction (~17%) of the beat period.
-- In ms that scales with tempo: ~-55ms at 184 BPM (barely visible) but
-- ~-120ms at the true 90 BPM (clearly early). AdaptiveFireLead only fixes the
-- swap fire; the flash overlay / pulse glow / anti-strobe fire on the raw
-- early grid. GridPhaseBias (already wired into BeatClock, dark-launched)
-- adds the integral leg that pulls goff -> 0 for the whole grid.
-- Other bc_bias_* params keep Dart defaults (gain 0.10, max_step 6ms/beat,
-- ema_alpha 0.05, min_samples 4, max_bias 120ms, stale 4000ms).

alter table public.dsp_version_config
  add column if not exists bc_bias_enabled double precision;

comment on column public.dsp_version_config.bc_bias_enabled is
  'BeatClock integral grid-phase-bias corrector (GridPhaseBias). Pulls steady-state grid-early offset (goff) toward 0 for all grid-relative visuals. Dart default OFF; NULL leaves it off.';

update public.dsp_version_config set bc_bias_enabled = 1 where app_version = '1.3.0';
