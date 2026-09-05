-- native_mic_src / native_mic_field_dim / native_input_gain — 2026-08-05
--
-- Far-field capture levers, from the 1.4.4 telemetry review (16 sessions /
-- ~17 h, single device): avg RMS −21..−35.5 dBFS, SNR 3–16 dB, one session
-- 16 % silence during music. The UNPROCESSED-first source order is
-- deliberately raw but documented-low gain — the main reason capture dies
-- past ~1 m. NEEDS AN APK BUILT AFTER 2026-08-05 (new native + Dart readers);
-- harmless on older builds (unknown keys are ignored).
--
-- native_mic_src (Android, applied at next capture start):
--   0 = UNPROCESSED -> CAMCORDER -> MIC (status quo, default)
--   1 = VOICE_RECOGNITION first (no AGC/NS per docs, higher gain on many
--       devices) -- first B arm to try
--   2 = CAMCORDER first (far-field tuned; device-dependent AGC)
--   3 = MIC first (full OS processing incl. AGC — last resort arm)
--   The session's audio_config event now logs the ACTUAL source that
--   initialized ("unprocessed"/"voice_recognition"/...), so arms are
--   attributable per session.
--
-- native_mic_field_dim (Android API 29+, applied live): -1 wide .. 1 zoom,
--   0 = don't call (default). Best-effort — silently a no-op on devices
--   without mic-zoom support.
--
-- native_input_gain (iOS, applied on session activation + after
--   interruptions): 0..1 analog gain where isInputGainSettable; -1 = never
--   touch (default). Suggested B arm: 1.0.
--
-- A/B expectation (B arm vs baseline at the same listening distance):
--   avg_rms_db UP, snr_est UP, silence findings and swap_droughts DOWN,
--   good_ratio UP. Watch osf_gate_eff/goff_sd for AGC pumping side-effects
--   on arms 2/3 — if goff_sd rises materially the source's AGC is smearing
--   onsets and that arm dies.
-- Revert (each key independently): set it back to NULL.

alter table public.dsp_version_config
  add column if not exists native_mic_src double precision,
  add column if not exists native_mic_field_dim double precision,
  add column if not exists native_input_gain double precision;

comment on column public.dsp_version_config.native_mic_src is
  'Android capture source order: 0/null=UNPROCESSED first (status quo), 1=VOICE_RECOGNITION first, 2=CAMCORDER first, 3=MIC first. Applied at next capture start.';
comment on column public.dsp_version_config.native_mic_field_dim is
  'Android API 29+ mic field dimension: -1 wide..1 zoom, 0/null=leave OS default. Applied live.';
comment on column public.dsp_version_config.native_input_gain is
  'iOS analog input gain 0..1 where settable; -1/null=do not touch.';
