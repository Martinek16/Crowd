-- 2026-09-26 — BarCadence phase from onsets at the arbiter tempo (dark; NULL = off).
-- bl_onset_phase      use OnsetPhaseTracker instead of the native PLL phase
-- bl_onset_conf_min   peak/mean below which BarCadence coasts (default 3, 1.2-10)
-- bl_onset_mem_beats  histogram memory in beats (default 10, 4-16)
-- Telemetry: beat_sample op_d / op_c / op_t; remote_cfg.blop.
alter table dsp_version_config
  add column if not exists bl_onset_phase double precision,
  add column if not exists bl_onset_conf_min double precision,
  add column if not exists bl_onset_mem_beats double precision;
comment on column dsp_version_config.bl_onset_phase is
  'BarCadence phase from bands 0+1 onset histogram at the arbiter tempo (PLL phase unused). 0/NULL = off. Logged remote_cfg.blop.';
comment on column dsp_version_config.bl_onset_conf_min is
  'Onset-phase confidence (peak/mean) gate. Default 3, clamp 1.2-10.';
comment on column dsp_version_config.bl_onset_mem_beats is
  'Onset-phase histogram memory in beats. Default 10, clamp 4-16.';
