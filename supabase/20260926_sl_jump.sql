-- 2026-09-26 — SectionLevel: section intensity → colour jump size (dark; NULL = off).
-- sl_jump       SwapEffect renders the jump size (small/medium/large = B side
--               40/70/100 % of the way from A in HSV) and the transition (hard
--               cut on a drop or while large, crossfade 80–200 ms otherwise).
--               Never changes WHEN a swap fires. Group: host sends it in sync
--               byte 99, clients follow the host's byte.
-- sl_hold_bars  Bars a size holds before it may step DOWN (default 16, 2..32).
-- Telemetry (always, flag on or off): beat_sample.sl_i10/50/90, sl_s/m/l,
-- sl_chg, sl_hard, sl_soft; remote_cfg.slj.
alter table dsp_version_config
  add column if not exists sl_jump double precision,
  add column if not exists sl_hold_bars double precision;
comment on column dsp_version_config.sl_jump is
  'SectionLevel colour-jump size + hard/soft transition. 0/NULL = off. Logged remote_cfg.slj.';
comment on column dsp_version_config.sl_hold_bars is
  'SectionLevel: bars a jump size holds before stepping down. NULL = 16.';
