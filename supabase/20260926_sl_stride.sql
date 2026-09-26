-- 2026-09-26 — sl_stride: colour rate follows the section level (dark; NULL = off).
-- Loud part / drop -> every beat (every 2nd above 170 BPM, photosensitivity floor),
-- normal -> the tempo rule, quiet part -> once a bar (4/4, gap <= 4.5 s).
-- Stricter hysteresis than sl_jump: up 4 bars (drop: 1), down 4 bars and 16 bars
-- after the last step up. Changes only where a bar opens (gaps 1/2/4 beats).
-- Group host: the shared grid's swapStride follows it, re-anchored on a downbeat.
-- Telemetry (always, shadow while off): beat_sample.sls1/sls2/sls4, sls_chg;
-- event sl_stride_chg {from, to, lvl}; remote_cfg.sls.
alter table dsp_version_config
  add column if not exists sl_stride double precision;
comment on column dsp_version_config.sl_stride is
  'Colour rate follows the section level (1/tempo rule/4 beats). 0/NULL = off. Logged remote_cfg.sls.';
