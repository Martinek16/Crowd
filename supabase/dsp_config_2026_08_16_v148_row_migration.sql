-- 1.4.8 config row — 2026-08-16
--
-- Why the bump: app_sessions records only app_version, never the build number.
-- The 1.4.7 label already covers several materially different code states
-- (NativeOctaveGuard, the onset-refresh widening, the forced-grace change) and
-- would otherwise also absorb ColorMetronome, which changes the colour rate
-- authority outright. Session c3de9c15 is the pre-metronome baseline and must
-- stay separable from every session that runs the module.
--
-- What is in 1.4.8 that is not in a 1.4.7 build:
--   * ColorMetronome (lib/audio/color_metronome.dart) — while active it is the
--     sole colour-rate authority on the chain path: one swap every N grid beats,
--     N committed from a smoothed anchor tempo (1 at beat >= cm_slow_ms, 2 above,
--     cm_break_stride in a breakdown), with a 5 s commitment timer, +/-8 %
--     boundary hysteresis, a sustained-acceleration override and a clamp that
--     keeps stride*beat under 80 % of the 7 s colour watchdog. The stride /
--     min-gap / ucm-demotion / phase-guard gauntlet is bypassed wholesale while
--     it is active. New swap path tag: 'cm'.
--   * BeatChainResult.due — the lead-shifted grid tick, thinned to one frame per
--     beat and emitted on COAST as well as FIRE. This is the metronome's clock,
--     so an onset drought can no longer withhold the colour. Inert for every
--     other consumer.
--
-- The row is a full %ROWTYPE copy of 1.4.7 at bump time, so every validated
-- value carries over unchanged — including cm_enabled = 1, which was set on
-- 1.4.7 by dsp_config_2026_08_16_color_metronome_migration.sql. The bump itself
-- changes no behaviour.
--
-- What to watch in the first 1.4.8 sessions, against c3de9c15 as baseline:
--   * swap_burst count 62 -> ~0 over a comparable 30 min. This is the primary
--     metric; if it does not collapse, the metronome is not the rate authority
--     and something else is swapping.
--   * swaps per beat should sit on 1/stride exactly (0.50 or 1.00), not 0.576.
--   * blocks.up -> 0 while cm_enabled (the demotion is bypassed).
--   * NEVER-FREEZE check: wd swaps and freeze % must not rise. A rise in wd
--     means the stride watchdog clamp is too loose — lower cm_break_stride.
--
-- Requires the APK to actually be built at 1.4.8+37 — until then no session
-- carries this app_version and the row is inert.
--
-- REVERT: delete from public.dsp_version_config where app_version = '1.4.8';

DO $$
DECLARE r public.dsp_version_config%ROWTYPE;
BEGIN
  SELECT * INTO r FROM public.dsp_version_config WHERE app_version = '1.4.7';
  IF NOT FOUND THEN RAISE EXCEPTION 'source row 1.4.7 missing'; END IF;
  r.app_version := '1.4.8';
  r.first_seen_at := now();
  r.notes := 'copy of 1.4.7 @ 2026-08-16: first build carrying ColorMetronome '
             '(cm_enabled 1) + BeatChainResult.due (clean telemetry line)';
  INSERT INTO public.dsp_version_config VALUES (r.*);
END $$;
