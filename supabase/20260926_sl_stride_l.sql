-- 2026-09-26 — sl_stride_l: variant of the sl_stride LOUD level (dark; NULL = the level track).
-- 1 = LOUD only for a drop and the 12 bars after it, or a peak (fast intensity above
-- the p90 of the last ~60 s and >= 0.55 for 4 bars in a row); otherwise MEDIUM
-- (the tempo rule); QUIET still from the track. Only matters with sl_stride = 1.
-- 2def916a: the track said LOUD for 66-100 % of Levels / Animals / Bohemian.
-- Logged remote_cfg.ssl.
alter table dsp_version_config
  add column if not exists sl_stride_l double precision;
comment on column dsp_version_config.sl_stride_l is
  'sl_stride LOUD = drop + 12 bars or intensity peak only. 0/NULL = level track. Logged remote_cfg.ssl.';
