-- native_mic_src -> NULL (kill VOICE_RECOGNITION arm) — 2026-08-06
--
-- The B arm lost on visuals AND telemetry after ~40 min of testing:
--  * Session 3ac4fb8a (31 min, VR): avg RMS **-7.7 dBFS** (unprocessed runs
--    -21..-35) — Samsung's VOICE_RECOGNITION path applies its own AGC and
--    delivers hot, compressed audio despite the docs. AutoGain sat railed at
--    its 0.5 minimum in 56 % of windows.
--  * Live session 5ffe98d8 (mic NEXT TO the speaker): owner reports ~5 min of
--    barely-moving visuals before it becomes "approximately ok". Telemetry
--    matches: adaptive beat thresh crawls 0.19 -> 0.55 (its MAX, railed) over
--    ~220 s, venue_cal marks itself unreliable:true, 12 bpm_jumps in the
--    first 5 min (~140/h vs ~2/h yesterday), used-BPM flaps 80<->135.6 (4:3 /
--    4:5 — outside TOA families) while native dbpm holds a steady ~101.
--  * good_ratio 0.42 / clarity 0.45 — no better than unprocessed even close
--    up: the loudness is compression, not signal quality.
--
-- Root lesson: every slow adapter (AutoGain, adaptive thresh, venue cal,
-- learned per-device overrides, DTN percentiles) was trained on UNPROCESSED;
-- an AGC-processed source both invalidates that state AND clips against the
-- adapters' clamp ranges, so the pipeline can never fully compensate. Future
-- source arms would need source-keyed learned state + a re-calibration on
-- source change; not worth it — the far-field fix should raise gain in the
-- RAW domain instead (native_mic_field_dim on top of UNPROCESSED, or float /
-- 24-bit capture).
--
-- Takes effect on next app launch (plugin default is UNPROCESSED; the flag
-- only ever overrode it after config fetch).

update public.dsp_version_config
  set native_mic_src = null
  where app_version in ('1.4.4', '1.4.5');
