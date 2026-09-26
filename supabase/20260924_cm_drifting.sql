-- 2026-09-24 — `cm_drifting`: the colour metronome owns the cadence while
-- DRIFTING, not only while locked.
--
-- Start-up showed three looks: watchdog (searching), raw chain `uc` at every due
-- beat (drifting — e580b5e4: 5.8 -> 14.9 s, bursts of 3 swaps/s at 187 BPM),
-- then the metronome (locked). With this on, drifting already runs the locked
-- cadence, so the lock itself changes nothing visible. Never searching.
--
-- Parses outside DspParams, so `remote_cfg.n` cannot show it. Logged as `cmd`.
-- Dark launch: NULL / 0 = locked-only, as today. Revert: 0 or NULL.
alter table dsp_version_config
  add column if not exists cm_drifting double precision;

comment on column dsp_version_config.cm_drifting is
  'Colour metronome also runs while DRIFTING (never searching). 0/NULL = '
  'locked-only, as today. Logged as remote_cfg.cmd.';

update dsp_version_config set cm_drifting = 1 where app_version = '1.6.7';
