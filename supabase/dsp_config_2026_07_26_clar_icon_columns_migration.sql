-- Unlock the sound-quality coaching icon — 2026-07-26
--
-- `clar_icon_enabled` / `clar_icon_good` / `clar_icon_bad` are read straight
-- from the config map in visualizer_screen._applyQualityIconConfig() rather
-- than through the DspParams registry, so the 07-26 registry-unlock migration
-- did not cover them. Without a column the icon could never be switched on in
-- the field: `_qIconEnabled` stayed false forever and the legacy live-RMS
-- meter was the only thing users ever saw. That is a hard-lock.
--
-- ZERO behaviour change: all three columns are added NULL, and the Dart side
-- only applies values that arrive as numbers, so a NULL column is identical to
-- "not present". fetchDspVersionConfig() selects *, so no app change is needed
-- for the columns to be picked up once a value is set.
--
-- Enabling is a live UI change — one lever at a time. Revert:
--   update dsp_version_config set clar_icon_enabled = null
--     where app_version = '<version>';

alter table public.dsp_version_config
  add column if not exists clar_icon_enabled double precision,
  add column if not exists clar_icon_good     double precision,
  add column if not exists clar_icon_bad      double precision;

comment on column public.dsp_version_config.clar_icon_enabled is
  'Show the 3-tier sound-quality coaching icon instead of the legacy live-RMS '
  'mic meter. >= 0.5 = on. Dart default 0 (off).';
comment on column public.dsp_version_config.clar_icon_good is
  'Normalised quality at/above which the icon reads good (3 green bars). '
  'Dart default 0.6, clamped to 0..1.';
comment on column public.dsp_version_config.clar_icon_bad is
  'Normalised quality below which the icon reads bad (1 red bar). Dart default '
  '0.3, clamped to 0..1 and forced below clar_icon_good.';

-- No values set: this migration only unlocks.
