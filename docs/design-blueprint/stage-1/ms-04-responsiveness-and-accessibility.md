# MS-04 — Responsiveness, Split-Screen, Text Scale & Accessibility

> **Status:** `FINAL APPROVED (2026-11-26) — Ready for Scoped Stage 2 Execution (No Code Edits Yet)`  
> **Stage & Domain:** Stage 2 · Mobile Experience

---

## 1. Current State & Exact Code Locations (Facts)

1. **Competing responsive systems:** `lib/common/responsive.dart` (`dp()`, `sp()`, `isTablet`, `isSmallPhone`) is used in only **1 file** (`lib/features/visualizer/microphone_permission_view.dart:43-71`). The rest of the UI uses fixed `CrowdTokens` pixel constants + width caps (`maxContentWidth=440`, `maxPageWidth=520`, `maxSheetWidth=480` at `crowd_tokens.dart:193-200`) + `maxTextScale = 1.6` (`app.dart:334-336`, redundantly re-applied in 5 screens).
2. **Six verified layout breaks & overflow defects:**
   - **Break 1 (`HomeScreen` wordmark collision at 1.6×):** `sheetHeaderHeight = media.padding.top + CrowdTokens.wordmarkBand` (`home_screen.dart:454`) keeps `wordmarkBand` fixed at `60 dp` while the `50 pt` wordmark scales to `~80 pt` (`HomeHero` scales padding at `:527`), colliding into the top card when scrolled up.
   - **Break 2 (`SetupScreen` overflow at 1.6×):** `_effectRow` hardcodes `side + _effectLabelHeight` (`22 dp`, `setup_screen.dart:580, 608`) without scaling for `textScaler`, overflowing `EffectCard`'s `Column` (`setup_cards.dart:322-358`).
   - **Break 3 (`_BatteryOptimizationSheet` button clipping):** `battery_optimization_prompt.dart:107-118` uses a `1:2` `Expanded` split where `"Skip for now"` (`betaSkip`) ellipses/clips at `320–360 px` widths *(resolved in Stage 2 by removing `BatteryOptimizationPrompt` per `MS-03`; the underlying `1:1` split rule still applies to all remaining dual-action sheets)*.
   - **Break 4 (`HomeScreen` clipped off-screen in 420 px split-screen):** At `height = 420 px`, `hero` clamps to `220 dp` + `primary ≈ 364 dp` = `584 dp`, pushing `StartTile` half off-screen and `NearbyTile`/`QrTile` completely below the fold (`home_screen.dart:1022-1026`), while `21:9` tall phones dump excess height into an oversized empty hero (`~570 dp`).
   - **Break 5 (`AudioPage` bottom footer overlap):** `CrowdSubpage` (`home_pages.dart:168`) reserves `52 + 16 + bottomActionGap` for one button, while `AudioPage` adds `_statusLine` above the buttons (`:1662-1689`), overlapping scrolled "Advanced" rows.
   - **Break 6 (`_GuestPhaseOverlay` & `QRScannerScreen` uncapped/overflow):** `_GuestPhaseOverlay` uses a non-scrolling `Column` with two `Spacer()`s (`visualizer_screen.dart:5963-6037`), overflowing on short split-screen or `1.6×` text scale, and neither `_GuestPhaseOverlay` nor `QRScannerScreen` (`qr_scanner_screen.dart:143-183`) caps width on foldables/tablets.
3. **Accessibility & Localization gaps:**
   - Only **8 files** in `lib/` use `Semantics` / `semanticLabel`; icon back buttons (`_BackButton` at `home_pages.dart:259` has no `label`, `QRScannerScreen` has no tooltip) and Visualizer controls lack screen-reader descriptions.
   - `Colors.white38` hints in Visualizer/MicPermission fail WCAG 4.5:1 contrast; `1.6×` max text scale is below WCAG 1.4.4's `2.0×` standard.
   - **6 of 9 locales (`de`, `es`, `fr`, `id`, `it`, `pt`) miss 15 keys** (`610` keys vs `625` in `sl`/`hr` and `419` in `en`), including **6 active UI strings** (`eventErrHotspotUnavailable`, `eventErrNanWifiOff`, `paletteCustom`, `settingsEditShow`, `settingsShowIcon`, `settingsShowIconHint`) falling back to English, while 8 of 9 files carry **206 orphan `orgDash*` keys**.

---

## 2. Desired Final Behavior & Visual Appearance

