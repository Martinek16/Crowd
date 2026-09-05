-- 2026-08-13 — loosen the high-band octave fold's support requirement.
--
-- Why now: until today _applyHighBandFold derived its candidate period from the
-- ALREADY CLAMPED detector BPM, so on railed material it searched for
-- inter-onset support at a period the music never had and could never fire.
-- Session 8f6edc9b (1.4.5, 13.9 min) reported dbpm exactly 192.0 — the
-- bpm_range_max rail — in 84 of 84 windows, and 2e67bcdc sat at 184.5 the same
-- way. With the histogram's out-of-band bins now excluded from the peak search,
-- the fold finally sees the true period, and hb_fold_min_frac becomes a real
-- lever instead of a dead one.
--
-- Why 0.20: measured in test/audio/beat_detector_test.dart on synthetic
-- 84 BPM + 8th-note-hat material with a fraction of the hats missing. At 0.35
-- only the every-other-hat-missing case folds; 0.25 also catches every-third;
-- 0.15 catches every-fourth. Clean 174 and 180 BPM click tracks are unaffected
-- at every value tested, so the EVERY-BEAT guarantee for genuinely fast music
-- is preserved. 0.20 takes the middle and leaves headroom above the 0.15 clamp.
--
-- Expected in telemetry: dbpm should stop sitting on 192.0/184.5 for whole
-- sessions; avg_bpm should land near half of those values on the same material.
-- Watch that goff_sd does not rise and that swaps/beats does not collapse.
--
-- REVERT: update public.dsp_version_config set hb_fold_min_frac = 0.35
--         where app_version = '1.4.5';

update public.dsp_version_config
set hb_fold_min_frac = 0.20
where app_version = '1.4.5';
