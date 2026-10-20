# Issue 37: Stride 1 Cadence for Basic Effect (Every Beat up to 170 BPM)

## Problem
Field testing and 54-minute telemetry analysis of session `990db6bd-4bce-41ee-a0fe-9fa24b16835c` revealed that the Basic effect (`SwapEffect`) spent 68.0% of all 2-second windows swapping on every second beat (`stride 2`), with only 2.8% of windows swapping on every beat (`stride 1`). The median swap-per-beat ratio was 0.473.

### Root Causes
1. **`BarCadence` Legacy Dead-Band Trap:**
   Without `bl_stride_cap`, `BarCadence` used `slowBpm = 120` and `fastBpm = 140`. In the dead band [120, 140] (where typical dance/pop music sits at ~128 BPM), any tempo $\ge 130$ BPM selected stride 2 on initialization (`band0`). Once `cur == 2`, the hysteresis condition `(cur > 0 ? cur : ...)` held `stride = 2` indefinitely unless tempo dropped under 120 BPM for > 8 seconds.
2. **`bl_stride_cap` Inactive by Default:**
   Commit `41010e5` implemented `bl_stride_cap` with `capBpm = 170` (every beat up to 170 BPM, stride 2 above 170 BPM), but it was dark-launched with `strideCap = false` in Dart and omitted from remote config.

## Solution
1. **Default ON in `SwapEffect`:**
   In `lib/features/visualizer/visualizer_effects.dart`:
   - `_barCadence` in `SwapEffect` is initialized with `strideCap = true`.
   - `SwapEffect.applyRemoteConfig` preserves `strideCap = true` unless explicitly overridden by `cfg['bl_stride_cap']` (allowing `bl_stride_cap: 0` as a functional remote kill switch).
2. **Parameter Registration:**
   Registered `bl_stride_cap` (default 1.0) and `bl_stride_cap_bpm` (default 170.0) in `lib/core/dsp_params.dart`.
3. **Behavior:**
   - $\le 170$ BPM: Swaps on **every beat** (`stride = 1`).
   - $> 170$ BPM: Swaps on **every second beat** (`stride = 2`), respecting the 334 ms photosensitivity floor.
   - Hysteresis band [162, 170]: Avoids flapping near 170 BPM, cleanly recovering to stride 1 when tempo returns under 162 BPM.
   - Override (`sectionStrideOverride` / `EvidenceGate` in calm / breakdown) still wins.

## Verification
- Unit test: `test/features/visualizer/swap_stride_cap_test.dart` passes (verifies 128 BPM stride 1, 180 BPM stride 2, and `bl_stride_cap: 0` kill switch).
- Pure Dart suite: all 67 tests in `test/audio/bar_cadence_test.dart` pass.
- Full visualizer suite: all 318 tests in `test/features/visualizer/` pass.
- Flutter analyze: No issues found (0 warnings, 0 errors, 0 infos).