1. **One Unified Breakpoint Model (`CrowdTokens` Breakpoints — Retire `responsive.dart`):**
   - Remove `lib/common/responsive.dart` (migrating `MicrophonePermissionView` onto `CrowdTokens`).
   - Standardize 3 responsive size classes:
     - **Compact (`width < 360 px`):** `1:1` action splits on bottom bars/sheets, single-column wrapping cards, full-width sheets. *(Note: `_BatteryOptimizationSheet` itself is removed in Stage 2 per `MS-03`.)*
     - **Standard Phone (`360–599 px`):** Baseline single column (`maxContentWidth = 440`, `maxPageWidth = 520`, `maxSheetWidth = 480`). Cap Home hero height on tall `21:9` displays (`<= 42%` of viewport height). When viewport height `< 520 px` (split-screen / landscape), switch `HomeScreen` to compact scrollable metrics so primary cards remain reachable.
     - **Expanded / Foldable / Tablet (`width >= 600 px`):** Offer balanced **2-column layouts** on `SetupScreen` (Palettes & Effects left, ShowCard & Start right) and `SettingsPage`/`AudioPage` (`maxExpandedWidth = 840`), and apply `maxPageWidth` centering to `QRScannerScreen` and `_GuestPhaseOverlay`.
2. **Fix All Verified Layout & Scale Defects:**
   - Scale `wordmarkBand` and `_effectLabelHeight` dynamically with `textScaler` (or use intrinsic `Expanded`/`Wrap`/scrollable sizing rather than fixed pixel heights).
   - Move `AudioPage`'s `_statusLine` inside `CrowdSubpage`'s measured `bottomBar` slot (or `Column` outside the scroll area) so scroll content never collides with it.
   - Make `_GuestPhaseOverlay` scrollable (`SingleChildScrollView` + `ConstrainedBox(minHeight)` replacing bare `Spacer()`s).
3. **Accessibility (`2.0×` Real OS Text Scale, Semantics, Contrast) & Context-Reviewed 9-Locale Parity:**
   - Raise global `textScaler` clamp in `app.dart` from `1.6` to **`2.0`** (removing the 5 redundant per-screen clamps once containers handle `2.0×` cleanly), and **verify against real OS accessibility font-size settings** (not only synthetic viewport dimensions).
   - Add descriptive `Semantics` labels to every icon button, tile, toggle, and Visualizer exit/badge control.
   - Lift secondary/hint text on dark overlays from `Colors.white38` to `>= 0.72` opacity (`#EFE9D3` at 72%+) for clear readability.
   - Complete the **15 missing keys** in `de`, `es`, `fr`, `id`, `it`, `pt` with **context-reviewed human/domain-checked translations (no blind machine-only translation)**, prune the **206 orphan `orgDash*` keys** from the 8 non-English ARBs, and run `flutter gen-l10n`.

---

## 3. Rules We Must Not Violate (Invariants)

- **Zero `RenderFlex` overflows** across viewports `320×568` through `1024×1366` and `390×420` split-screen at `1.0×` and `2.0×` text scale.
- Minimum interactive touch target remains **`>= 48 × 48 dp`** (`CrowdTokens.minTarget`).
- Never lock orientation to portrait in `AndroidManifest.xml` in a way that breaks foldable/tablet multi-window resizing (keep `shortEdges` cutout mode).

---

## 4. Android & iOS Impact (D2 Check)

- **Android:** Directly stabilizes Samsung Z Fold / small 320 px phones / Android split-screen without modifying native Kotlin.
- **iOS:** Clean `>= 600 px` tablet layout directly prepares iPad support (`TARGETED_DEVICE_FAMILY = "1,2"`) for Stage 6 App Store approval, while `2.0×` Dynamic Type scaling satisfies Apple Accessibility Inspector expectations.

---

## 5. Acceptance Criteria & Testing Method

- **Criteria:**
  1. `lib/common/responsive.dart` removed; 0 `dp()`/`sp()` references remain.
  2. `test/common/device_compatibility_test.dart` passes across all 12 viewports + `390×420` split-screen + `SetupScreen`, `AudioPage`, `_GuestPhaseOverlay`, and `QRScannerScreen` at **`1.0×` and `2.0×`** text scale with 0 overflow exceptions.
  3. All 9 `lib/l10n/app_*.arb` files have identical key sets (**0 missing keys**, **0 orphan keys**) and `flutter gen-l10n` passes cleanly.
  4. Semantics widget test verifies non-empty labels on back buttons and Visualizer exit controls.
- **Testing:** `flutter analyze --no-pub` + expanded `test/common/device_compatibility_test.dart` + automated ARB key-parity & context-review check + physical device / real OS accessibility font-size test & split-screen check.

---

## 6. Explicitly Out of Scope

- Changing `VisualizerScreen` light-show canvas rendering or landscape show mode.
- Audio DSP or WCAG flashing/red-saturation frequency checks (Stage 3).
