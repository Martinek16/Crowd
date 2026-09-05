-- Metronomic colour cadence (ColorMetronome, cm_*).
--
-- The colour rate used to be decided inside the beat chain's FIRE branch:
-- swap whenever a fire passes a stride test plus a tempo-relative minimum gap
-- (se_color_min_gap_frac). Session c3de9c15 (1.4.7, 30 min, radio, SM-G780G)
-- measured what that produces: 62 swap_burst events (3 swaps inside 1 s), all
-- tagged path 'uc', spaced ~330 ms — exactly the 0.55-beat min gap at 111 BPM.
-- Swaps per beat came out at 0.576, neither every beat nor every other one.
-- The same branch also withholds the colour during an onset drought, so the
-- show freezes on one colour while the brightness keeps pulsing.
--
-- With cm_enabled the metronome counts the chain's grid tick (COAST included)
-- and swaps every N beats, N committed from a smoothed tempo. One swap per N
-- beats by construction: no min-gap test can be violated and no evidence
-- drought can withhold the colour.
--
-- All columns nullable; NULL leaves the Dart default, so untouched versions
-- keep behaving exactly as before.

alter table public.dsp_version_config
  add column if not exists cm_enabled double precision,
  add column if not exists cm_slow_ms double precision,
  add column if not exists cm_stride_hold_ms double precision,
  add column if not exists cm_break_stride double precision,
  add column if not exists cm_burst_ms double precision,
  add column if not exists cm_min_conf double precision,
  add column if not exists cm_drop_break double precision;

comment on column public.dsp_version_config.cm_enabled is
  'ColorMetronome: 1 = the metronome is the colour-rate authority on the chain path (stride/min-gap/ucm-demotion bypassed), 0 = legacy evidence-first gauntlet. Dart default 0.';
comment on column public.dsp_version_config.cm_slow_ms is
  'ColorMetronome: beat length (ms) at or above which the colour changes every beat; below it every other beat. Dart default 400 (=150 BPM), clamp 250-900. Hysteretic +/-8 %.';
comment on column public.dsp_version_config.cm_stride_hold_ms is
  'ColorMetronome: how long a different stride must stay wanted before it is adopted. This is what makes the colour immune to a grid that re-phases (6.66 BPM per 10 s window measured). Dart default 5000, clamp 0-30000.';
comment on column public.dsp_version_config.cm_break_stride is
  'ColorMetronome: beats between swaps during a breakdown — rarer but still in rhythm. Shrunk automatically if stride*beat would reach the 7 s colour watchdog. Dart default 4, clamp 1-8.';
comment on column public.dsp_version_config.cm_burst_ms is
  'ColorMetronome: a genuine sustained acceleration (DJ ramp) lasting this long forces every-beat colour regardless of tempo. A step change in the estimate is rejected as a jump, not a ramp. Dart default 4000, clamp 500-20000.';
comment on column public.dsp_version_config.cm_min_conf is
  'ColorMetronome: below this bpm confidence the metronome is not the authority and the legacy evidence-first path runs. Dart default 0.5, clamp 0-1.';
comment on column public.dsp_version_config.cm_drop_break is
  'ColorMetronome: 1 = a drop / section change may spend one out-of-pattern swap (still on the grid) and restart the bar phase. Dart default 1.';

-- B arm for 1.4.7. Older builds ignore unknown keys, so this is inert until an
-- APK carrying the module is installed.
-- Revert: update public.dsp_version_config set cm_enabled = 0 where app_version = '1.4.7';
update public.dsp_version_config set cm_enabled = 1 where app_version = '1.4.7';
