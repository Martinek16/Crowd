# Issue 28: Never-Freeze In Calm Mode & Micro-Gap Double-Beat Debounce

## Problem
1. **Calm Mode Deadlock (40s Freeze)**:
   When acoustic clarity dropped (`PulseState` in `calm`), `BeatClock` lost lock and entered `searching`. While `barCadenceLeads(nowMs)` expired, `_calmBlocks(nowMs, 'wd')` blocked the global watchdog (`wd`) and textural novelty (`txm`), creating a complete freeze with zero swaps for up to 40 seconds.
2. **Double-Beat Refractory Clamping**:
   `se_beat_refractory` used a beat-fraction window without an absolute upper bound, suppressing legitimate musical beats at slower tempos (e.g. 80 BPM). The user requirement is: normal beats swap on every beat ("menjamo na vsakega"), and only micro-gap double beats / flams ($\le 140\text{ ms}$) merge.
3. **Calm Exit & Transition Churn**:
   Guitar strums in `PulseState` repeatedly triggered `_fastReturn`, resetting `_stride = 0` in `BarCadence` which bounced between calm stride 4 and stride 1 every few seconds.

## Changes
1. **`lib/features/visualizer/visualizer_effects.dart`**:
   - In `_calmBlocks(nowMs, path)`: allow `wd` and `txm` rescue swaps when `!barCadenceLeads(nowMs)`.
   - In `beatRefractoryBlocks(...)`: added optional `maxMs` parameter.
   - In `SwapEffect`: added `se_beat_refractory_max_ms` remote config parsing and passed `_beatRefractoryMaxMs` to `beatRefractoryBlocks`.
2. **`lib/audio/pulse_state.dart`**:
   - Added dark-launched `calm_fast_bass` (`fastRequireBass`) so guitar strums without kicks do not trigger fast return from calm mode.
3. **`lib/audio/bar_cadence.dart`**:
   - Preserved `_tempoStride` on exit from calm mode instead of resetting to 0, preventing dead-band stride flapping.
4. **`test/features/visualizer/beat_refractory_test.dart`**:
   - Added unit test verifying `maxMs` micro-gap double-beat debounce behavior.

## Verification
- `flutter test test/audio`: 1212 tests PASS (green).
- `flutter test test/features/visualizer`: 309 tests PASS (green).
- `python .claude/hooks/verify.py`: PASS (clean).
- `flutter analyze --no-pub`: No issues found! (0 errors, 0 warnings, 0 infos).
