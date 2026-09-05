-- native_mic_src = 1 (VOICE_RECOGNITION first) — 2026-08-05
--
-- B arm of the far-field capture A/B. After the toa+anchor win (bpm jumps
-- −85 %, half-time cadence dominant) the dominant remaining problem set is
-- input level at distance: silence 5.9/h + droughts 5.3/h unchanged, one
-- session at −55 dBFS avg RMS with 406 beats in 29 min. audio_config.source
-- confirms the device runs UNPROCESSED (raw, documented-low gain).
--
-- VOICE_RECOGNITION: per Android docs no AGC/noise suppression, but a hotter
-- tuning than UNPROCESSED on many devices. Fallback chain stays
-- VOICE_RECOGNITION -> CAMCORDER -> MIC.
--
-- Rollout note: micSrcPref lands via the async config fetch AFTER the first
-- capture start of a fresh app process, so the FIRST visualizer session after
-- an app launch still runs the old source; every subsequent capture start
-- (re-enter visualizer, resume) uses VOICE_RECOGNITION. Verify per session
-- via audio_config.source ("voice_recognition" vs "unprocessed").
--
-- A/B expectation at the same listening distance: avg_rms_db UP, snr_est UP,
-- silence + swap_drought findings DOWN, good_ratio UP. Kill criteria: goff_sd
-- up materially (onset smear) or beat quality down -> revert.
-- Revert: update public.dsp_version_config set native_mic_src = null
--           where app_version = '1.4.4';

update public.dsp_version_config
  set native_mic_src = 1
  where app_version = '1.4.4';
