-- 1.4.5 config row — 2026-08-05
--
-- Version bump 1.4.4+33 -> 1.4.5+34 exists purely to give the far-field mic
-- A/B a clean telemetry line: app_sessions only records app_version (no build
-- number), and "1.4.4" is by now a mix of old-APK, new-APK-before-flags and
-- new-APK-with-flags sessions. Every 1.4.5 session is: new APK + toa_enabled=1
-- + se_color_anchor_downbeat=1 + native_mic_src=1 (VOICE_RECOGNITION first).
--
-- The row is a full copy of 1.4.4 at flip time (applied via a %ROWTYPE copy so
-- every column carries over; only app_version / first_seen_at / notes differ).
-- Compare 1.4.5 against pre-2026-08-05 1.4.4 sessions: avg_rms_db UP, snr_est
-- UP, silence + swap_drought DOWN at the same distance; bpm_jump ~2/h and the
-- half-time cadence must hold. Mic-arm kill: goff_sd up -> native_mic_src=NULL.

DO $$
DECLARE r public.dsp_version_config%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.dsp_version_config WHERE app_version = '1.4.4';
  IF NOT FOUND THEN RAISE EXCEPTION 'source row 1.4.4 missing'; END IF;
  r.app_version := '1.4.5';
  r.first_seen_at := now();
  r.notes := 'copy of 1.4.4 @ 2026-08-05: toa=1, color_anchor=1, mic_src=1 (far-field A/B line)';
  INSERT INTO public.dsp_version_config VALUES (r.*);
END $$;
