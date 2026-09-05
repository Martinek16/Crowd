-- 1.4.7 config row — 2026-08-14
--
-- Why the bump: 1.4.7 is the first build containing NativeOctaveGuard
-- (lib/audio/native_octave_guard.dart), which changes the BPM-source arbiter.
-- app_sessions records only app_version, so shipping this code under the 1.4.6
-- label would mix pre- and post-guard sessions in every aggregate — the exact
-- contamination the 1.4.6 bump was cut to end.
--
-- The row is a full %ROWTYPE copy of 1.4.6 at bump time, so every validated
-- value carries over unchanged (bpm_range_min 80, se_grid_quant_min_ms 600,
-- se_min_gap_ms 550, afl_lag_enabled 1, afl_lag_max_ms 60, hb_fold_min_frac
-- 0.2, htg_onset_min 0.45, toa_enabled 1, se_color_anchor_downbeat 1).
--
-- One lever on top: noct_enabled = 1. 1.4.6 stays the A arm with the guard off
-- (its noct_enabled is NULL, which leaves the Dart default of OFF).
--
-- Watch in the first 1.4.7 session, versus d3c08138:
--   * windows with dbpm/avg_bpm ~ 2 should lose their src_nat ~ 0.99
--   * avg_bpm < 80 share should fall from 35 % toward the 1.7 % the Dart
--     source showed
--   * wd per minute 1.90 -> toward 0.67; swaps per beat 0.419 -> toward 0.612
--   * NEVER-FREEZE check: no swap_drought in the opening 20 s
--
-- Kill signal: src_nat pinned near 0 for whole sessions AND a rising bpm_jump
-- rate means the guard is latching on a 3:2 alias rather than an octave.
--
-- Requires the APK to be built at 1.4.7+36 — until then no session carries this
-- app_version and the row is inert.
--
-- REVERT (guard only): update public.dsp_version_config set noct_enabled = 0
--                      where app_version = '1.4.7';
-- REVERT (whole row):  delete from public.dsp_version_config
--                      where app_version = '1.4.7';

DO $$
DECLARE r public.dsp_version_config%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.dsp_version_config WHERE app_version = '1.4.6';
  IF NOT FOUND THEN RAISE EXCEPTION 'source row 1.4.6 missing'; END IF;
  r.app_version := '1.4.7';
  r.first_seen_at := now();
  r.noct_enabled := 1;
  r.notes := 'copy of 1.4.6 @ 2026-08-14 + noct_enabled=1 '
             '(NativeOctaveGuard: native PLL may not drive a halved grid)';
  INSERT INTO public.dsp_version_config VALUES (r.*);
END $$;
