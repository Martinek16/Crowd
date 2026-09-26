-- 2026-09-24 — `cm_bar_lock`: one rule for WHEN the colour changes (BarCadence).
--
-- The colour instant comes from a flywheel on the grid phase (period from the
-- smoothed tempo, phase pulled 15 % toward each observed fire-point crossing),
-- every Nth beat with N in {1, 2}: < bl_slow_bpm every beat, > bl_fast_bpm
-- every second beat, dead band keeps what it has, bar-aligned at (re)start.
-- Bypasses the metronome tick, the chain colour and the phase-guard park.
--
-- Offline golden replay (32 music traces): one gap class >= 92.4 % on every
-- trace (28 of 32 >= 97 %), 0 % gaps of 3+ beats; before 0-99 % mixed.
--
-- Parsed by the effect, not DspParams: logged as remote_cfg.bll.
-- Dark launch: NULL / 0 = off. Revert: cm_bar_lock = 0.
alter table dsp_version_config
  add column if not exists cm_bar_lock double precision,
  add column if not exists bl_slow_bpm double precision,
  add column if not exists bl_fast_bpm double precision,
  add column if not exists bl_hold_ms double precision,
  add column if not exists bl_phase_gain double precision;

comment on column dsp_version_config.cm_bar_lock is
  'BarCadence owns the colour instant: grid-phase flywheel, stride {1,2}. '
  '0/NULL = off. Logged as remote_cfg.bll.';
comment on column dsp_version_config.bl_slow_bpm is
  'BarCadence: below this smoothed BPM swap every beat. Default 120, clamp 60-200.';
comment on column dsp_version_config.bl_fast_bpm is
  'BarCadence: above this smoothed BPM swap every 2nd beat. Default 140, clamp 60-220.';
comment on column dsp_version_config.bl_hold_ms is
  'BarCadence: how long a new stride must be wanted before adoption. Default 8000.';
comment on column dsp_version_config.bl_phase_gain is
  'BarCadence: share of each observed grid phase error taken. Default 0.15, clamp 0-1.';

update dsp_version_config set cm_bar_lock = 1 where app_version = '1.6.7';

-- 2026-09-25: frequency term after field session cdcd0f32 (swaps 0.1-0.3 beat late
-- when the grid runs 1-3 % off the reported BPM).
alter table dsp_version_config
  add column if not exists bl_freq_gain double precision;
comment on column dsp_version_config.bl_freq_gain is
  'BarCadence: share of each observed phase error folded into the period. Default 0.006, clamp 0-0.05.';
