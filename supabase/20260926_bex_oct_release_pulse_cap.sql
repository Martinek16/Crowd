-- 2026-09-26 — held-octave release and brightness-pulse cap (dark; NULL = off).
-- bex_oct_release  BEX live + Dart IOI agree (±4 %) for bex_oct_beats beats on a
--                  tempo ~½ or ~2× the held one (±6 %) → take BEX's value (one
--                  value, never an average); BEX hold and dwell adopt it.
-- bex_oct_beats    default 8, clamp 4-32
-- pulse_cap        no brightness pulses while BarCadence owns the colour
-- Logged remote_cfg.bxor / plc; release as the `bex_oct_release` event.
alter table dsp_version_config
  add column if not exists bex_oct_release double precision,
  add column if not exists bex_oct_beats double precision,
  add column if not exists pulse_cap double precision;
comment on column dsp_version_config.bex_oct_release is
  'Release a held tempo when BEX live + IOI agree on its octave for bex_oct_beats beats. 0/NULL = off. Logged remote_cfg.bxor.';
comment on column dsp_version_config.bex_oct_beats is
  'Agreement length for bex_oct_release, beats. Default 8, clamp 4-32.';
comment on column dsp_version_config.pulse_cap is
  'No brightness pulses while BarCadence owns the colour. 0/NULL = off. Logged remote_cfg.plc.';
