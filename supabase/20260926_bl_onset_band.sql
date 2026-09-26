-- 2026-09-26 — onset-phase signal selector (dark; NULL = 0 = rise of bands 0+1).
-- 1 = bands[0] only, 2 = rise normalised by its ~1-beat mean, 3 = b0 + 0.5*b1.
-- Offline: 0 is best (on-target 99.2 %); 1 lags 0.14 beat (on-target 53.5 %).
alter table dsp_version_config
  add column if not exists bl_onset_band double precision;
comment on column dsp_version_config.bl_onset_band is
  'OnsetPhaseTracker input: 0 b0+b1 rise (default), 1 b0, 2 normalised rise, 3 b0+0.5*b1.';
