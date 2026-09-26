-- 2026-09-26 — BarCadence transition handling (dark; every column NULL = off).
--
-- bl_coast_ms        keep the flywheel on the last tempo through `searching` /
--                    a frame gap instead of resetting (0 = off, clamp 0-30000)
-- bl_acq_beats       fast gear after a re-seed or two consistent >0.25-beat
--                    grid errors, for N beats then a linear ramp (0 = off, 0-16)
-- bl_acq_phase_gain  fast-gear phase gain (default 0.5, clamp 0-1)
-- bl_acq_tempo_alpha fast-gear tempo EMA (default 0.25, clamp 0-1)
-- bl_jump_pct        tempo > this % off the anchor ... (0 = off, clamp 0-20)
-- bl_jump_beats      ... for this many beats re-seeds at once (default 3, 1-8)
-- bl_stride_per_song stride chosen at (re)seed only, no dead band (0/1)
-- bl_stride_split    split for bl_stride_per_song (default 128, clamp 60-220)
--
-- Offline golden transition traces (t1-t5), readapt_ms vs the true beat /
-- vs where the swaps settled: see docs/CHANGELOG.md 2026-09-26.
alter table dsp_version_config
  add column if not exists bl_coast_ms double precision,
  add column if not exists bl_acq_beats double precision,
  add column if not exists bl_acq_phase_gain double precision,
  add column if not exists bl_acq_tempo_alpha double precision,
  add column if not exists bl_jump_pct double precision,
  add column if not exists bl_jump_beats double precision,
  add column if not exists bl_stride_per_song double precision,
  add column if not exists bl_stride_split double precision;

comment on column dsp_version_config.bl_coast_ms is
  'BarCadence: coast on the last tempo through searching / frame gaps, ms. 0/NULL = off. Logged remote_cfg.blc.';
comment on column dsp_version_config.bl_acq_beats is
  'BarCadence: fast-gear beats after re-seed / consistent >0.25-beat error. 0/NULL = off. Logged remote_cfg.bla.';
comment on column dsp_version_config.bl_jump_pct is
  'BarCadence: tempo jump % that re-seeds after bl_jump_beats. 0/NULL = off. Logged remote_cfg.blj.';
comment on column dsp_version_config.bl_stride_per_song is
  'BarCadence: stride chosen at (re)seed only, split bl_stride_split. 0/NULL = off. Logged remote_cfg.blsp.';
