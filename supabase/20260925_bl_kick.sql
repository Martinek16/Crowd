-- 2026-09-25 — BarCadence steered by HEARD kicks (bl_kick_*).
--
-- Beat probe on 40c5a600 (1.6.7+75): swaps vs heard kick +6 ms at 126 BPM but
-- -56 ms at 124, +117 ms at 114, 43 % on the "and" at 151 — the grid is where
-- the phase goes wrong. A kick that belongs to the ONE clear peak of recent
-- kick phases pulls the flywheel (bl_kick_gain); two peaks (kick + off-beat
-- bass) = kicks abstain and the grid steers. Grid keeps tempo and start.
--
-- Offline golden, 32 music traces: on-beat (compensated) a3.sal3 22 -> 87 %,
-- a3.sim0 8 -> 86 %, a3.kick 81 -> 95 %, b1.sim0 75 -> 86 % (half-beat offset
-- fixed); house b3 unchanged; cadence unchanged; noise never-freeze held.
--
-- Logged as remote_cfg.blkg. Revert: bl_kick_gain = 0.
alter table dsp_version_config
  add column if not exists bl_kick_gain double precision,
  add column if not exists bl_grid_gain_kick double precision,
  add column if not exists bl_kick_window double precision,
  add column if not exists bl_kick_thresh double precision;

comment on column dsp_version_config.bl_kick_gain is
  'BarCadence: share of a heard kick''s error taken (0 = off). Default 0, clamp 0-0.5.';
comment on column dsp_version_config.bl_grid_gain_kick is
  'BarCadence: grid phase gain while kicks steer. Default 0, clamp 0-1.';
comment on column dsp_version_config.bl_kick_window is
  'BarCadence: half-width (beats) of the kick peak a kick must belong to. Default 0.1, clamp 0.05-0.25.';
comment on column dsp_version_config.bl_kick_thresh is
  'KickEdge: bands 0+1 rise that counts as a kick. Default 0.10, clamp 0.02-1.';

update dsp_version_config set bl_kick_gain = 0.15 where app_version = '1.6.7';
