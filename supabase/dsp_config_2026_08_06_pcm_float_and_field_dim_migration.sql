-- native_pcm_float (new column, dark) + native_mic_field_dim = 1.0 for 1.4.5
-- — 2026-08-06
--
-- Far-field round 2, after the VOICE_RECOGNITION arm was killed (Samsung AGC:
-- hot/compressed, adapters railed, ~5 min dead visuals). Both remaining
-- levers stay in the RAW domain on top of UNPROCESSED:
--
-- native_mic_field_dim = 1.0 (flip now, works on APK 1.4.5+34):
--   API 29+ "mic zoom" toward the sound source. Best-effort — silently a
--   no-op on devices without support, so a null visual change is a possible
--   (and informative) outcome. A/B at the same distance: avg_rms_db UP,
--   snr_est UP, silence/droughts DOWN; visuals must not regress close-up.
--   Revert: set native_mic_field_dim = null for 1.4.5.
--
-- native_pcm_float (new column, ships NULL = dark; needs APK built after
-- 2026-08-06): Android ENCODING_PCM_FLOAT capture instead of pcm16 — at
-- −35 dBFS pcm16 leaves ~10 effective bits, float exposes the HAL's 24-bit
-- path where present. Read loop feeds the same normalized pipeline; any init
-- failure falls back to pcm16. Attribution: audio_config.source gets a
-- "_f32" suffix. Flip to 1 only AFTER the field_dim arm is judged, one lever
-- at a time. Revert: native_pcm_float = null.
--
-- Also in the same APK: native_silence_rms clamp floor 0.002 -> 0.001
-- (Dart-side clamp only, shipped value unchanged) — session c76ec969 played
-- at rms ~0.0018 (−55 dBFS) and the old floor gated the music out.

alter table public.dsp_version_config
  add column if not exists native_pcm_float double precision;

comment on column public.dsp_version_config.native_pcm_float is
  'Android f32 capture (ENCODING_PCM_FLOAT) instead of pcm16; falls back to pcm16 on init failure. 0/null = pcm16 (status quo).';

update public.dsp_version_config
  set native_mic_field_dim = 1.0
  where app_version = '1.4.5';
