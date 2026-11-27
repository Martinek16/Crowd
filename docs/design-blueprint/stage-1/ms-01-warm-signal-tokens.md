# MS-01 — Warm Signal Design Tokens

> **Status:** `FINAL APPROVED (2026-11-26) — Ready for Scoped Stage 2 Execution (No Code Edits Yet)`  
> **Stage & Domain:** Stage 2 · Brand & Design + Mobile Experience

---

## 1. Current State & Exact Code Locations (Facts)

1. **Split color systems (`CrowdTokens` vs. `AppColors` vs. raw literals):**
   - `lib/common/crowd_tokens.dart` (452 L): Defines Warm Sand (`#EFE9D3`), Charcoal (`#161513`), Terracotta (`#C4472F`), Sage (`#4C875A`), Amber (`#C06F1E`). Defines 6 redundant identical tokens (`optionBeta`, `tileFollow`, `tileWebsite`, `tileAudio`, `tileFeedback`, `tileSettings` all equal `optionCard`, `:135-145, 168-180`), and `dark.heroBg` (`#1D1B18`) barely separates from `dark.bg` (`#161513`).
   - `lib/common/app_colors.dart` (90 L): Legacy light-only palette still wired into `lib/app/app.dart:60-321` and `_SignalMeter` (`lib/features/visualizer/visualizer_screen.dart:5769-5824`).
   - Hardcoded semantic & overlay colors: `setup_screen.dart:207, 946-952` (`_gold`, `_signalGreen`, `good`, `poor`), `visualizer_screen.dart:5684-5687` & `5769-5790` (three different traffic-light sets across Setup, `_ClientSignalBadge`, and `_SignalMeter`), `qr_scanner_screen.dart:159-288`, `audio_status_banner.dart`, and `#0F7C85` hardcoded inside `AudioStatusBanner` & `_GuestPhaseOverlay`.
2. **Typography & dead font bloat:**
   - `crowd_tokens.dart:270` states *"Geist, weights 500 and 600 only"*, contradicted by `wordmark` (`w700`, `:281`), `sectionHeader` (`w700`, `:303`), `app.dart:98-139` (`w700`/`w800`), and `EffectCard`/`SetupScreen` (`w700`).
   - Ad-hoc font sizes bypass tokens (`12.5`, `13.5`, `14`, `16`, `22` in `home_pages.dart`, `setup_cards.dart`, `setup_screen.dart`).
   - `pubspec.yaml:123-128` + `assets/fonts/Oswald-VF.ttf` (172 KB) and `Roboto-VF.ttf` (488 KB) bundle **660 KB of unused fonts** (0 callers in `lib/`).
   - `JetBrains Mono` (specified in `assets/Crowd Brand Kit.html`) is not yet bundled in `pubspec.yaml`.
3. **Icons, shadows & mark governance:**
   - `Icons.arrow_back_rounded` is used across Home/Setup/Join, except `qr_scanner_screen.dart:158` uses `Icons.arrow_back_ios_new_rounded`.
   - `assets/Crowd Brand Foundations.html:79` says wordmark-only (*"Brez simbola"*), while the app uses `crowd_mark` (`assets/icons/crowd_mark_1024.png`, `CrowdMarkPainter`).

---

## 2. Desired Final Behavior & Visual Appearance

1. **Unified "Warm Signal" Token Palette (`CrowdTokens` — Light & Dark):**
   - **Canvases & Ink:**
     - Light: `bg` `#EFE9D3` (Warm Sand), `surface` `#FBF7EC` (Warm Paper), `optionCard` `#E0D8BE` (Muted Sand), `heroBg` `#161B1A` (Deep Teal-Ink), `text` `#161B1A`, `textMuted` `#5F635E`.
     - Dark: `bg` `#161513` (Warm Charcoal), `surface` `#211F1C` (Raised Charcoal), `optionCard` `#2B2824`, `heroBg` `#1E2120` (distinct lift above `#161513`), `text` `#EFE9D3`, `textMuted` `#A39D91`.
   - **Brand & Action Roles:**
     - **Deep Teal (`brandTeal`):** `#0F7C85` (light) / `#2399A3` (dark) — brand identity, connection, Nearby/Join actions (`actionJoin` replacing disconnected sage/cyan splits; idle state `#3B5F62` so cream text stays ≥5.5:1), technology badges.
     - **Terracotta (`actionStart`):** `#C4472F` — primary Start CTA, live pulse accents, highlights.
     - **Warm Amber (`actionQr`):** `#C06F1E` — QR scan card, invite highlights.
   - **Unified Semantic Status Tokens (1 source of truth across Setup, Home, Visualizer):**
     - `statusOk`: `#2E8555` (light) / `#49B075` (dark)
     - `statusWarn`: `#C88A24` (light) / `#E3B341` (dark)
     - `statusError`: `#B84239` (light) / `#E07A64` (dark)
