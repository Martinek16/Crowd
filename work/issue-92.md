# Issue 92 — Remove First-Launch 3-Screen Onboarding Carousel

Branch: `feat/remove-first-launch-onboarding`
Base: `main` (`f017cf0`)
Date: 2026-12-06

## Problem
The 3-slide first-launch `OnboardingSheet` carousel added friction before `HomeScreen` and felt generic compared to Crowd's immediate auto-utility philosophy (`Start the Show` + `Find shows nearby` + `QR` on `HomeScreen` are self-explanatory).

## Change
- Removed `lib/features/startup/onboarding_sheet.dart` and `StartupCoordinator.maybeShowOnboarding` (`lib/features/startup/startup_screen.dart`).
- Updated `HomeScreen.initState` (`lib/features/home/home_screen.dart`) with strict `if (!mounted) return;` guards across `await` boundaries so cold launch #1 opens `HomeScreen` directly with zero blocking screens while deferring the beta opt-in prompt to launch #2+. (Note: `onboarding*` ARB keys are intentionally kept until pre-release decision per owner direction.)
- Updated test suites (`test/features/startup/startup_coordinator_test.dart`, `test/common/device_compatibility_test.dart`, `test/features/group_mode/ms02_subpage_and_parity_test.dart`, `test/features/group_mode/ms03_solo_and_join_test.dart`).

## Verification
- `python .claude/hooks/verify.py`: `PASS` (`flutter analyze --no-pub` 0 issues + owning suites green).
- `qa-specialist` review: `PASS`.
