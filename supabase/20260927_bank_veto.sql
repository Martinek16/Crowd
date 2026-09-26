-- 2026-09-27 — bank_veto: the v2 bank overrules a harmonic-wrong published tempo (dark; NULL = off).
-- Needs nb_v2. When the bank has held one tempo (±1.5 %) for bank_veto_stable_ms (8000;
-- 2000-30000), its confidence >= bank_veto_min_conf (0; 0-1) and published / bank is
-- 2, 1/2, 3:2, 2:3, 4:3 or 3:4 (±4 %), the published tempo takes the bank's.
-- 63f72239: bank 128.0 steady at conf 0.10-0.16 while published 191.8 (BEX 2x the Dart
-- IOI's 96); confidence did not separate right from wandering, stability does.
-- Event bank_veto {bpm}; remote_cfg.bkv.
alter table dsp_version_config
  add column if not exists bank_veto double precision,
  add column if not exists bank_veto_min_conf double precision,
  add column if not exists bank_veto_stable_ms double precision;
comment on column dsp_version_config.bank_veto is
  'v2 bank overrules a harmonic-wrong published tempo (needs nb_v2). 0/NULL = off. Logged remote_cfg.bkv.';
