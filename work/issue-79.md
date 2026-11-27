# Issue 79 — MS-05: Effect Previews (`Basic`, `Pulse`, `Flow`, `Flash`) & Palettes

- **Branch:** `feat/ms-05-effect-previews-and-palettes`
- **Spec:** `docs/design-blueprint/stage-1/ms-05-effect-previews-and-palettes.md`
- **Choice Locked:** Choice A (`HomeEffectCarousel` converted into a 4-effect labeled showcase opening `SetupScreen(initialEffect: ...)` without silent state mutation; club photos removed from APK bundle).

## Scope
1. **Honest `EffectCard` Previews (`lib/features/settings/setup_cards.dart`):**
   - `BasicCutPainter`: sharp diagonal split rendering both `c1` and `c2` (swapping halves cleanly at `t >= 0.5`).
   - `_FlowWavesPainter`: removes dead `canvasColor`, replaces solid black with tinted deep `c1/c2` base and 4 balanced 1:1 `c1/c2` ribbons.
   - `EffectCard`: subtle live beat loop when selected (honoring `MediaQuery.disableAnimationsOf(context)`), plus optional `warningBadge` when Flash torch is unavailable/disabled.
2. **4-Effect `HomeEffectCarousel` (`lib/features/home/widgets/home_tiles.dart`, `home_screen.dart`, `pubspec.yaml`):**
   - Cycles all 4 effects (`Basic`, `Pulse`, `Flow`, `Flash`) using shared live preview painters, clear labels, and arrow indicator.
   - Tapping opens `SetupScreen(initialEffect: style)` without silently mutating `EffectStyle`.
   - Removes `- assets/images/carousel/` from `pubspec.yaml` (raw JPGs remain on disk for website/decks).
3. **Eliminate Phantom `customColor3 = #FFFFFF` Leak & Fix Custom Picker (`models.dart`, `app_state.dart`, `visualizer_screen.dart`, `setup_screen.dart`, `setup_cards.dart`):**
   - Migrates stored/wire `customColor3 == 0xFFFFFFFF` to `null` (2-color custom palette by default).
   - Removes `initialColor3`/`_color3` from `CustomColorPickerSheet`, removes luminance sorting on Setup's Custom tile (`_paletteTile`), applies `ColorSafety.toSafeGamut` uniformly to gradient bar/slots/swatches/handle, and adds a vertical brightness rail alongside `_HueBar`.
4. **`Flash` Capability Guard (Android + iOS + Dart + Setup):**
   - Adds `hasTorch` method channel in `MainActivity.kt` (`TorchCameraPicker`) and `AppDelegate.swift` (`AVCaptureDevice.default(for: .video)?.hasTorch`), plus `TorchService.hasTorch()` and `hasTorchProvider`.
   - Warns inline in `SetupScreen` when `torchAllowed == false` (with 1-tap Turn on) or `hasTorch == false`, and disables Start while blocked.
   - *(Note: `MainActivity.kt` and `AppDelegate.swift` changes are compiled in the app build and marked UNVERIFIED by the JVM harness.)*
5. **Dead Code Removal & 9-Locale Parity:**
   - Removes unused `CrowdScenePainter`, `AudienceScenePainter`, and empty `lib/styles/`.
   - Adds `settingsFlashDisabled`, `settingsFlashEnable`, and `settingsFlashNoHardware` across all 9 `lib/l10n/app_*.arb` files.
