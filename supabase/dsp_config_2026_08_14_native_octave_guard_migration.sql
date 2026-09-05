-- NativeOctaveGuard columns — 2026-08-14. Dark launch: columns only, no arm.
--
-- Why. Session d3c08138 (1.4.6, exactly 4 h, 1439 beat_sample windows) split by
-- which tempo source the arbiter was on:
--
--   source              windows  dbpm   grid_bpm  grid<80  swaps/beat  wd/min
--   Dart  (src_nat<0.2)     349  122.9     122.8        6       0.612    0.67
--   native(src_nat>0.8)     949  121.1      84.6      458       0.419    1.90
--
-- The Dart IOI detector was right all night (121-123 BPM). The GRID ran at
-- half: avg_bpm < 80 in 500 of 1439 windows (35 %) against dbpm < 80 in only
-- 123 (8.5 %). 375 windows sit at dbpm/avg_bpm between 1.7 and 2.3 and their
-- mean src_nat is 0.992 — the halving is the native PLL, not the histogram.
-- Field symptom is the owner's usual one for a low lock: it does not move on
-- the bigger beats, it is too shy. The watchdog carried the show instead
-- (1.90 vs 0.67 rescues per minute on the Dart source).
--
-- Why the existing arbiter could not recover. Entry needs the smoothed native
-- confidence above 0.12, exit below 0.08, and the limbo escape additionally
-- needs the native estimate to be STALE. A halved native tempo is none of
-- those: nconf sat at 0.25-0.29 all session and the value kept moving. src_nat
-- climbed 0.021 -> 0.967 monotonically and never came back. Those thresholds
-- are hard-coded in audio_analyzer.dart, so there was NO config-only fix — this
-- needed the Dart module and a new build.
--
-- Ruled out first: the phase guard (pg = 0 for the whole session, only `up`
-- appears) and the Kotlin octave demotion (oct = 1 in four hours). Also not
-- fixable with bc_bpm_min: a floor the real material reaches produces a
-- wrong-but-railed grid instead of a correct one.
--
-- What the guard does. Every frame, when the Dart tempo is a credible
-- reference (not railed at its clamp, confidence >= noct_min_dart_conf), it
-- compares dartBpm/nativeBpm. Sustained ~2.0 for noct_min_frames consecutive
-- frames latches "octave-suspect"; while suspect the arbiter may not enter the
-- native source and must leave it. Clearing needs the same number of
-- non-halved frames, so a real double-time section releases the latch.
-- Deliberately one-sided: native an octave HIGH is HalfTempoGuard's job.
--
-- Requires the app build that contains lib/audio/native_octave_guard.dart.
-- Until then these columns are inert.
--
-- A/B expectation once noct_enabled = 1: src_nat falls in the windows where
-- dbpm/avg_bpm ~ 2; the share of windows with avg_bpm < 80 drops from 35 %
-- toward the 1.7 % the Dart source shows; wd per minute falls from 1.90 toward
-- 0.67; swaps per beat rises from 0.419 toward 0.612.
--
-- Kill signal: if src_nat collapses to ~0 for whole sessions and the grid gets
-- jittery (bpm_jump rate up), the guard is latching on a 3:2 alias — widen
-- nothing, just set noct_enabled = 0.
--
-- REVERT: update public.dsp_version_config set noct_enabled = 0
--         where app_version = '1.4.7';

alter table public.dsp_version_config
  add column if not exists noct_enabled       double precision,
  add column if not exists noct_ratio_tol     double precision,
  add column if not exists noct_min_frames    double precision,
  add column if not exists noct_min_dart_conf double precision;

comment on column public.dsp_version_config.noct_enabled is
  'NativeOctaveGuard master switch (Dart default 0 = off). Blocks the BPM-source arbiter from running on a native tempo an octave below the music.';
comment on column public.dsp_version_config.noct_ratio_tol is
  'NativeOctaveGuard: accepted band around dartBpm/nativeBpm = 2.0 (Dart default 0.15, clamp 0.05-0.35).';
comment on column public.dsp_version_config.noct_min_frames is
  'NativeOctaveGuard: consecutive frames of ~2x disagreement before latching, and of agreement before clearing (Dart default 30, clamp 5-300).';
comment on column public.dsp_version_config.noct_min_dart_conf is
  'NativeOctaveGuard: minimum Dart IOI confidence for the Dart tempo to count as a reference (Dart default 0.25, clamp 0.05-0.80).';
