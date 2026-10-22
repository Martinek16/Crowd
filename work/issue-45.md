# Issue 45 — Drop Impact Recovery, Sub-Bass Band Fusion, and Color Symmetry Guard

## Problem Statement & Context
Following user testing and telemetry analysis (`probe_latest_change.jsonl`):
1. **Missed Drops & Post-Breakdown Phase Uncertainty:**
   - Drops following build-ups or silence were consistently missed or late.
   - *Root cause 1 (Frequency Band Mismatch):* `MusicalSectionDetector.process` and `DropRecoveryController.process` received only `features.bands[0]` (20–60 Hz). Hardware phone microphones steeply attenuate below 80–120 Hz, leaving `bands[0]` chronically below 0.08, making `subBass > 0.25` mathematically impossible to satisfy.
   - *Root cause 2 (Decoupled Drop Recovery):* `DropRecoveryController.triggered` only snapped `BeatClock.snapToPhase(0.0)` but was not wired into `AnalyzedAudio.isDropEdge`.
   - *Root cause 3 (Flywheel Coast Lockout):* `BarCadence` coasts for 8000 ms (`bl_coast_ms: 8000`), asserting `barCadenceLeads(nowMs) == true`. Because `a.isDropEdge` was never true, `takeHit` was blocked by `(!barCadenceLeads || a.isDropEdge)`.
2. **Asymmetric Color Flicker ("vedno barva 1, barva 2 samo za hip na beat in takoj nazaj"):**
   - Telemetry showed intervals of 112s to 173s on Color 1, with sudden `wd` (watchdog) or `blh` swaps to Color 2 immediately followed 139ms–241ms later by regular engine blocks (`'abs'`) or immediate flip back to Color 1 if $> 334$ ms.
   - *Root cause:* When an external/forced swap (`blh`, `wk`, `wd`, `tx`) committed, `BarCadence` was never notified. Its flywheel schedule `_nextMs` continued ticking toward its previously scheduled beat. If `_nextMs` arrived 350 ms later, `_barCadence.onFrame` committed a swap back to Color 1, leaving Color 2 on screen for only a fraction of a second while Color 1 lasted for bars.

## Proposed Changes

### 1. `lib/audio/bar_cadence.dart`
- Add `noteExternalSwap(double nowMs, {double? bpm})`:
  - When an external swap commits outside `BarCadence`'s own onFrame edge, pushes `_nextMs` forward so that the next scheduled beat cannot occur earlier than `nowMs + 0.85 * period - leadMs`.
  - Resets `_count = 0` to align subsequent swaps with the stride, guaranteeing 50/50 display duration symmetry and eliminating sub-beat bounce back.

### 2. `lib/audio/audio_analyzer.dart`
- Compute `dropSubBass` using low-band fusion (`bands[0] + bands[1]` or 60–250 Hz kick energy) gated by `drop_band_combo` (or `drop_rec_enabled`).
- Feed `dropSubBass` to `_sectionDetector.process` and `_dropRecovery.process`.
- Wire `dropRes.triggered` into `isDropEdge`:
  `final isDrop = _sectionDetector.consumeDropEdge() || dropRes.triggered;`

### 3. `lib/features/visualizer/visualizer_effects.dart`
- In `_commitUnifiedSwap`:
  - When `path != 'bl'`, notify `_barCadence.noteExternalSwap(nowMs.toDouble(), bpm: a.bpm)`.
- In `takeHit` / pre-drop resume:
  - If a breakdown/calm gap was observed ($\ge 1000$ ms) followed by an onset surge, allow `takeHit` to commit and snap phase.

### 4. `lib/core/dsp_params.dart`
- Register `drop_band_combo` (default 0.0, range 0.0..1.0, recommended 1.0).
- Register `bl_symmetry_guard` (default 0.0, range 0.0..1.0, recommended 1.0).

### 5. Verification & Review
- Offline unit tests in `test/audio/bar_cadence_test.dart` verifying `noteExternalSwap` prevents sub-beat bounce-back.
- Unit tests in `test/audio/drop_recovery_test.dart` and `test/audio/musical_section_test.dart` verifying low-band drop detection.
- `flutter analyze --no-pub` (zero issues, 0 errors, 0 warnings, 0 infos).
- `flutter test` (full suite: 2350+ tests passing).
- `python .claude/hooks/verify.py` (PASS on analyze + all 5 owning targets).
- Adversarial review fixes:
  - `lib/audio/audio_analyzer.dart`: Removed `_dropBandCombo = false;` from `reset()` so remote configuration persists across audio session interruptions.
  - `docs/DSP_CONFIG.md`: Added documentation for `drop_band_combo` and `bl_symmetry_guard`.
- Eval gate:
  - `python tools/eval/eval.py --tracks synth_drop_edm_128` (score 71.90, deterministic=True).
