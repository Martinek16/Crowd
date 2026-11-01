# Issue 47: Musical Bar Cadence (Stride 2) & Mid-Bar Forced Swap Lock (`blh`)

## Problem
In recent testing and field sessions (e.g. `b995e126`), the light show visual presentation frequently feels chaotic, jittery, and strobe-like rather than musically coherent:
1. **Stride 1 Default (Excessive Swap Frequency):**
   `BarCadence` has defaulted to Stride 1 (swapping on every single detected beat) for all standard tempos between 80 and 170 BPM.
   At 120 BPM, this triggers 120 color swaps per minute (every 500 ms). At 140 BPM, this triggers 140 swaps per minute (every 428 ms). To the human eye, this reads as an erratic stroboscope rather than an intentional light show.
2. **Mid-Bar Forced Swaps on Acoustic Transients (`blh`):**
   In `lib/features/visualizer/visualizer_effects.dart`, the `blh` (heard hit) path triggers whenever an instrument (guitar chord, piano strike, vocal phrase, brass) arrives after a brief pause (`_heard.gapBeforeMs >= 1000.0` or `hasSwapDrought`).
   This triggers a forced color swap in the middle of a bar and calls `_barCadence.snapNextObservation()`, disrupting the flywheel phase and cadence symmetry.
   This violates **SPEC R1**: *"Never a swap caused by a vocal, a single loud note, or any other isolated transient"* and *"Colour swaps land on main beats only."*

## Solution
1. **Configurable Preferred Cadence (Stride 2 Standard):**
   - In `lib/audio/bar_cadence.dart`, introduce `stridePrefer2` (or remote key `bl_prefer_stride_2`, default enabled/controllable via remote config).
   - When active, for music in the standard tempo range (75–165 BPM), `BarCadence` defaults to **Stride 2** (every second beat, locking to downbeats 1 and 3 in 4/4 time).
   - Stride 1 is reserved exclusively for high-density drop / climax sections or when explicitly overridden.
2. **Lock Out `blh` During Active Rhythm (`barCadenceLeads`):**
   - In `lib/features/visualizer/visualizer_effects.dart`:
     When `barCadenceLeads(nowMs)` is true (the grid and flywheel are actively tracking tempo and phase), `blh` is strictly forbidden from triggering off-grid swaps or snapping the flywheel observation.
   - Forced swaps on heard onsets are allowed only when restarting after true silence or during unguided searching mode when no grid leads.
3. **Instrumentation Energy Modulates Brightness, Not Color:**
   - Intermediate instrumental strums, piano chords, and vocal accents modulate dynamic visual brightness and pulse, leaving color locked to the structural meter.

## Verification
- `flutter test test/audio/bar_cadence_test.dart`
- Scoped visualizer swap tests in `test/features/visualizer/`
- `flutter analyze --no-pub` (0 errors, 0 warnings, 0 infos)
