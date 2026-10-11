# Issue 27: Subliminal CROWD. Watermark Branding & Burst Gate

## Goal
Redesign the camera-visible hidden brand overlay (`CROWD.`) to match the primary brand styling (`Geist` typography, `CROWD.` wordmark with dot, tight tracking, optical balance) and add frame-drop safety guard & dark-launched beat-burst mode.

## Changes
1. **`camera_visible_brand_painter.dart`**:
   - Default text `CROWD.` (matching home screen wordmark).
   - Use `fontFamily: 'Geist'`, `FontWeight.w900`, `letterSpacing: -fontSize * 0.04`.
   - Scale wordmark optically (~75% screen width).
2. **`camera_brand_gate.dart`**:
   - Add optional `lastFrameMs` parameter to enforce frame-drop safety (fails if `lastFrameMs > 16.7`).
3. **`visualizer_screen.dart`**:
   - Remote config `brand_burst_enabled` (default OFF, dark launched).
   - Track `_brandBurstRemainingMs` triggered on beat drops / swaps when burst mode is active.
   - Pass paint delta and frame safety to `canRunHiddenBrand`.
4. **`test/features/visualizer/camera_brand_gate_test.dart`**:
   - Add unit tests for `lastFrameMs` frame-drop safety guard.

## Verification
- `flutter analyze --no-pub` must pass cleanly.
- `flutter test test/features/visualizer/camera_brand_gate_test.dart` must pass.
