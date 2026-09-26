-- 2026-09-26 — rolling anti-phase test (dark; NULL = off).
-- While in scope, back-to-back 8-beat windows; flip only when two windows in a
-- row (16 beats) both pass bc_antiphase_ratio and 6/8 votes. Needs bc_antiphase.
-- Logged as remote_cfg.bcar; flips as the `antiphase_flip` event (why=rolling).
alter table dsp_version_config
  add column if not exists bc_antiphase_rolling double precision;
comment on column dsp_version_config.bc_antiphase_rolling is
  'Rolling anti-phase test (16-beat confirmation). 0/NULL = off. Logged remote_cfg.bcar.';
