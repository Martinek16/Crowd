-- 2026-09-27 — brt_env: screen brightness as a slow envelope of the music (dark; NULL = off).
-- Target from SectionLevel intensity (60 %) and beat presence (40 %), 0.65-1.0 of the
-- ceiling (never below the floor); up tau 0.4 s, down tau 4 s; no beat modulation.
-- Replaces the 4 s LPF of the post-AutoGain energyLevel (flat all session).
-- Telemetry (always): beat_sample.brt_10/50/90, bp_10/50/90 (beat presence per bar).
-- Logged remote_cfg.bre.
alter table dsp_version_config
  add column if not exists brt_env double precision;
comment on column dsp_version_config.brt_env is
  'Brightness from section intensity + beat presence, slow envelope. 0/NULL = off. Logged remote_cfg.bre.';
