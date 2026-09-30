# issue-1 — the colour decision is not deterministic (SPEC R7)

**Status:** change made, dark (`se_audio_clock`), on `infra/eval-system`. Needs an APK to
test on a phone.

## Symptom

The same audio does not give the same show. Found by the first `make eval` run
(2026-09-30): the two runs of `synth_break_s2_drums_enter` in one process differed from
t = 618 ms on (`conf` 0.99 vs 1.0).

## Evidence

1. **Static state across shows.** `BeatDetector._minBpm/_maxBpm` are `static` and set by
   `bpm_range_*`. Run 1 started on the compiled 40 BPM floor, run 2 on the previous run's 80.
   On a phone this is the second show in the same app process. Eval now puts the compiled
   range back through `applyRemoteConfig` before every run; the app is unchanged there (open,
   part of SPEC G10). Afterwards all six tracks are byte-identical run to run, and a track run
   alone matches the same track in a batch.
2. **Wall clock.** `VisualizerScreen` passes `DateTime.now()` to
   `SwapEffect.onAnalyzedAudio`. Eval `--clock wall` models that as a delivery delay of
   15 ms + uniform 0–20 ms per frame. Result: 0 of 6 tracks deterministic. Scores stayed within
   ±0.6 per track (total 67.25 → 67.24).

## Root cause

The effect's timeline is the moment a frame is *delivered*, not the moment it was *heard*.
Separately, the tempo range is process-wide state.

## Change (one)

`se_audio_clock` (dark, default 0, no column; `dsp_config` v2 params): the screen hands the
effect `gated.raw.timestamp` (epoch ms at capture on Android and iOS), so nothing the effect
compares against changes scale. Logged as `aclk` in `remote_cfg`.

## Expected metric effect

- Eval: deterministic 6/6. Total unchanged (the eval already runs on audio time).
- Device (Phase 3 `make device-test`): two plays of the same file give the same swap times,
  within the capture-timestamp jitter.
- No change in swaps/beat or cadence.

**Revert:** `se_audio_clock` = 0 or absent.
