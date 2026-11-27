# Issue-77 — MS-03: Solo Mode, Manual 6-Char Code & Web Join Link

**Branch:** `feat/ms-03-solo-and-join`  
**Spec:** [`docs/design-blueprint/stage-1/ms-03-solo-and-manual-code.md`](../docs/design-blueprint/stage-1/ms-03-solo-and-manual-code.md)

## Summary of Changes
1. **Just-In-Time Permissions & Streamlined 2-Slide Onboarding:**
   - Collapsed `OnboardingSheet` to 2 focused slides (value proposition + mandatory photosensitivity ack and optional/skippable mic request).
   - Removed unprompted `PermissionsService.ensureNanBle()` from `HomeScreen.initState` and resume loops; Nearby/BLE is probed silently via `hasNanBle` and requested only when the user enables Share with Crowd or taps Nearby / Enter Code.
   - Added honest permanent-denial dialogs (`CrowdConfirm` + `Open Settings`) for Camera and Nearby/BLE via testable overrides in `PermissionsService`.
2. **Explicit Solo Mode vs. Share with Crowd (`SetupScreen`):**
   - Added a 2-segment `Solo` / `Share with Crowd` control defaulting to `Solo` on fresh installs (`setup_share_with_crowd` persisted).
   - In `Solo` mode: 0 `ensureNanBle()` / `startHosting()` calls, single mic prompt on Start, launches `VisualizerRole.solo`.
   - In `Share with Crowd` mode: requests `ensureNanBle()`, starts hosting, reveals live `ShowCard` + Invite QR/code bar.
3. **Manual 6-Char Code Entry, Deep Links & `GroupModeScreen` Retirement:**
   - Added pure-Dart `join_code.dart` (`joinCodeAlphabet`, `joinCodeRegex`, `normalizeJoinCode`, `isValidJoinCode`, `parseCrowdJoinUri`, `isCrowdJoinPath`).
   - Added `EnterCodeSheet` + `CodeTile` on Home's primary row and in `NearbyPage` bottom bar.
   - Wired `bleHotspotJoinPending` SnackBar into `EventInfoScreen` and removed dead `group_mode_screen.dart`.
   - Added Android App Links `<intent-filter android:autoVerify="true">` (`https://crowdapp.live/join`) and cold/warm deep-link handling in `CrowdApp`.
4. **Force-Update Store Launch & Battery Prompt Removal:**
   - Updated `StartupCoordinator.showForceUpdateDialog` to open Play Store (`market://` with `https://` fallback) / iOS store URL without dismissing while update is required.
   - Removed `BatteryOptimizationPrompt` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` from `AndroidManifest.xml`, and cleaned 9 locale ARB files.
