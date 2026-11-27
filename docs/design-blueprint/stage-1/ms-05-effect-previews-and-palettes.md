# MS-05 — Effect Previews (`Basic`, `Pulse`, `Flow`, `Flash`) & Palettes

> **Status:** `FINAL APPROVED (2026-11-26) — Choice A Locked; Ready for Scoped Stage 2 Execution (No Code Edits Yet)`  
> **Stage & Domain:** Stage 2 (Preview & Palette Fixes) + Stage 3 Alignment · Visual Experience

---

## 1. Current State & Exact Code Locations (Facts)

1. **`HomeEffectCarousel` silently hijacks user selection (`lib/features/home/widgets/home_tiles.dart:503-632`, `home_screen.dart:333-338`):**
   - Renders 3 unlabelled club photographs (`assets/images/carousel/slide_1..3.jpg`), announces `Semantics(label: effectFlow)`, and **tapping ANY slide silently calls `onSelected(EffectStyle.flow)`** with zero visual selection feedback and without opening `SetupScreen`.
2. **Setup `Basic` preview hides color B (`lib/features/settings/setup_cards.dart:280, 706-739`):**
   - `EffectCard` renders static stills (`_stillT = {basic: 0.0}`), so `BasicCutPainter(c1, c2, 0.0)` draws **a single flat rectangle of `c1` only**—making `Basic` look like a single-color box with zero indication of `c2` or A↔B rhythm.
3. **Setup `Flow` card dead parameter (`setup_cards.dart:844-856`):**
   - `_FlowWavesPainter` accepts `canvasColor` and compares it in `shouldRepaint`, but paints hardcoded `Color(0xFF000000)` underneath 2:1 `A/B/A` bands.
4. **Phantom `customColor3 = #FFFFFF` leak (`setup_screen.dart:714`, `setup_cards.dart:1303`, `models.dart:239-245`):**
   - `SetupScreen` initializes `c3 = settings.customColor3 ?? const Color(0xFFFFFFFF)`, and `CustomColorPickerSheet` saves `_color3` back to `setCustomColors(a, b, c)` with **no UI to view, edit, or clear `customColor3`**.
   - Because `resolveColors()` returns `[c1, c2, #FFFFFF]`, `heroLitColor()` (`home_screen.dart:444-447`) picks `#FFFFFF` for every Custom palette (turning Home hero pure white), and `_brightnessRange()` (`visualizer_screen.dart:1852-1859`) averages luminance with `1.0`, distorting auto-brightness!
5. **Custom picker inconsistencies (`setup_screen.dart:718-719`, `setup_cards.dart:1393, 1408, 1456-1573`):**
   - Setup sorts the swatch preview `[c1, c2]` darkest-left without sorting saved `[customColor1, customColor2]` (misleading `Pulse`, where `c1` = background and `c2` = ring).
   - `CustomColorPickerSheet` applies `ColorSafety.toSafeGamut` to slot tiles (`:1408`), but **not** to the 12 px gradient bar underneath (`:1393`).
   - `_HueBar` allows vertical drag for brightness (`V = 0.20..1.00`) with **zero visual indicator** telling users they can drag vertically.
6. **`Flash` disabled-torch trap (`setup_screen.dart:626-705`, `visualizer_screen.dart:4533-4537`):**
   - Setup lets users choose `Flash` even when `torchAllowedProvider == false` or hardware has no flash—launching into a screen dimmed to `0.0` brightness AND dark torch with zero warning.
7. **Dead preview classes:** `CrowdScenePainter` and `AudienceScenePainter` (`setup_cards.dart:377-698`, 322 L) have 0 callers; `lib/styles/` directory is empty.

---

## 2. Desired Final Behavior & Visual Appearance

1. **Honest, Unmistakable Setup `EffectCard` Previews (`setup_cards.dart`):**
   - **`Basic`:** Replace the flat single-color `t=0` rect with a crisp **split preview showing BOTH `c1` and `c2`** (e.g., sharp diagonal cut `c1 | c2`, plus optional slow/clean beat cut animation when selected, honoring `disableAnimations`). Users immediately see both colors and the hard-cut nature of Basic.
   - **`Pulse`:** Keep accurate concentric `c2` radial ripple shader over `c1` (2 representative rings + warm center bloom matching moderate live energy).
   - **`Flow`:** Balanced **1:1 `c1 / c2` luminous wave gradient** over a tinted deep `c1/c2` base (matching Stage 3 Flow direction, removing dead `canvasColor` field).
   - **`Flash`:** Crisp rear-camera LED icon/glow preview. Add a **hardware + setting guard**: query `hasTorch` and `torchAllowedProvider`; if torch is disabled in Settings or absent on device, display a clear inline notice on the Flash card/footer (*"Flashlight is turned off in Settings"* with 1-tap enable link, or *"No flashlight on this device"*), preventing silent black-screen launches.
