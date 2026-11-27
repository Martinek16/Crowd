# Issue-78 — MS-04: Responsiveness, Split-Screen, 2.0× Text Scale, Accessibility & 9-Locale Parity

**Branch:** `feat/ms-04-responsiveness-and-a11y`  
**Spec:** [`docs/design-blueprint/stage-1/ms-04-responsiveness-and-accessibility.md`](../docs/design-blueprint/stage-1/ms-04-responsiveness-and-accessibility.md)

## Summary of Changes
1. **Unified `CrowdTokens` Breakpoints & `2.0×` Text Scale:**
   - Added `CrowdSizeClass` (`compact < 360 dp`, `standard 360–599 dp`, `expanded >= 600 dp`), `maxExpandedWidth = 840`, `shortViewportHeight = 520`, and `wordmarkBandFor(TextScaler)` in `lib/common/crowd_tokens.dart`.
   - Raised `CrowdTokens.maxTextScale` from `1.6` to `2.0` (enforced globally once in `CrowdApp`; removed redundant per-screen `textScaler.clamp` wrappers in `HomeScreen`, `CrowdSubpage`, and `OnboardingSheet`).
   - Deleted legacy `lib/common/responsive.dart`.
2. **Resolved Layout & Overflow Defects + Expanded 2-Column Tablet Layouts:**
   - **Home (`home_screen.dart` / `home_tiles.dart`):** Scaled `wordmarkBand` with `TextScaler` to prevent wordmark collision at `1.6×–2.0×`; reduced `minHero` to `96 dp` on split-screen viewports (`height < 520 px`); capped `hero <= 42%` height on `21:9` tall phones; added `FittedBox(fit: BoxFit.scaleDown)` guards inside `StartTile`, `NearbyTile`, `CodeTile`, and grid tiles (`OptionTile` / `HomeLinkTile`) for zero `RenderFlex` overflows across `320×568..1024×1366` and `390×420` at `1.0×–2.0×`.
   - **Subpages (`home_pages.dart`):** Converted `CrowdSubpage` from `Stack` + `Positioned` to a non-overlapping `Column` (`Expanded(SingleChildScrollView)` + pinned footer) so `AudioPage._statusLine` never collides with scrolled rows; added `>= 600 px` 2-column layouts on `AudioPage` and `SettingsPage` and equal `1:1` button splits on compact screens.
   - **Setup (`setup_screen.dart` / `setup_cards.dart`):** Scaled `_effectRow` label height dynamically with `MediaQuery.textScalerOf(context)` and added a balanced 2-column layout for `>= 600 px` screens.
   - **Visualizer & Scanner (`visualizer_screen.dart` / `qr_scanner_screen.dart`):** Centered `_GuestPhaseOverlay` inside `maxPageWidth` and capped `QRScannerScreen` top/bottom overlays to `CrowdTokens.maxPageWidth` on tablets/foldables.
3. **Accessibility Semantics & Contrast:**
   - Added `Semantics` labels & `Tooltip` on `_BackButton`, `QRScannerScreen` back button, `EffectCard`, `_GuestPhaseOverlay` Exit, `HoldToExitIndicator` (`liveRegion`), `_HostCountBadge`, and `_ClientSignalBadge`.
   - Raised `Colors.white38` section headers in `debug_overlay.dart` to `Colors.white70`.
4. **Context-Reviewed 9-Locale Parity:**
   - Removed all `206` orphan `orgDash*` keys across non-English ARB files and completed all `15` missing keys in `de`, `es`, `fr`, `id`, `it`, and `pt`; `flutter gen-l10n` reports `0` untranslated messages (`429` identical keys in all 9 `.arb` files).
