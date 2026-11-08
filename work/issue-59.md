# Issue 59: Dynamic Breathing Hold-Dimming, Swap-Lift Brightness & Calm Tempo Adaptation

## 1. Problem Description
Field testing build 1.7.0+139 with solo acoustic piano music (Peter Bence arrangements) over a 42-minute session (`353a645b-c781-4fff-8ca5-3e3a92f351a3`) identified two core dynamics issues:
1. **Calm/Quiet Passage Over-Triggering ("kar menja na vsako stvar ki bi lahko bila beat in ni"):**
   - In quiet passages or when music alternates between energetic/loud and slow/quiet, the visualizer kept swapping colors on every slight keystroke transient (~every 1s at stride 2) instead of following the slower tempo.
   - Analysis of session telemetry revealed 1684 out of 2780 beats (60.5%) had low onset strength (`low_osf`) and `bass_ratio` was only 0.264.
   - With `calm_enabled` disabled in live config, `PulseState` never triggered `_calmNow`, leaving `BarCadence` at stride 2 at ~117–130 BPM, causing rapid swaps on melodic decorations.
   - Additionally, `BarCadence.jumpMinConf` was locked at 0.8, preventing the flywheel from adapting to slower tempo changes in acoustic passages where confidence naturally hovers around 0.5–0.7.
2. **Visual Brightness Stepping & Color Shade Jitter:**
   - Continuous 10 Hz hardware screen brightness updates caused visible PWM/gamma stepping and color shade twitching on OLED panels during color holds.
   - The user requested an organic "breathing" brightness model:
     - While holding a color, screen brightness gradually and imperceptibly decays downward towards a dimmer floor ("kot da diha in spotoma").
     - On color swap, brightness lifts cleanly to the new target level based on tempo and energy, masked by the eye's chromatic and saccadic transition ("najvecji razmik v svetlobi se lahko zgodi ko se zamenjajo barve ker se ne opazi").
     - Fast tempos naturally stay bright (swaps happen before decay occurs), while slow tempos dim deeper, creating dramatic visual contrast when the next beat hits.

## 2. Proposed Architecture & Solution
1. **Breathing Hold-Dimming & Swap-Lift Model (`visualizer_screen.dart`):**
   - Flag: `brt_decay_enabled` (default 0.0 in Dart, dark-launched).
   - `_swapBaseBrightness`: calculated at the exact moment of each color swap based on `_brightnessEnergyAvg` and `bpm`.
   - Hold decay: while holding a color (`nowMs - eff.lastColorSwapMs > 300`), brightness decays exponentially:
     `decay = exp(-(holdMs - 300) / tauMs)`
     `target = dimFloor + (_swapBaseBrightness - dimFloor) * decay`
     where `tauMs` = `brt_decay_tau_ms` (clamped 1000..6000, default 2500 ms).
   - On swap, brightness instantly resets up to the new color's `_swapBaseBrightness`.
2. **Acoustic Calm Adaptation (`visualizer_effects.dart`):**
   - Flag: `calm_energy_thresh` (default 0.0 in Dart, clamped 0.0..0.8).
   - When active and `a.energyLevel < calm_energy_thresh` (with hysteresis) in acoustic / low-bass passages (`bass_ratio < 0.32` or `isDecrescendo`), activates `_calmNow = true`.
   - Sets `_barCadence.calm = true`, widening cadence stride to 4 (one full bar) and suppressing frantic off-beat swaps via `_calmBlocks`.
3. **Adaptive Tempo Reseed in Quiet Passages (`bar_cadence.dart`):**
   - Allow `jumpMinConf` to lower to 0.5 during calm / low-energy passages so the clock can track slow rubato / tempo transitions.


## 3. Implementation Details & Reviewer Hardening
1. **Bright Breather Module (`lib/features/visualizer/brightness_breathing.dart`):**
   - Pure Dart implementation, deterministic, injected time (`nowMs`).
   - Default disabled (`brt_decay_enabled=0.0`). Clamped keys: `brt_decay_tau_ms` (800..8000), `brt_decay_depth` (0.05..0.60), `brt_decay_delay_ms` (0..1000).
   - Clean `reset()` method tested offline.
2. **Acoustic Calm Adaptation (`visualizer_effects.dart`):**
   - `_calmEnergyThresh` activates `_isCalmEnergy` when `a.energyLevel < calm_energy_thresh` and low bass bands (< 0.25) for 15 frames (~350ms).
   - Removed `silentFrame` from exit condition so musical rests / staccato pauses between acoustic piano notes do not flap out of calm mode.
   - Lowers `jumpAllowed` threshold to `min(jumpMinConf, 0.50)` during calm mode.
3. **Comprehensive Unit Testing:**
   - `test/features/visualizer/brightness_breathing_test.dart`: 6 tests asserting initialization, decay curves, swap lifts, clamps, and `reset()`.
   - `test/features/visualizer/calm_energy_wiring_test.dart`: 3 tests asserting activation, stride widening to 4, `_calmBlocks` suppression of rapid candidates, survival across inter-note rests, and exit on energy return.

## 4. Verification & DoD
- `flutter analyze --no-pub`: 0 issues found.
- `flutter test`: all 422 visualizer suite tests passed.
- Scoped verification: `.claude/hooks/verify.py` passed with OK.
