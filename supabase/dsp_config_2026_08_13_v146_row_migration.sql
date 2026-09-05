-- 1.4.6 config row — 2026-08-13
--
-- Why the bump: app_sessions records only app_version, never the build number.
-- The 11 sessions logged as "1.4.5" span 2026-08-05 to 2026-08-13 and cover
-- materially different code AND config states — the out-of-band histogram fix,
-- the hb_fold_min_frac change, the afl_lag enable, the rejected afl_lag_max
-- experiment, and today's two cadence levers all landed inside that one label.
-- Cross-version aggregates over "1.4.5" are therefore contaminated: sessions
-- 17 minutes apart show 0.62 s and 7.80 s time-to-tempo purely because they ran
-- different code. 1.4.6 draws a clean line under all of it.
--
-- What is in 1.4.6 that is not in a pre-2026-08-13 1.4.5 build:
--   * BeatDetector zeroes out-of-band histogram bins before the peak search, so
--     the grid can no longer rail at the 192 BPM clamp (measured: 0 of 407
--     windows on the rail in dbe92709 vs 84 of 84 in 8f6edc9b).
--   * se_grid_quant_min_ms 380 -> 600: n = 2 across 101-200 BPM, restoring the
--     even every-other-beat swap cadence the octave fix removed. Measured
--     dbe92709 -> ff552ea6: swap-rate CV 0.555 -> 0.347, dominant spacing
--     1 beat -> 2 beats.
--   * se_min_gap_ms 330 -> 550: the same fix for the pre-lock branch, where the
--     grid quantiser does not run (guarded on beatClockState != searching).
--     Not yet field-measured — this build is its first test.
--
-- The row is a full %ROWTYPE copy of 1.4.5 at bump time, so every validated
-- value carries over unchanged (se_grid_quant_min_ms 600, se_min_gap_ms 550,
-- afl_lag_enabled 1, afl_lag_max_ms 60, hb_fold_min_frac 0.2, htg_onset_min
-- 0.45, toa_enabled 1). No behaviour changes with the bump itself.
--
-- What to watch in the first 1.4.6 sessions:
--   * FIRST beat_sample window (t ~ 10 s, clock usually still searching): swaps
--     should fall from ~9 per 11 beats toward ~5, and the first-minute swap-rate
--     CV should drop. This is se_min_gap_ms = 550 being tested for the first
--     time in the field.
--   * NEVER-FREEZE check: any wd or swap_drought in the opening 20 s means 550
--     is too high — revert se_min_gap_ms to 330 on 1.4.6.
--   * dbpm must not sit at 192.0; sphase should stay single-lobed (bins 6+7
--     dominant, ~58 % in ff552ea6).
--
-- Requires the APK to actually be built at 1.4.6+35 — until then no session
-- carries this app_version and the row is inert.
--
-- REVERT: delete from public.dsp_version_config where app_version = '1.4.6';

DO $$
DECLARE r public.dsp_version_config%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.dsp_version_config WHERE app_version = '1.4.5';
  IF NOT FOUND THEN RAISE EXCEPTION 'source row 1.4.5 missing'; END IF;
  r.app_version := '1.4.6';
  r.first_seen_at := now();
  r.notes := 'copy of 1.4.5 @ 2026-08-13 post-fix: out-of-band histogram fix + '
             'se_grid_quant_min_ms 600 + se_min_gap_ms 550 (clean telemetry line)';
  INSERT INTO public.dsp_version_config VALUES (r.*);
END $$;
