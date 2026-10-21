# Issue 41: Host Grid Silence Freezing and Stride 1 Cadence Support

## Problem
In field testing (Session 2026-10-21 16:19 to 18:25), two major defects were discovered:
1. **Continuous swapping during silence:** After the speaker was powered off at minute 52, the screen continued to swap colors every second for 73 minutes of total silence.
2. **Locked on 2-beat cadence during music:** During active music (~120 BPM), the lightshow always swapped on every 2 beats instead of swapping on every beat (stride 1).

## Root Cause Analysis
1. **Host Grid Takeover and Gauntlet Bypass:**
   - VisualizerScreen launches with `role: VisualizerRole.host` when started from SetupScreen.
   - Once audio is analyzed and locked to a tempo, `_hostGridSteer.update()` and `_hostSwapScheduler.updateGrid()` establish an anchor and tempo.
   - `_hostGridReady` and `_gridActiveHost` become `true`.
   - On every frame, `_onRenderTick` sets `eff.followerMode = _gridActiveHost (true)`.
   - In `SwapEffect.onAnalyzedAudio`:
     ```dart
     if (followerMode) return;
     ```
     This bypasses the entire reactive gauntlet, including `BarCadence`, `_commitUnifiedSwap`, and the silence guards introduced in Issue 39.
2. **Infinite Wheel in Silence:**
   - Render tick calls `_handleHostGridTick(eff)` on every vsync frame.
   - `_handleHostGridTick` computes `_hostSwapScheduler.currentSwapIndex(nowMs)` using wall-clock time:
     `idx = (nowMs - _anchorHostMs) / _swapMs`.
   - It lacked any check for `_isSilent`, `silentFrame`, or clock searching state.
   - In `_steerHostGrid`, when music stopped, `if (!(bpm > 0) || !bpm.isFinite) return;` returned early without resetting `_hostSwapScheduler` or `_hostGridSteer`.
   - As a result, `_hostGridReady` remained `true` forever, and `_handleHostGridTick` blindly called `eff.applyHostSwap()` on every swap interval for 73 minutes of silence.
3. **Stride 2 in `strideForBpm`:**
   - In `_steerHostGrid`, `stride` is determined by `eff.strideForBpm(bpm, current)`.
   - `strideForBpm` used `_strideBandMinMs = 560.0 ms`. At 120 BPM, `beat = 500 ms < 560 ms`, which forced `n = 2` without checking `strideCap`.
   - `_barCadence.strideCap` was ignored in `strideForBpm`, trapping host grid mode in stride 2.

## Solution
1. **Reset Host Grid on Silence / Lock Loss:**
   - In `VisualizerScreen._steerHostGrid`:
     When `analyzed.beatClockState == BeatConfidence.searching || _isSilent || analyzed.raw.rms < 0.005 || !(bpm > 0)`:
     If `_hostGridReady`, reset both `_hostSwapScheduler.reset()` and `_hostGridSteer.reset()`.
     This clears `_hostGridReady`, resets `_gridActiveHost` to `false`, and clears `followerMode` so that reactive gauntlet and silence gates properly control `SwapEffect`.
2. **Guard `_handleHostGridTick` Against Silence:**
   - In `_handleHostGridTick(SwapEffect eff)`:
     Return immediately if `_isSilent || eff.isSilent || !_hostGridReady || !_gridActiveHost`.
3. **Guard `SwapEffect.applyHostSwap` Against Silence:**
   - Expose `bool get isSilent => _evidence.isSilent || _silentFrame;` in `SwapEffect`.
   - In `applyHostSwap`: abort immediately if `_evidence.isSilent || _silentFrame`.
4. **Respect `strideCap` in `SwapEffect.gridStride`:**
   - In `SwapEffect.gridStride(double bpm, int current)`:
     If `_barCadence.strideCap && bpm > 0 && bpm <= _barCadence.capBpm`:
     Return 2 if `_calmNow`, otherwise return 1.
     Preserves untouched 560ms band logic in `strideForBpm` for test suites and baseline comparisons.