2. **Typography Consolidation (`Geist` + `JetBrains Mono` in APK; `Archivo Black` Web & Decks Only):**
   - Bundle `JetBrains Mono` (`400`/`500`) in `pubspec.yaml` for 6-char Event Codes (`A0IG7J`), live peer counters, and technical status tags (`10–13 px`, `+0.10em` tracking).
   - Standardize `Geist` (`400`/`500`/`600`/`700`) across all mobile UI text using strict `CrowdTokens` text styles (retiring ad-hoc `12.5`/`13.5`/`14`/`16`/`22` literals).
   - **Mobile Wordmark Rule (Locked):** Keep `Geist w700` inside the Flutter APK with distinctive optical wordmark styling (`Crowd.` vs `crowd_mark`) — do **not** bundle an extra APK font just for the logo. Reserve `Archivo Black` strictly for `crowdapp.live` web headlines and presentation decks.
   - Verify zero remaining references in code/assets/tests before removing unused `Oswald-VF.ttf` and `Roboto-VF.ttf` (~660 KB saving).
3. **Spacing, Radii, Shadows, Borders & Icons:**
   - Strict 8 pt spacing grid (`s4`, `s8`, `s12`, `s16`, `s24`, `s32`).
   - Radii: `r8` (chips, swatches, inputs), `r12` (all cards, tiles, and bottom-bar buttons), `r16` (sheets).
   - Elevation: matte flat cards with warm ink-tinted hairline borders (`ink.withValues(alpha: 0.10)` light / `cream.withValues(alpha: 0.08)` dark) and zero muddy black drop shadows.
   - Icons: `Icons.*_rounded` exclusively (`Icons.arrow_back_rounded` everywhere).
   - Mark governance: `Crowd.` wordmark for headers/navigation; `crowd_mark` symbol for launcher icon, splash, favicon, QR inlay, and About emblem.

---

## 3. Rules We Must Not Violate (Invariants)

- Zero generic neon-purple/magenta gradients (`test/common/app_colors_test.dart` anti-slop invariant stays enforced).
- Never use pure `#000000` as a UI canvas (reserved exclusively for full-screen Visualizer blackout/backdrop).
- Text contrast must clear WCAG AA (`>= 4.5:1` for normal body/meta text; `>= 3.0:1` for large titles/icons on colored action tiles).
- Do not mix `AppColors` and `CrowdTokens` on any screen; keep `AppColors` intact/deprecated until **all** callers and tests are safely migrated before deleting it.

---

## 4. Android & iOS Impact (D2 Check)

- **Android:** `pubspec.yaml` font bundle and `CrowdTokens` are pure Flutter; `flutter_native_splash` updates `values-night` dark splash to `#161513` (preserving `android_12` 69%-safe `crowd_mark_android12_1024.png`).
- **iOS:** Identical Flutter tokens and font registration; dark splash update applies cleanly to `LaunchScreen.storyboard` when built on Xcode, with zero platform-channel dependencies.

---

## 5. Acceptance Criteria & Testing Method

- **Criteria:**
  1. Zero direct `AppColors` imports in `lib/features/` (only `CrowdTokens.of(context)`).
  2. Zero hardcoded traffic-light hexes (`0xFF3BA55C`, `0xFF4CAF50`, etc.) in `setup_screen.dart` or `visualizer_screen.dart`.
  3. `Oswald-VF.ttf` & `Roboto-VF.ttf` removed from `pubspec.yaml` and `assets/fonts/`; `JetBrains Mono` active on Event Code & status pills.
  4. All light/dark contrast assertions pass in unit tests.
- **Testing:** `flutter analyze --no-pub` (0 issues), updated `test/common/app_colors_test.dart` & `test/common/crowd_tokens_test.dart`, and physical device screenshot review in both Light and Dark mode.

---

## 6. Explicitly Out of Scope

- Rebuilding `landing/` or `webapp/` CSS/components (Stage 5).
- Modifying visualizer light-show effect palettes (`models.dart` `paletteColors`, handled in MS-05 / Stage 3).
- Refactoring `CrowdSubpage` vs `JoinScaffold` layouts (MS-02).
