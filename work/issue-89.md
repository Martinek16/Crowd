# Issue 89 — Comprehensive UI/UX Polish, 9-Locale L10n Fixes, Device Locale List Resolution & 3-Screen Frictionless Onboarding

Branch: `fix/ui-remove-enter-code-and-solo-bar`
Date: 2026-12-06

## Scope
1. **Automatic Device Language Detection (`lib/app/app.dart`):**
   - Switch `localeResolutionCallback` to `localeListResolutionCallback` so Crowd inspects the user's entire OS preferred locale list and matches any supported locale in priority order before falling back to `'en'`.
2. **Modern, Fast, Frictionless Onboarding (3 screens, 100% JIT permissions, zero modal stacking):**
   - Redesign `lib/features/startup/onboarding_sheet.dart` into 3 concise Warm Signal screens (beat-reactive value prop, offline crowd sync, mic privacy + non-blocking photosensitivity notice).
   - Remove blocking checkbox gate and cold OS microphone prompt from onboarding (permissions stay 100% Just-In-Time on Start/Scan/Nearby).
   - Add Skip CTA on slides 0–1, full bidirectional swipe, reduced-motion instant transitions, and height-adaptive Warm Signal matte painters.
   - Defer `_maybeShowBetaPrompt` in `lib/features/home/home_screen.dart` until launch #2 (`wasOnboarded == true`) and persist `demo_prompt_done` only after the sheet closes.
3. **Cross-Screen UI, Contrast, Touch Target & Functional Audit Fixes:**
   - Dark-mode WCAG AA contrast on `CrowdConfirm` destructive actions and `_MisbuildBanner`.
   - Dynamic height scaling in `CrowdButton` and `SetupScreen._bottomBar` for 2.0x text scale.
   - Remove dead `CodeTile` from `home_tiles.dart` while adding a secondary Enter Code path inside `QRScannerScreen` + dark gradient scrims over live camera video.
   - Standardize `CrowdTokens` matte card surfaces (`t.cardFill` + `t.hairline`), `Icons.*_rounded` icons, sheet padding/spacing, `48dp` minimum touch targets (`CustomColorPickerSheet`, `SubpageExpandable`, `ShowCard.onRename`), `SetupScreen` JIT NAN/BLE hosting (never on cold launch/Home), Invite QR copy/share affordances, `EnterCodeSheet` Warm Signal input styling & cursor preservation, `EventInfoScreen` non-duplicate header, `SettingsPage` responsive label/detail split, and `VisualizerIntroOverlay` / `AudioStatusBanner` semantics & theme alignment.
4. **9-Locale ARB Quality & Parity Fixes (`lib/l10n/app_*.arb`):**
   - Add `onboardingGetStarted`, `settingsBrightnessLabel`, `inviteCodePrefix`; remove orphaned `setupModeSolo`, `setupModeShare`, `setupSoloHint`.
   - Fix Slovenian (`app_sl.arb`) register consistency (*tikanje*), untranslated words, terminology (*šov*, *svetilka*), and tight tile copy.
   - Fix `visHostOffline` singular/plural across all 8 non-English locales, PT-PT/ES-ES/FR-`tu`/HR consistency, and long-string truncation risks in DE/FR/ES.
5. **Verification:**
   - `python .claude/hooks/verify.py`, full widget + compatibility test suites, mandatory `qa-specialist` review, and fresh debug APK emulator screenshots across light & dark modes.
