# Issue 75 — MS-01 Warm Signal Design Tokens & Font Cleanup

## Context & Problem
Per approved Stage 1 mini-spec `docs/design-blueprint/stage-1/ms-01-warm-signal-tokens.md`:
1. `CrowdTokens` lacked the Warm Signal Deep Teal brand anchor (`#0F7C85` / `#2399A3`), unified status tokens (`statusOk` / `statusWarn` / `statusError`), raised Warm Paper surface (`#FBF7EC`), and lifted dark `heroBg` (`#1E2120`), while storing 6 duplicate color fields equal to `optionCard`.
2. `pubspec.yaml` and `assets/fonts/` shipped `Oswald-VF.ttf` (`172,088 B`) and `Roboto-VF.ttf` (`488,584 B`) with zero active callers, while `JetBrainsMono` (for 6-char Event Codes and technical counters) was not bundled. Per Founder decision, the mobile APK stays on `Geist w700` for the `Crowd.` wordmark (`Archivo Black` web/presentations only).
3. Feature screens (`visualizer_screen.dart`, `setup_screen.dart`, `qr_scanner_screen.dart`) contained an `AppColors` import, three clashing traffic-light hex palettes, and `Icons.arrow_back_ios_new_rounded`.

## Changes
- **Fonts & `pubspec.yaml` & `lib/main.dart`:** Removed `Oswald-VF.ttf` and `Roboto-VF.ttf` (`-660,672 B`), added SIL OFL `assets/fonts/JetBrainsMono-VF.ttf` (`187,208 B`) — **net saving `473,464` bytes (~462 KiB)** — registered `JetBrainsMono` in `pubspec.yaml`, and updated `_bundledFonts` in `lib/main.dart` `LicenseRegistry` (`Geist` + `JetBrainsMono`).
- **`lib/common/crowd_tokens.dart`:** Added `brandTeal`, `statusOk`, `statusWarn`, `statusError`, `hairline`, `monoFamily`/`monoCode`/`monoTag` (`JetBrainsMono`), updated Light/Dark Warm Signal hex values (`nearbyIdle` `#3B5F62` at >=5.5:1 contrast, `#161B1A` light Deep Teal-Ink, `#1E2120` dark heroBg), and replaced the 6 redundant fields (`optionBeta`, `tile*`) with getters delegating to `optionCard`.
- **`lib/common/app_colors.dart`:** Kept as a temporary legacy shim for `lib/app/app.dart` & `lib/common/app_input_decoration.dart` (to be retired in MS-02) with constants harmonized to Warm Signal (`#0F7C85` `switchActive`, `#FBF7EC` `surfaceAlt`, `#161B1A` `textPrimary`, `#2E8555`/`#C88A24`/`#B84239` status).
- **`lib/features/visualizer/visualizer_screen.dart`:** Removed `app_colors.dart` import (`0` `AppColors` imports remaining in `lib/features/`); migrated `_HostCountBadge`, `_ClientSignalBadge`, and `_SignalMeter` onto `CrowdTokens.dark` (`brandTeal`, `statusOk`, `statusWarn`, `statusError`, `monoTag`, `r16`).
- **`lib/features/settings/setup_screen.dart`:** Removed `_signalGreen` & raw yellow/red hexes; `_tierFace` now reads `CrowdTokens.of(context)` (`statusOk` / `statusWarn` / `statusError`); `_eventCode` renders with `CrowdTokens.monoCode`; `_eventColors` first swatch references `CrowdTokens.light.brandTeal`.
- **`lib/features/group_mode/qr_scanner_screen.dart`:** Switched back button from `Icons.arrow_back_ios_new_rounded` to `Icons.arrow_back_rounded`.
- **Tests:** Added `test/common/crowd_tokens_test.dart` (palette hexes, WCAG AA/AAA contrast, pure-black/purple bans, typography, `copyWith`/`lerp`) and updated `test/common/app_colors_test.dart`.

## Verification
- Verified with `python .claude/hooks/verify.py`, affected Flutter test suites, and independent `qa-specialist` / `brand-ui-designer` review.
