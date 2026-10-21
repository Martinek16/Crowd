# Issue 40: Never-Freeze Mandate Enforcement and Musical Stride Cadence Fix

## Context & Problem
During extensive field testing on the Samsung Galaxy S20 FE (`SM-G780G`), two related visualizer issues were identified:
1. **Occasional complete freezes ("kdaj se kar ustavi zamrzne"):**
   During music playback, if percussive kick onsets dropped out or paused for a few beats (e.g. breakdown, vocal passage, or sparse rhythm), the color completely stopped changing and froze indefinitely for up to 25 seconds.
2. **Persistent 2-beat cadence ("sevedno mislim da je menjal na 2 beata vedno"):**
   Even with `bl_stride_cap = 1` active, ordinary pop/electronic music with low-end kicks was swapping on every second beat instead of every beat.

## Root Cause Analysis
1. **Never-Freeze Watchdog Blockade during Music:**
   In `lib/features/visualizer/visualizer_effects.dart` (line 2837):
   ```dart
   !(_heard.enabled && !_heardOnset)
   ```
   When `bl_heard` was enabled (value 1 in remote config), the watchdog was blocked on every frame where `_heardOnset` was false. Even when active music was playing at full volume, if onset detection missed edges for more than `_watchdogMaxHoldMs` (4.5s), the watchdog was blocked from rescuing the visualizer.
2. **25-Second Watchdog Suppression via `_wdGapHold`:**
   In `visualizer_effects.dart` (line 2816):
   ```dart
   final gapOrSilenceHold = _wdGapHold &&
       _lastColorSwapMs > 0 &&
       (nowMs - _lastColorSwapMs < _wdGapMaxHoldMs) &&
       ((_heard.enabled && _heard.inGap) || silentFrame || ...);
   ```
   When `_wdGapHold = 1`, whenever `_heard.inGap` became true (which occurred after just 2 beats of no onset), `gapOrSilenceHold` suppressed the watchdog for up to 25,000 ms (`_wdGapMaxHoldMs = 25000.0`). Combined with `_heard.allowEdge` blocking grid edges (`'hd'`), the visualizer was completely locked and frozen for up to 25 seconds during active music.
3. **Over-Strict `PulseState.broadBands`:**
   In `lib/audio/pulse_state.dart`, `broadBands` defaulted to `3`. The module requires at least `broadBands` of the 6 frequency bands to rise by `> 0.15` in the same frame to recognize a beat attack. Real electronic kicks and punchy basslines primarily occupy bands 0 and 1 (sub-bass and bass: 30–150 Hz), so `n` was only 2. As a result, `PulseState` perpetually classified normal active tracks as `NO PULSE` (`_pulseState.calm = true`).
4. **Calm Stride Override:**
   When `_pulseState.calm` was true, `_calmNow` was true, which forced `BarCadence._stride = calmStride (4 or 2)` and engaged `_calmBlocks`, preventing swaps on every beat.

## Solution
1. **Never-Freeze Watchdog Rescue (CLAUDE.md Hard Rule 7):**
   In `SwapEffect`, updated the watchdog guard to:
   ```dart
   !(_heard.enabled && !_heardOnset && (silentFrame || _evidence.isSilent))
   ```
   In a silent room, rescue swaps remain suppressed. During active music, if a drought exceeds `_watchdogMaxHoldMs` (4.5s), the watchdog fires a rescue swap, strictly guaranteeing that music never freezes.
2. **Scoped `_wdGapHold` Suppression:**
   In `visualizer_effects.dart`, removed `(_heard.enabled && _heard.inGap)` and `_pulseState.calm` from `gapOrSilenceHold`. Pre-drop silence and breakdowns (`breakSection`, `silentFrame`, `isSilent`) continue to hold color across pre-drop pauses, but ordinary music pauses never trigger a 25-second freeze.
3. **Broadband Attack Tuning in `PulseState`:**
   In `PulseState`, set `broadBands = 2`, matching the module's specification ("counted only from two up: a kick, a snare, a hat or a strum lifts several; a sung or played note lifts one, which counts as nothing"). Two-band kicks are now correctly recognized as rhythm attacks, keeping active music in `PULSE` (where `strideCap` gives stride 1).
4. **Configurable Device Overrides:**
   Updated `probe_on` on the test device with `calm_broad_bands=2` and `bl_heard_beats=3.5` to provide smooth musical headroom.

## Verification & Tests
- `test/features/visualizer/swap_stride_cap_test.dart`:
  - `SwapEffect with strideCap: true and calm_enabled: 1 maintains stride 1 during active beats`: PASS (swaps on every beat).
  - `never-freeze: watchdog rescues color during music drought when bl_heard is enabled`: PASS (watchdog rescues after 4.5s).
- `test/audio/pulse_state_test.dart`: All 9 tests PASS.
- `test/audio/heard_gate_test.dart`: All 10 tests PASS.
- `test/features/visualizer/wd_gap_hold_test.dart`: All 4 tests PASS.
- Full `test/features/visualizer` suite (325 tests): PASS.
- Full `test/audio` suite (1272 tests): PASS.
- `flutter analyze --no-pub`: 0 issues found.
- Verification hook (`python .claude/hooks/verify.py`): PASS (OK in 95s).
