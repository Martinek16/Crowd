-- 2026-09-26 — anti-phase test, same-tempo prior, jump confidence gate (dark).
--
-- bc_antiphase        onset (bands 0+1 rise) at the grid beat vs the "and", 8
--                     beats, on every (re)entry / coast end / re-seed; flips
--                     the phase fed to BarCadence by half a beat (0/NULL = off)
-- bc_antiphase_ratio  verdict ratio, default 1.3, clamp 1.05-3; also needs 6
--                     of 8 beats agreeing; a tie sides with the coasted phase
-- bc_same_tempo_prior BeatClock: after searching, same tempo (±3 %) + 3
--                     confirmations = locked at once (0/NULL = off)
-- bl_jump_min_conf    bl_jump_* counts only at bpmConfidence >= this (0.8)
alter table dsp_version_config
  add column if not exists bc_antiphase double precision,
  add column if not exists bc_antiphase_ratio double precision,
  add column if not exists bc_same_tempo_prior double precision,
  add column if not exists bl_jump_min_conf double precision;

comment on column dsp_version_config.bc_antiphase is
  'Anti-phase test on the grid phase BarCadence follows. 0/NULL = off. Logged remote_cfg.bcap.';
comment on column dsp_version_config.bc_antiphase_ratio is
  'Anti-phase verdict ratio. Default 1.3, clamp 1.05-3.';
comment on column dsp_version_config.bc_same_tempo_prior is
  'BeatClock: same-tempo re-lock after searching in 3 confirmations. 0/NULL = off. Logged remote_cfg.bcsp.';
comment on column dsp_version_config.bl_jump_min_conf is
  'BarCadence jump rule minimum bpmConfidence. Default 0.8, clamp 0-1.';
