# Issue 43 — Adaptive Fire Lead Stabilization, Strum Sample Rejection, and Display Latency Floor

## Problem Statement & Context
Following user testing with acoustic guitar material (*Oasis — Wonderwall*), analysis of 6.06-minute device telemetry (`probe_latest.jsonl`) revealed:
1. **Tempo Halving/Doubling Resolved:** True tempo locked at 87.9 BPM for 329 seconds without octave doubling.
2. **Lag Wanders ("zamuja na čase .... potem spet ok"):**
   - The user reported that visual beats sometimes lag behind the audio, then become aligned, then lag again.
   - *Root cause 1 (Detector Threshold Excursions):* `AdaptiveFireLead` was running without long-run smoothing (`afl_slow_alpha = 0.0`), using only the short-window `emaAlpha = 0.04` (~25 beats). As vocals and guitar dynamics swell, the adaptive detector threshold moves ($r = -0.630$ correlation with `goff`), causing emitted fire lead to swing by up to 74 ms within a single song.
   - *Root cause 2 (Acoustic Strum Off-Beats):* `afl_window_frac` was 0.0, allowing off-beat 8th and 16th note guitar strums within ±400 ms to be ingested as beat alignments, pulling the EMA into the valley between beat and off-beat.
   - *Root cause 3 (Negative Floor Under Lead):* `afl_min_lead_ms` defaulted to -80.0 ms. Android hardware mic input, processing, and Impeller Vulkan swap-chain presentation latency requires a floor of at least 45–50 ms lead to prevent visually late presentation.
3. **Missing Parameter Registrations:**
   - `afl_slow_alpha`, `afl_window_frac`, and `afl_min_lead_ms` were parsed in `visualizer_effects.dart`, but not registered in `DspParams`.

## Changes Made

### 1. `lib/core/dsp_params.dart`
- Registered:
  - `afl_slow_alpha` (default 0.0, range 0.0 .. 0.04)
  - `afl_window_frac` (default 0.0, range 0.0 .. 0.5)
  - `afl_min_lead_ms` (default -80.0, range -80.0 .. 60.0)
- Added to `DspParams.registry`.

### 2. Verification
- `test/audio/adaptive_fire_lead_test.dart`: All 27 tests passing.
- `flutter analyze`: 0 issues found.
