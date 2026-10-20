# Issue 32: Visualizer Ergonomics & Rendering Polish (Hold-to-Exit, Concert Edge Guard, Zero-Allocation Pulse Loop)

- **Status:** Done
- **Flags:**
  - `ui_hold_exit` (default `1.0` in Dart; disabled if `< 0.5`)
  - `ui_edge_guard` (default `1.0` in Dart; disabled if `< 0.5`)
  - `ui_edge_guard_width` (default `24.0` dp, clamped `8.0` to `48.0` dp)

## Problem

1. **Accidental touches & palm interference at concerts:**
   When holding the phone with one hand high in the air while jumping or dancing in a crowded venue, the user's palm frequently touches the edge of the capacitive display. In the previous implementation, any touch was registered as a gesture, causing accidental horizontal swipes (which changed effect styles mid-song) or phantom taps.
2. **Frustrating triple-tap exit during vigorous movement:**
   The triple-tap gesture required three rapid taps within a strict 550 ms window. While jumping or in heavy crowd movement with sweaty hands, users frequently missed the timing, resetting the tap counter and becoming frustrated trying to exit the visualizer.
3. **GC pressure in `PulseEffectV2` render loop:**
   In `visualizer_effects.dart`, `PulseEffectV2.paint()` dynamically allocated new `List<Color>` and `List<double>` objects for `ui.Gradient.radial` on every single frame for every active pulse wave. At 60/120 Hz with 3–4 waves, this generated over 700 ephemeral list allocations per second, increasing Dart Eden space churn and causing potential micro-jank on high-refresh OLED displays.
4. **Apple / iOS polish:**
   The exit experience needed to feel natural, smooth and elegant on iOS devices (Dynamic Island / notch safe area compliance, haptic feedback integration, clear visual cues).

## Changes

1. **Concert Guard (Edge Palm Rejection):**
   - Added pointer-level detection in `visualizer_screen.dart` via `Listener`: touches initiating within `_edgeGuardWidth` (24 dp) of the left, right, top, or bottom screen edges are flagged as `_pointerIgnored = true`.
   - Ignored edge touches do not trigger effect-switching swipes, tap counters, or hold gestures.
2. **Hold-to-Exit Gesture (`HoldToExitIndicator`):**
   - Implemented a primary interactive hold gesture: pressing and holding anywhere away from screen edges for 1200 ms triggers a clean exit.
   - Designed `HoldToExitIndicator` (`lib/features/visualizer/hold_to_exit_indicator.dart`): an Apple-grade translucent circular progress ring filling clockwise from 12 o'clock, with soft backdrop disc, icon, and localized label (`visHoldToExit`).
   - Integrated progressive haptics: subtle selection clicks at 50% and 80%, followed by heavy impact on completion.
   - Retained triple-tap as a seamless secondary fallback (backward-compatible).
   - Added `visHoldToExit` localized string across all 9 supported locales (`en`, `sl`, `de`, `es`, `fr`, `hr`, `id`, `it`, `pt`) and regenerated l10n via `flutter gen-l10n`.
3. **Zero-Allocation Render Loop in `PulseEffectV2` (`visualizer_effects.dart`):**
   - Replaced ephemeral per-frame list instantiations with pre-allocated reusable lists (`_flashColors`, `_ringColors`, `_ringStops`).
   - In `paint()`, updated lists in-place before passing to `ui.Gradient.radial()`, eliminating hundreds of heap list allocations per second without altering the visual output.
4. **Remote Config & Safe Fallback Hierarchy:**
   - Both `ui_edge_guard` and `ui_hold_exit` are enabled by default (`1.0`) and can be disabled or tuned on-the-fly via remote config (`cfgBool`, `cfgDouble`).

## Tests

- `test/features/visualizer/hold_to_exit_indicator_test.dart`: verifies visibility, opacity animation, label and painter execution.
- `test/features/visualizer/pulse_effect_alloc_test.dart`: verifies `PulseEffectV2` zero-allocation render loop runs cleanly across 60 frames under active audio onset.
- `test/features/visualizer/edge_guard_test.dart`: verifies edge boundary calculations across screen edges.
- Full visualizer suite (317 tests green): `flutter test test/features/visualizer/`.
- Full project analyzer: `flutter analyze --no-pub` -> No issues found (0 errors, 0 warnings, 0 infos).
