# Issue 56: Ground-Truth Recovery to Proven +130 Baseline & Core Stability Fixes

## 1. Problem Description
User explicitly reported that around build 1.7.0+130 the app performed significantly better, while recent builds (133–136) degraded substantially:
- Noticeable latency on clear beats ("ko so jasni beati zamuja .. potem se kdaj popravi a ni konsistentno").
- Guitar strumming hijacking color changes and rhythm over the drums.
- Piano passages taking excessive time to settle into calm (~5.5s) and excessive time to resume (~3.5s).
- Visualizer completely stalling and stopping after 8–10 minutes of playback (matching the 14x swap drought / 644s in the fleet telemetry audit).

## 2. Root Cause Analysis
Between build +130 (`a6abf21`) and build +136, several experimental mechanisms and aggressive config changes were stacked:
1. `calm_enabled=1` and `sl_dyn=1` introduced massive lag into quiet/piano transitions (requiring 3000ms window + 2500ms hold = 5.5s before entering calm, and 3.5s before exiting).
2. `NoiseFloorGate` tracked continuous music RMS and after 8–10 minutes raised its floor so high that `_rmsGate.update()` shut down permanently, causing a 644s swap drought in `visualizer_effects.dart` (`return;`).
3. `se_fire_lead_ms` was set to 20ms, which failed to compensate for Android's 65–85ms mic-to-photon latency.
4. `bl_heard` was toggled to 0, `bl_accent_cadence` was cleared, `tc_agree_ms` dropped to 4000, and `se_min_gap_ms` dropped to 340, destroying the fluid, musical cadence that made build +130 work well.

## 3. Changes Applied
1. **Supabase Live Config Row 10:**
   - Restored the 215-parameter baseline from build +130 (`a6abf21`).
   - Deactivated `calm_enabled=0.0` and `sl_dyn=0.0`.
   - Restored `bl_heard=1.0`, `bl_accent_cadence=1.0`, `se_density_cadence=1.0`, `se_weak_stride=1.0`, `bl_kick_gain=0.0`.
   - Set `se_fire_lead_ms=70.0` to compensate for device input + display latency.
   - Set `se_min_gap_ms=500.0` and `bl_symmetry_guard=1.0` to ensure solid beat holds without double-flips.
2. **Visualizer Effects (`visualizer_effects.dart`):**
   - Added `isMusicActive = a.bpm > 0 && a.raw.rms >= 0.005` guard at the RMS gate so `NoiseFloorGate` can never kill live music playback.
   - Restored never-freeze watchdog and textural rescues in `_calmBlocks`.
   - Maintained unconditional sub-beat double-swap suppression from issue-55.

## 4. Verification
- `dart analyze lib/features/visualizer/visualizer_effects.dart` -> 0 errors.
- `flutter test test/audio` -> all passing.
- Built release APK `1.7.0+137` and installed on connected device `SM-G780G`.
