# Issue 36: Tempo Stability in Low Clarity & Anti-Halving Guards

## 1. Context & Motivation
Field telemetry from session `1471a26a` (and sessions `4c6a48d3`, `3a505e0d`) on Samsung Galaxy S20 FE (`SM-G780G`) showed persistent tempo halving and flapping during complex, dense musical sections with low beat clarity (`clarity < 0.40`):
- **Stale Hold Artifact:** Between $t = 620\text{ s}$ and $t = 720\text{ s}$ (100 seconds), the published tempo remained pinned at **90.6 BPM**, while:
  - Dart IOI histogram steadily measured **180.2 – 186.0 BPM** (a 2× octave above published) with high confidence.
  - Native bank tracked **143.0 – 154.0 BPM**.
  - BEX became unstable on the breakdown (`bex_bpm` wandering 50 – 72 BPM, `bex_hold = 1.0`).
- **3:2 & Octave Flapping:** On sections with triplet polyrhythms or dense melodic layers, the published tempo oscillated between 95 BPM, 142 BPM, and 190 BPM, causing the beat clock period to fluctuate between 420 ms and 633 ms (+213 ms).

## 2. Root Cause Analysis
1. **Circular Lock in `_bexHeldBpm` & `TempoDwell`:**
   - In `AudioAnalyzer` (§6.5), when `bex_tempo_src` is enabled, `_bexHeldBpm` holds the last stable BEX tempo. However, `_bexHeldBpm` currently has **no staleness expiry**. If BEX never becomes stable again during dense/breakdown sections, `_bexHeldBpm` overrides `effectiveBpm` indefinitely.
   - Downstream, `TempoDwell` Leg D (`releaseMs = 20000`) checks `backed = [candidateBpm, ...support].any(...)`. Because `candidateBpm` is set to `_bexHeldBpm`, the held candidate votes for itself, preventing Leg D from ever timing out.
2. **`OctaveRelease` Starvation on Unstable BEX:**
   - `OctaveRelease` (`_octRelease`) only releases if `bexLiveBpm` agrees with `ioiBpm` (`agreeTol = 0.04`). When BEX is noisy/unstable on complex music, `bexLiveBpm` diverges, completely disabling `OctaveRelease` even when Dart IOI has high confidence at 2× or 0.5× the held tempo for minutes.
3. **Low-Clarity Jitter in `TempoDwell`:**
   - Dwell times (`kPlainDwellMs = 2500`, `kAliasDwellMs = 6000`) are fixed. During low clarity sections, brief 2.5 s melodic accents trip plain dwell, flipping the tempo prematurely.

## 3. Proposed Solutions (Dark-Launched)
1. **`BexHoldTimeout` (`bex_hold_max_ms`):**
   - Configurable staleness timeout (ms, default 0 = disabled/dark).
   - If `bex_hold_max_ms > 0` and BEX has not produced a stable decision for `bex_hold_max_ms` while an independent detector (Dart IOI or Native Bank) is active and unrailed, `_bexHeldBpm` yields back to the live arbiter.
2. **`TempoDwell` Independent Support Mode (`tdw_support_sources_only`):**
   - When enabled (default 0 = disabled/dark), `TempoDwell` Leg D evaluates `backed` strictly against independent sources (`support`), as originally specified in §15.38, preventing circular self-backing.
3. **`LowClarityDwellMultiplier` (`tdw_low_clar_mult`):**
   - When `clarity < 0.40` and `tdw_low_clar_mult > 1.0` (default 1.0 = disabled), dwell time is scaled up to prevent short melodic transients from flipping tempo on dense material.
4. **`OctaveRelease` IOI Corroboration Mode (`bex_oct_ioi_conf`):**
   - When enabled (default 0 = disabled/dark), if `_beatDetector.bpmConfidence >= bex_oct_ioi_conf` and has consistently held an octave (2× or 0.5×) of `heldBpm` for `bex_oct_beats` without BEX needing to agree (when BEX is unstable), release to the confident IOI octave.

## 4. Implementation Details & Architecture Corrections
1. **Upstream BEX Hold Staleness Protection (`bex_hold_max_ms`)**:
   - Implemented in `AudioAnalyzer`: tracks `_bexUnstableElapsedMs`.
   - Staleness timer pauses/freezes during silence (`features.rms < 0.004`) or quiet musical breakdowns (`softPassage`) unless an alternative detector has active credible evidence (`altActive`).
   - Clears `_bexHeldBpm = 0.0` upon timeout, yielding cleanly back to the live arbiter.
2. **TempoDwell Independent Support Mode & Breakdown Protection (`tdw_support_sources_only`)**:
   - In `TempoDwell.decide`: evaluates `backed` strictly against independent sources (`support`) when enabled.
   - Crucial floor-guard integration: if `floorGuardHolds` is true (e.g. during a quiet breakdown), Leg D release is prevented (`!floorGuardHolds`) and `_lastSupportMs` is maintained fresh so quiet breakdowns do not drop committed tempo.
3. **Low-Clarity Dwell Multiplier (`tdw_low_clar_mult`)**:
   - Scales plain and alias dwell times when continuous beat clarity is `< 0.40`.
4. **Corroborated IOI Standalone Octave Release (`bex_oct_ioi_conf`)**:
   - In `OctaveRelease.onFrame`: rejects railed IOI histogram (`!ioiRailed`).
   - Requires Native Bank corroboration (8 beats) or extended stability ($\ge 16$ beats) before releasing to an IOI octave when BEX is wandering or unstable.
5. **Central Parameter Registration**:
   - Registered `bex_hold_max_ms`, `tdw_support_sources_only`, `tdw_low_clar_mult`, `bex_oct_ioi_conf` in `lib/core/dsp_params.dart`. All dark-launched (default 0.0 / 1.0).

## 5. Verification & Test Results
- `flutter analyze --no-pub`: 0 errors, 0 warnings, 0 infos.
- `python .claude/hooks/verify.py`: PASS (1749 tests passed, 2 skipped).
- Unit tests:
  - `test/audio/tempo_dwell_test.dart` (30 tests green).
  - `test/audio/octave_release_test.dart` (12 tests green).
  - `test/audio/bex_tempo_hold_test.dart` (3 tests green).
  - `test/audio/bex_tempo_source_test.dart` (2 tests green).
