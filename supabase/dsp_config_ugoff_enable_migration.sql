-- Effect-independent grid-offset probe (ugoff). Enables per-effect beat-timing
-- telemetry: the same offset measurement SwapEffect emits as `goff`, but sampled
-- for ALL effects (flow/pulse/flash), so timing quality is no longer blind on
-- 3 of 4 effects. Purely additive telemetry — does NOT feed AdaptiveFireLead or
-- GridPhaseBias (bc_bias); the existing goff path stays bit-for-bit unchanged.
-- Dart default OFF. On basic sessions ugoff should track goff (validation).
-- Optional companion key ugoff_onset_min keeps its Dart default (0.5, clamp
-- 0.2-0.8) when NULL.

alter table public.dsp_version_config
  add column if not exists ugoff_enabled double precision;

comment on column public.dsp_version_config.ugoff_enabled is
  'Effect-independent grid-offset probe (GridOffsetProbe). Emits ugoff/ugoff_n/ugoff_min/ugoff_max/ugoff_sd in beat_sample for every effect, mirroring SwapEffect goff. Additive telemetry only. Dart default OFF; NULL leaves it off.';

-- Dark-launch B arm: turn on for 1.3.0 to collect per-effect timing.
update public.dsp_version_config set ugoff_enabled = 1 where app_version = '1.3.0';
