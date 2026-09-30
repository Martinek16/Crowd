# issue-3 — `bpm_range_*` leaks from one show into the next (SPEC R7)

**Status:** open. Owner (2026-09-30): real app bug. Fix via the Phase 4 workflow, not before.

## Symptom

Starting a second show in the same app process can give a different show than the first
one, even on the same audio. For the first ~0.7 s (until its own config row arrives) the
second show runs on the previous show's tempo range.

## Evidence

- `BeatDetector._minBpm` and `_maxBpm` (`lib/audio/beat_detector.dart`) are `static`. They
  are set by `bpm_range_min` / `bpm_range_max` in `BeatDetector.applyRemoteConfig`. A new
  `AudioAnalyzer` does not reset them.
- The first `make eval` (2026-09-30): two runs of `synth_break_s2_drums_enter` in one
  process differed from t = 618 ms (`conf` 0.99 vs 1.0). Run 1 started on the compiled
  40 BPM floor, run 2 on the previous row's 80. The eval now puts the compiled range back
  through `applyRemoteConfig` before each run (`tools/eval/run_eval.dart`). The app does not.

## Root cause

Fleet-wide state is kept in static fields that outlive the detector
(the comment at `beat_detector.dart:148`: "Static because a raised ceiling is a fleet-wide
decision").

## Proposed change (one)

Reset the range to the compiled values when a show starts, i.e. in `BeatDetector`'s
constructor or in `AudioAnalyzer.reset()`. The row applied ~0.7 s later then sets it the same
way as on a cold start.

## Expected metric effect

Eval: nothing changes, because it already resets. Device (`make device-test`): the second
and first play of the same file in one process give the same event log within the
capture-timestamp jitter.
