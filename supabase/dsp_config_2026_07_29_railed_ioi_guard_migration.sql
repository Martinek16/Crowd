-- Railed IOI histogram is not evidence — 2026-07-29
--
-- The src_nat / dart_bpm telemetry added earlier today paid off on its first
-- two sessions:
--
--   07-29 09:51  src_nat 1.00   dart_bpm 192.0   grid 110.3   locked 0.82
--   07-29 10:06  src_nat 0.01   dart_bpm 153.7   grid 153.9   locked 0.93
--
-- In the first session the Dart IOI histogram sat at exactly 192.0 — which is
-- BeatDetector._maxBpm, a compile-time constant — for the whole 14 minutes,
-- while the native source correctly tracked 110. beat_detector.dart:43
-- independently records the same shape: "flat at 185/192 (= _maxBpm) for 7-22
-- min with p25=p50=p75 identical".
--
-- A histogram at its ceiling is not a tempo estimate. Every interval faster
-- than the clamp collapses onto one value, so the intervals "agree" with each
-- other and the confidence it reports is an artifact of the clamp.
--
-- Worse, that value was fed into BeatClock regardless of which source the
-- ARBITER had chosen for the output (audio_analyzer.dart, ioiBpm/ioisConf).
-- So the flywheel was in a tug-of-war: native steering toward 110 while the
-- railed IOI blend pulled toward 192. Session 09:51 shows the cost —
-- searching 12.4 %, locked 0.82 against 0.93 in the clean session. That
-- instability is what reads on screen as the visual changing mid-tempo.
--
-- The guard disqualifies a railed histogram in both places: zero confidence
-- into BeatClock (which disables the blend outright) and it can never win the
-- source arbiter while native is usable. Mirrors the existing `dartRailed`
-- bar already used by the limbo escape.
--
-- NOT UNIT-REPRODUCED: a synthetic 312 ms train does not rail this detector —
-- its own octave logic folds it to ~96. The tests pin the contract and the
-- no-op behaviour on normal music; src_nat / dart_bpm verify the fix in the
-- field. Watch: locked_pct up, searching down, bpm_jump down further.
--
-- Kill switch: aa_railed_ioi_guard = 0.

alter table public.dsp_version_config
  add column if not exists aa_railed_ioi_guard double precision;

comment on column public.dsp_version_config.aa_railed_ioi_guard is
  'Disqualify the Dart IOI histogram while it sits at its 192 BPM ceiling: no blend into BeatClock, never wins the source arbiter. Dart default 0.';

update public.dsp_version_config set aa_railed_ioi_guard = 1 where app_version = '1.4.1';
