# issue-126 — Bar-locked stride for Flash and Pulse (`fe_stride_bar_lock`, `pe_stride_bar_lock`, dark; `1.0.0+160`)

## Symptom (field, 1.0.0+159, iPhone 12)
In `1.0.0+159` (`cff819d7` Flash, `6c0a7602` Pulse), `shc_lead_auto=1` cut `off_beat` in half (`12.3% -> 6.9%` Flash, `26.1% -> 20.0%` Pulse), but `Flash` still logged `36` 3-beat gaps and `17` 5+-beat gaps (`Uneven rhythm`), while `Pulse` logged `10` 3-beat and `14` 5+-beat gaps.

## Root cause
1. `FlashStride.onBeat` (`lib/features/visualizer/flash_stride.dart`) recomputes `strideFor(bpm, _minHoldMs)` on every beat with no hysteresis and no bar lock. A brief tempo jump (`130 <-> 168`) or wobble across `150 BPM` flips the stride (`2 <-> 4`) mid-bar, producing 3-beat and 5+-beat gaps.
2. `PulseEffectV2._sharpBeat` (`lib/features/visualizer/visualizer_effects.dart`) checks `bpm > 140 ? 2 : 1` on every beat without hysteresis or bar lock.
3. `VisualizerScreen._setupBrightness` / `_startBrightnessRecheck` had an async race after `await _recomputeBrightnessCap()` that could write 60 % OS panel brightness in Flash mode.

## Change (all new behavior dark, default OFF)
- `fe_stride_bar_lock` (default 0) + `fe_stride_hold_ms` (default 4000, clamp 0–20000): `FlashStride` keeps ±4 % hysteresis around the `1↔2` and `2↔4` BPM thresholds, holds a candidate stride for `fe_stride_hold_ms`, and switches only on a `downbeat` (or `drop` on downbeat), counting hold beats cleanly so mid-bar tempo jumps never create 3- or 5-beat gaps.
- `pe_stride_bar_lock` (default 0) + `pe_stride_hold_ms` (default 4000, clamp 0–20000): same ±4 % hysteresis (`134.4..145.6 BPM`) + hold + downbeat-only switch for sharp `PulseEffectV2` (drops still use 1-beat burst).
- `VisualizerScreen`: post-`await` `EffectStyle.flash` guard in `_setupBrightness` / `_startBrightnessRecheck`; `remote_cfg` logs `fesl` and `pesl`.
- `pubspec.yaml`: `1.0.0+160`.

## Live config change
`dsp_config` row 30 (2026-12-13): promoted `shc_lead_auto=1` and ended A/B (`alt_period_min=0`, `alt_b={}`).

## A/B expectation
With `fe_stride_bar_lock=1` and `pe_stride_bar_lock=1`: 3-beat (`s3`) and 5+-beat (`s5plus`) gaps drop toward 0 in Flash and Pulse; `Uneven rhythm` drops without affecting `Basic` (`SwapEffect`).

## Revert
Set `fe_stride_bar_lock=0` and `pe_stride_bar_lock=0` (or revert commit).
