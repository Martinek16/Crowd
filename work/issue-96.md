# Issue 96 — Remove First-Launch 3-Screen Onboarding Carousel

_Renumbered from issue-92 on 2026-12-10 (consolidation): issue-92 is the v152 config levers. Commit messages before the rename still say issue-92._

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

## Follow-up (2026-12-09, owner decision): safety notes move to the show intro
Removing the carousel also removed the only solo/host flashing-lights notice and the
mic privacy line (guests still get `eventFlashWarning` on `EventInfoScreen`). Owner chose:
keep the zero-screen cold start, move both notes into `VisualizerIntroOverlay`.
- `lib/features/visualizer/visualizer_intro_overlay.dart`: adds a flash notice row (all
  roles) and a mic note row (host/solo only — guests do not capture audio). For host/solo
  the show and mic are already held until this overlay is tapped away
  (`_sessionStartHeldForIntro`), so both are read before the first flash and the first OS
  mic prompt. Still one tap, non-blocking.
- ARB keys renamed, copy unchanged in all 9 locales: `onboardingPhotoAck` -> `introFlashNotice`,
  `onboardingSlide3Tagline` -> `introMicNote`.
- New `test/features/visualizer/visualizer_intro_overlay_test.dart`: notes present per role in
  every locale, one-tap dismiss, no overflow at 2.0x text on 320x568.
- Shown once per role (existing `visualizer_intro_*_shown` prefs); devices that already saw the
  old intro will not see the notes again — acceptable, they saw the issue-89 carousel.
- Unused `onboarding*` ARB keys stay for now (owner direction above); clean up before the
  public release. The show-hold gate itself (`_sessionStartHeldForIntro`) is not covered by a
  widget test — VisualizerScreen is too heavy to pump here; QA verified it by reading.
- `docs/UI_INVENTORY.md` updated (OnboardingSheet removed, intro overlay row).
