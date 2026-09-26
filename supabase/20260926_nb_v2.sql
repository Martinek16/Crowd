-- 2026-09-26 — nb_v2: native resonator bank v2, Android (dark; NULL = the shipped bank).
-- 2-BPM candidates (71), fractional lag, comb over 1/2/3 periods, 0.98 memory,
-- winner hysteresis 1.25, kick band (40-250 Hz rise) mixed into the bank input.
-- Session 2def916a: the 5-BPM bank held 85 (= 2/3 of 128 / ~123) for 8 min and
-- pulled the Dart IOI with it. Offline (native_sim BANKCMP=1, all golden WAVs):
-- true tempo 48 % -> 100 %, 3:2 / 4:3 23 % -> 0 %, noise/speech confident 0 %.
-- nb_v2_kick_mix: share of the kick rise in the bank input (0.7; 0-1).
-- Salience rises ~10x under v2 (71 candidates): retune nat_salience_min if used.
-- iOS has an older bank (different prior/confidence) and does not read nb_v2.
-- Telemetry (always): beat_sample.bank_bpm, bank_conf, bk_r1/r2/rh/r32/r43/ro;
-- remote_cfg.nb2 / nbk.
alter table dsp_version_config
  add column if not exists nb_v2 double precision,
  add column if not exists nb_v2_kick_mix double precision;
comment on column dsp_version_config.nb_v2 is
  'Native resonator bank v2 (Android). 0/NULL = shipped bank. Logged remote_cfg.nb2.';
comment on column dsp_version_config.nb_v2_kick_mix is
  'nb_v2: kick-band share of the bank input, 0-1. NULL = 0.7. Logged remote_cfg.nbk.';
