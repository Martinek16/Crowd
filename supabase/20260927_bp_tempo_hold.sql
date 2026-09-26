-- 2026-09-27 — bp_tempo_hold: no new tempo while the drums are out (dark; NULL = off).
-- After bp_hold_bars (2; 1-8) bars of beat presence below bp_hold_low (0.25; 0.05-0.6)
-- the published tempo is the last one measured with presence >= 0.5; dwell/BEX/IOI keep
-- measuring underneath. At the release a 1 / 2x / 1/2 / 3:2 / 2:3 of the held tempo keeps
-- the held one (same song), anything else is a new song and stands at once.
-- 2def916a replay: published tempo right 67 -> 83 % (One More Time 37 -> 91 %: 79.9 -> 123,
-- DYWC 64 -> 98 %, D.R.E. 95 -> 81 %); 63f72239 71 -> 68 %; t5 readapt 4.2 -> 9.2 s;
-- other goldens, noise and speech unchanged. Event bp_hold; remote_cfg.bph.
alter table dsp_version_config
  add column if not exists bp_tempo_hold double precision,
  add column if not exists bp_hold_low double precision,
  add column if not exists bp_hold_bars double precision;
comment on column dsp_version_config.bp_tempo_hold is
  'Hold the published tempo while beat presence is low. 0/NULL = off. Logged remote_cfg.bph.';
