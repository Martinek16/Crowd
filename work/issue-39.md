# Issue 39: Silence / No-Music Runaway Phantom Swapping Bug

## Context & Problem
During testing on physical device (Samsung Galaxy S20 FE), after music was stopped, the user reported that the visualizer kept continuously swapping colors in complete silence ("dela bolje ampak sedaj sem ugasnil glasbo in potem on kar naprej menja in je bolj kot ne tisina ...???!?!").

## Root Cause Analysis
1. **Unconditional `_calmNow ||` bypass around `HeardGate`:**
   In `lib/features/visualizer/visualizer_effects.dart` (lines 3345 and 3390):
   ```dart
   final heard = _calmNow || _dhSlow || _heard.allowEdge(nowMs: nowMs.toDouble(), bpm: a.bpm);
   ```
   `_calmNow` is computed as:
   ```dart
   bool get _calmNow => (_pulseState.calm && !_density.rateEnabled) || _dynQuiet;
   ```
   When music stops, `_pulseState` detects no broadband percussive attacks and transitions to `PulseState.calm` (NO PULSE per SPEC R1).
   Because `_pulseState.calm` is true, `_calmNow` evaluates to `true`.
   Consequently, `heard` evaluated to `true || ...` = `true`, completely short-circuiting `HeardGate` (`_heard.allowEdge`).
   `HeardGate` was originally created specifically to prevent the Highway to Hell phantom swap bug ("no heard onset, no colour swap"), but `_calmNow ||` completely disabled it whenever music paused or stopped.

2. **Flywheel `BarCadence` coasting in silence:**
   While the clock was in scope or coasting (`bl_coast_ms = 8000`), `_barCadence` continued advancing its flywheel period. Because `heard` was unconditionally true, `_commitUnifiedSwap(nowMs, a, forced: true, path: 'bl')` fired repeatedly.

3. **Absence of silence gating in `_commitUnifiedSwap` and `_calmBlocks`:**
   Neither `_commitUnifiedSwap` nor `_calmBlocks` checked `_evidence.isSilent` or `silentFrame` for `'bl'` swaps. In `_calmBlocks`, after `(st - 0.25) * beatMs` had elapsed, swaps were allowed through.

## Solution
1. **`SwapEffect._silentFrame`:**
   Track `_silentFrame` per audio analysis frame.
2. **`SwapEffect.update()` Gating:**
   Replaced unconditional `_calmNow ||` with:
   ```dart
   final beatMs = a.bpm > 0 && a.bpm.isFinite ? 60000.0 / a.bpm : 500.0;
   final calmWindowMs = (_barCadence.stride > 0 ? _barCadence.stride : 4) * beatMs;
   final calmHeard = _calmNow &&
       !_evidence.isSilent &&
       !silentFrame &&
       (!_heard.enabled || _heard.quietMs(nowMs.toDouble()) <= calmWindowMs);
   final heard = calmHeard || _dhSlow || _heard.allowEdge(nowMs: nowMs.toDouble(), bpm: a.bpm);
   ```
   Now, in silence or when music stops, `calmHeard` is strictly `false`, `_heard.allowEdge` returns `false`, and `heard` evaluates to `false`.
3. **`_calmBlocks` Silence & Onset Drought Guard:**
   In `_calmBlocks`, `'bl'` is blocked if `_evidence.isSilent || _silentFrame`, or if `_heard.enabled && _heard.quietMs(nowMs) > calmWindowMs`.
4. **`_commitUnifiedSwap` Protection:**
   In `_commitUnifiedSwap`, any swap where `(_evidence.isSilent || _silentFrame)` is blocked with `_logBlock('sil')`, except for deliberate recovery (`path == 'wd'`, `path == 'blh'`, `path == 'wk'`).
5. **State Reset:**
   Reset `_silentFrame = false` in `SwapEffect.reset()`.

## Verification & Tests
- `test/features/visualizer/swap_silence_freeze_test.dart`:
  - 10 seconds of silence fed to `SwapEffect`: 0 color swaps fired.
  - Music resumes: immediate resumption of swaps on the beat.
  - 8 seconds of coasting in silence: 0 color swaps fired.
- Full visualizer suite (323 tests): PASS.
- Full audio suite (1272 tests): PASS.
- `flutter analyze --no-pub`: 0 issues found.
- Verification hook (`python .claude/hooks/verify.py`): PASS.
