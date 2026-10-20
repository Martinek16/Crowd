# Issue 35: Shared-Grid Flip Floor & Anti-Stutter Guard

## 1. Context & Motivation
Field telemetry from real device testing on Samsung Galaxy S20 FE (`SM-G780G`, app version 1.6.8, sessions `1471a26a`, `4c6a48d3`, `3a505e0d`) revealed sporadic rapid double-swaps / strobe artifacts where colors flipped twice in immediate succession:
- Measured gaps in session `1471a26a` telemetry:
  - $t = 178.8\text{ s}$: 42 ms gap followed by 67 ms gap.
  - $t = 107.8\text{ s}$: 82 ms gap.
  - $t = 64.6\text{ s}$: 147 ms gap.
  - $t = 57.0\text{ s}$: 184 ms and 209 ms gaps.
- 21 out of 1549 visible flips occurred under the 334 ms WCAG photosensitivity floor.

## 2. Root Cause Analysis
1. In `SwapEffect`, reactive commits (`_commitUnifiedSwap`, `_commitTexturalSwap`, `_commitWatchdogSwap`) pass `_absoluteFloorBlocks` (enforcing `VisualStateMachine.kPhotosensitivityFloorMs` = 334 ms).
2. However, in group mode (host driving shared grid or client following), the display is flipped via `applyHostSwap(showingA)`. This path bypassed all minimum gap / photosensitivity floors, writing directly to `_showing = showingA`.
3. With `hgs_enabled` dark-launched (legacy `HostGridSteer` path active), the grid anchor remained fixed while detected BPM wobbled on ambiguous music passages. A tempo change shifted the boundary position by $k \cdot \Delta \text{swapMs}$, causing rapid boundary crossings (index jumps within the same epoch, e.g. 143 $\rightarrow$ 122 or 241 $\rightarrow$ 304).
4. These index jumps triggered `applyHostSwap` in immediate succession (42 ms – 82 ms apart).

## 3. Implementation
1. **`GridFlipFloor` (`lib/audio/grid_flip_floor.dart`):**
   - Pure Dart class with injected time.
   - Enforces the hard 334 ms floor (`minGapMs = 334`) on shared-grid flips.
   - **Target-preserving design:** when a flip arrives inside the floor, the target color is deferred and released as soon as 334 ms has elapsed via `tick(nowMs)`.
   - **Cancellation of transient flaps:** if the grid flips $A \rightarrow B \rightarrow A$ within the floor (e.g. 42 ms + 67 ms), the target returns to the currently displayed color, cancelling the strobe cleanly without unnecessary visual disruption.
2. **Integration in `SwapEffect` (`lib/features/visualizer/visualizer_effects.dart`):**
   - Added `applyHostSwap(bool showingA, {int? nowMs})`.
   - Added `tickHostSwap(int nowMs)` to release deferred flips per frame.
   - Wired `applyRemoteConfig` and `reset()`.
3. **Integration in `VisualizerScreen` (`lib/features/visualizer/visualizer_screen.dart`):**
   - Passed timestamps to `applyHostSwap(showingA, nowMs: ...)`.
   - Called `eff.tickHostSwap(...)` in the render ticker loop on every frame.
4. **Parameter Registration (`lib/core/dsp_params.dart`):**
   - `gs_flip_floor_enabled` (0.0 / 1.0, default 0.0)
   - `hgs_enabled` (0.0 / 1.0, default 0.0)

## 4. Verification & Testing
- Unit tests in `test/audio/grid_flip_floor_test.dart` (7 tests green):
  - Verified dark launch default (disabled passes through).
  - Verified 334 ms floor enforcement and deferred release.
  - Verified rapid $A \rightarrow B \rightarrow A$ cancellation without strobing.
  - Verified `minGapMs` matches `VisualStateMachine.kPhotosensitivityFloorMs`.
- Integration tests in `test/features/visualizer/swap_count_paths_test.dart` (5 tests green).
- Full static analysis: `flutter analyze --no-pub` $\rightarrow$ 0 errors, 0 warnings, 0 infos.
