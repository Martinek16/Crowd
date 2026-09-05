-- Native tempo at the 3:2 level, not only the octave — 2026-08-15
--
-- NativeOctaveGuard (noct_enabled, live since 1.4.7) blocks the BPM-source
-- arbiter when the native PLL runs an octave below the music. Session 1f70aeed
-- shows the same failure one subdivision over, which the 2.0 test cannot see:
--
--   t=2172-2222 s   src_nat = 1.0 the whole minute
--   grid  92.6  90.9  92.6  92.5   BPM
--   dart 145.7 147.6 134.1 128.3   BPM
--   ratio 1.573 1.624 1.448 1.387  — a dotted/triplet reading, not an octave
--
-- The arbiter stayed on native for the full minute and the grid landed between
-- the beats. Owner-visible symptom: "the lights keep moving and nothing looks
-- broken — they simply stop matching the track".
--
-- noct_ratio_15 widens the guard's suspect test to dartBpm/nativeBpm ~ 1.5 with
-- the same tolerance, frame count and Dart-credibility conditions as the 2.0
-- test. The band between 1.65 and 1.85 stays unclaimed, native running HIGH is
-- still left to HalfTempoGuard, and the latch clears on the same amount of
-- evidence in the other direction.
--
-- Measured in test/audio/native_octave_guard_test.dart: 92.6 vs 145.7 latches
-- after 30 frames with the flag, never without it; agreement, native-high and a
-- 1.75 ratio all stay clear.
--
-- A/B expectation: windows with src_nat > 0.8 AND dbpm/avg_bpm in [1.35, 1.65]
-- drop toward zero; grid BPM follows the Dart estimate through those passages;
-- swaps/beat and watchdog rescues in them return to the session norm.
-- Kill switch: noct_ratio_15 = 0.

alter table public.dsp_version_config
  add column if not exists noct_ratio_15 double precision;

comment on column public.dsp_version_config.noct_ratio_15 is
  'Also treat a native tempo at 2/3 of the Dart estimate (ratio ~1.5) as suspect, not only the octave. Dart default 0 = legacy.';

-- Dart default is 0 (legacy); 1.4.7 runs the B arm from the next build.
update public.dsp_version_config set
    noct_ratio_15 = 1
  where app_version = '1.4.7';