2. **Fix `HomeEffectCarousel` (`home_tiles.dart`) — LOCKED CHOICE A:**
   - Stop silently mutating `EffectStyle.flow` on photo tap.
   - Convert into an honest, labeled **4-Effect Showcase Carousel** (`Basic`, `Pulse`, `Flow`, `Flash`) using live/animated previews where feasible; tapping a card opens `SetupScreen` pre-selected to that effect with zero silent state mutation.
   - Move existing club/festival photography out of `HomeEffectCarousel` into `crowdapp.live` website and pitch/presentation decks (verifying any unused bundled image assets before removing them).
3. **Fix Custom Palette & Remove `customColor3` Leak:**
   - Default `customColor3` to `null` (2-color custom palette only; migrate existing saved `customColor3 == 0xFFFFFFFF` cleanly to `null`).
   - Stop silently re-sorting `[c1, c2]` differently from saved order—render Setup's Custom swatch `[c1, c2]` in the exact same order as `Pulse`'s `background (c1)` / `ring (c2)`, and ensure `CustomColorPickerSheet`'s Swap button updates both preview and runtime deterministically.
   - Apply `ColorSafety.toSafeGamut` consistently to the 12 px gradient bar, swatches, and slot tiles.
   - Add a subtle vertical brightness cue (`☀` / vertical track hint) on `_HueBar` so users discover hue + brightness control naturally.
4. **Dead Code Removal:** Delete unused `CrowdScenePainter` & `AudienceScenePainter` (322 L) and empty `lib/styles/` directory.

---

## 3. Rules We Must Not Violate (Invariants)

- Preserve `ColorPalette` enum index order (`lib/common/models.dart:13-33`)—never insert before existing enum values (wire & persisted-settings backward compatibility!).
- Preview colors must always reflect `ColorSafety.toSafeGamut` output bit-for-bit.
- `FlashLimiter.isSaturatedRed` (`R/(R+G+B) >= 0.80`) and similarity guard (`dist >= 110`) remain enforced at custom color pick time.
- Respect `MediaQuery.disableAnimationsOf(context)` for any animated preview.

---

## 4. Android & iOS Impact (D2 Check)

- **Android:** Add lightweight `hasTorch` MethodChannel check in `MainActivity.kt` (`TorchCameraPicker.pickTorchCameraId(cm) != null`) so devices without flash warn cleanly.
- **iOS:** Mirror `hasTorch` check in `AppDelegate.swift` (`AVCaptureDevice.default(for: .video)?.hasTorch ?? false`) so Stage 6 iPads/iOS devices behave identically; all Dart painters and custom color fixes are 100% cross-platform.

---

## 5. Acceptance Criteria & Testing Method

- **Criteria:**
  1. `resolveColors()` for any newly saved Custom palette returns **2 colors** (`customColor3 == null`), and `heroLitColor()` selects the user's primary color rather than white `#FFFFFF`.
  2. `BasicCutPainter` paints pixels of **both** `c1` and `c2` in Setup preview.
  3. Tapping `HomeEffectCarousel` never silently changes `EffectStyle` without opening Setup or showing explicit feedback.
  4. Selecting `Flash` when `torchAllowed == false` or `hasTorch == false` surfaces an actionable warning instead of allowing a black-screen show.
  5. `CrowdScenePainter`, `AudienceScenePainter`, and empty `lib/styles/` removed cleanly.
- **Testing:** `flutter analyze --no-pub`; unit/widget tests for `resolveColors` (`customColor3 == null`), `heroLitColor`, `BasicCutPainter` rendering, `HomeEffectCarousel` tap navigation, and `Flash` torch-disabled guard; visual screenshot check of all 4 EffectCards + Custom Picker in Light & Dark mode.

---

## 6. Explicitly Out of Scope

- Changing live Visualizer DSP/render pipelines (`MusicalConductor`, `PulseEffectV2`, `BarsEffect`, `FlashEffect` runtime torch sync — all Stage 3).
- Adding new preset palettes beyond the 7 existing matte presets + Custom.
