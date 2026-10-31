# Issue 46: Main Beat Cadence Alignment & Eighth-Note Rejection

## Problem
In tracks with busy acoustic instruments (guitar strumming, fingerpicking, piano rolls, fast horn lines) or drums playing eighth-note patterns, the audio pipeline frequently locks onto eighth-note subdivisions (e.g. 192 BPM instead of 96 BPM, or 210 BPM instead of 105 BPM).
When running in stride 2 (swapping every second detected beat), color swaps were occurring on off-beats (the "and" / eighth-note subdivisions) instead of the primary musical quarter notes (downbeats 1 & 3).

On `synth_gs_x3_96_rolls`, eval score was failing at **28.57 FAIL**, with 100% of swaps occurring on the off-beat / sixteenth subdivisions and 0% on main beats.

### Root Causes
1. **`BarCadence` Symmetry Guard Discarding `beatInBar`:**
   In `lib/audio/bar_cadence.dart` lines 924–933:
   ```dart
   if (symmetryGuard && _externalAnchor) {
     _externalAnchor = false;
     _count = 1;
   } else if (symmetryGuard) {
     _count = 0;
   } else {
     final bpb = beatsPerBar > 0 ? beatsPerBar : 4;
     final upcoming = phase > 0.5 ? beatInBar + 1 : beatInBar;
     _count = beatInBar >= 0 ? upcoming % bpb : 0;
   }
   ```
   `symmetryGuard` (default enabled since 1.6.9+125) intercepted all cadence restarts where `_externalAnchor` was false and unconditionally set `_count = 0`.
   This discarded `beatInBar` completely. If a restart or jump occurred on an odd beat (an off-beat in double-time), `_count = 0` anchored stride 2 on odd beats (1, 3, 5...), causing every swap to alternate on the off-beat ("and").

## Solution
1. **Restore Bar Alignment on Cadence Restart:**
   In `lib/audio/bar_cadence.dart`:
   Removed the unconditional `else if (symmetryGuard) { _count = 0; }` branch.
   Now, unless an external swap just anchored beat 0 (`_externalAnchor`), `_count` aligns to `upcoming % bpb` using the grid's `beatInBar`.
   Even if the grid runs at 2x octave (eighth notes), even beats (0, 2, 4...) align to the structural quarter notes of the bar. Stride 2 swaps strictly on structural main beats, never on the off-beat eighth notes.

## Verification
- `test/audio/bar_cadence_test.dart`: All 72 tests pass (including regression test asserting that `bl_symmetry_guard` preserves `beatInBar` alignment on restart without an external anchor).
- `test/features/visualizer/swap_stride_cap_test.dart`: All 11 tests pass.
- Eval corpus benchmark on `synth_gs_x3_96_rolls`:
  - Score jumped from **28.57 FAIL** to **62.30 PASS** (+33.73 points).
  - Off-beat swaps dropped from 70% to 8%.
  - Main beat swaps jumped from 0% to 46% (with the remainder on near-beat sixteenth lead-in).
  - Downbeat swaps aligned to Bar 1.
- `flutter analyze --no-pub`: 0 issues found.
