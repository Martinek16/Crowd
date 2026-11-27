# MS-02 — `CrowdSubpage`, Themes & Shared Components

> **Status:** `FINAL APPROVED (2026-11-26) — Ready for Scoped Stage 2 Execution (No Code Edits Yet)`  
> **Stage & Domain:** Stage 2 · Mobile Experience

---

## 1. Current State & Exact Code Locations (Facts)

1. **Split `ThemeData` vs. `CrowdTokens`:** `lib/app/app.dart:60-322` forces `ThemeData.light` on legacy `AppColors` even when `darkModeProvider == true`. Default `TextTheme`, `SwitchTheme`, `InputDecorationTheme`, and unstyled Material dialogs stay dark-ink-on-light. `flutter_native_splash` (`pubspec.yaml:68-94`) renders light `#EFE9D3` even in dark OS theme.
2. **Two competing secondary shells:** `CrowdSubpage` (`lib/features/home/widgets/home_pages.dart`) vs. `JoinScaffold` (`lib/features/group_mode/join_shell.dart`, dark top slab + rounded sheet, used by `EventInfoScreen` & `InvalidQrScreen`). `EventInfoScreen` duplicates room name & member count in both the slab and `ShowCard` (`event_info_screen.dart:364-404`).
3. **Inconsistent buttons, radii & feedback:**
   - 4 separate primary button widgets (`SubpageButton`, `JoinButton`, `CrowdConfirm._Button`, raw `FilledButton`).
   - `_InviteButton` uses `CrowdTokens.r8` (`setup_screen.dart:1422`) beside `SubpageButton` using `CrowdTokens.r12` (`home_pages.dart:689`).
   - `Home` tiles (`home_tiles.dart:19-20`) have no visual press state; `Settings` `_SettingRow` (`home_pages.dart:1014`) uses `GestureDetector` (no ripple/highlight) unlike `Setup` `_SettingRow` (`setup_screen.dart:1814`).
   - `appRoute` (`lib/app/app_router.dart:21-25`) ignores `CrowdTokens.medium`/`pageOut` and drops `from:` rect metadata; `OnboardingSheet` fade (`onboarding_sheet.dart:54-56`) ignores `disableAnimationsOf(context)`.
4. **Dark-mode contrast & scan bugs:**
   - Invite QR sheet (`setup_screen.dart:1346-1348`) draws cream modules on `#211F1C` charcoal in dark mode (inverted QR scan risk, whereas `_shareQrCode` at `:1202-1204` intentionally forces dark-on-light).
   - Celebration Start button (`setup_screen.dart:1108-1109`) puts cream `t.text` on `#D4A017` gold (~1.9:1 contrast).
   - `QRScannerScreen` (`qr_scanner_screen.dart:134-288`) hardcodes `CrowdTokens.light.error` and black.
5. **Visualizer overlay fragmentation & lifecycle bugs:**
   - Three visual languages inside `VisualizerScreen` (`CrowdTokens` in `VisualizerIntroOverlay`, `AppColors` in `_SignalMeter`, raw `#060606`/`Colors.white*`/Material colors in `AudioStatusBanner`, `HoldToExitIndicator`, `MicrophonePermissionView`, `_GuestPhaseOverlay`, badges).
   - First-run `_sessionStartHeldForIntro` is read at `visualizer_screen.dart:1076, 1109` before being computed at `:1246-1250` (starts audio & LIVE announcements twice).
   - Alternate exit buttons (`microphone_permission_view.dart:73`, `visualizer_screen.dart:5948`) pop without calling `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` (`dispose()` at `:2849` omits it).
   - `VisualizerScreen.dispose()` calls `FlutterDisplayMode.setLowRefreshRate()` (`:2860`), throttling the whole app after the first show.
   - `AppLifecycleState.inactive` tears down audio/UDP/logging identically to `paused` (`:2541-2542`).
   - `_GuestPhaseOverlay` hides Exit during waiting (`phase=0`) and paused (`phase=3`) when `holdingEffect == 1` (`:6021`).
   - `AudioPage` exposes Android-only latency calibration on iOS (`home_pages.dart:1619-1685`), failing into generic error.
6. **Dead UI code:** `StartupScreen` (`startup_screen.dart:218-394`), `CrowdSegmented` (`show_card.dart:231-297`), `SubpageRow`/`SubpageItem` (`home_pages.dart:395-610`), `appInputDecoration` (`app_input_decoration.dart`).

---

## 2. Desired Final Behavior & Visual Appearance

1. **Real Light & Dark `ThemeData` (`app.dart`):** Build both `ThemeData.light` and `ThemeData.dark` directly from `CrowdTokens.light` and `CrowdTokens.dark` (Warm Signal). Configure dark OS splash `#161513` in `flutter_native_splash`.
2. **One Secondary Shell (`CrowdSubpage`):** Migrate `EventInfoScreen` and `InvalidQrScreen` onto `CrowdSubpage` (retiring `JoinScaffold`). Present room identity once in a single crisp card; convert `NearbyPage` (`nearby_page.dart`) from a static snapshot to a live `groupControllerProvider` stream with an empty state if rooms vanish.
3. **Unified Components & Motion:**
   - Replace 4 primary buttons with one **`CrowdButton`** (`primary` Terracotta, `connect` Teal, `quiet` Surface, `destructive` Outlined; fixed `52 dp` height, `r12` radius, non-jumping spinner). Unify `_InviteButton` to `r12`.
   - Add consistent `0.97` tactile press scale + light haptic on `CrowdTile`, `ShowCard`, and `_SettingRow`.
   - Wire `CrowdTokens.medium`/`pageOut` into `appRoute` and guard `OnboardingSheet` transitions with `disableAnimationsOf(context)`.
   - Always render QR codes dark-on-light (`#161513` on `#FBF7EC`) inside a padded `r12` light card even in dark mode; use dark ink `#161513` on Celebration gold.
4. **Unified `VisualizerScreen` Overlays & Clean Lifecycle:**
   - Create one `VisualizerOverlayTheme` (translucent `#161513` surface, subtle `r12` card, `Geist`, Warm Signal status tokens) shared across `AudioStatusBanner`, `HoldToExitIndicator`, `MicrophonePermissionView`, Connection-Lost Overlay, `_GuestPhaseOverlay`, and signal/count badges; merge the two duplicate mic-denied screens into one clean view.
   - Always show a clear Exit action on `_GuestPhaseOverlay` (waiting, paused, and ended).
   - Fix `_sessionStartHeldForIntro` evaluation order; restore `edgeToEdge` in `VisualizerScreen.dispose()`; switch `setLowRefreshRate()` to `DisplayMode.auto` (Android); ignore transient `AppLifecycleState.inactive` (teardown only on `paused`/`hidden` or after short debounce); hide Android-only calibration on iOS in `AudioPage` (matching `OnboardingSheet`).
   - Cleanly remove dead UI classes (`StartupScreen` widget, `JoinScaffold`, `CrowdSegmented`, `SubpageRow`/`SubpageItem`, `appInputDecoration`).

---

## 3. Rules We Must Not Violate (Invariants)

- Do **not** alter `AudioAnalyzer`, `SwapEffect`, or audio/network protocols inside `VisualizerScreen` in this task.
- Always guarantee `WakelockPlus.disable()`, `TorchService.off()`, and `ScreenBrightness().resetApplicationScreenBrightness()` on every exit path and `dispose()`.
- `CrowdTokens` remains the single theme source; zero raw Material blue/purple/grey defaults leaking into dialogs or sheets.

---

## 4. Android & iOS Impact (D2 Check)

- **Android:** `DisplayMode.auto` preserves 90/120 Hz after Visualizer exit; `edgeToEdge` restoration prevents trapped immersive bars; dark splash updates `values-night`.
- **iOS:** Real `ThemeData.dark` fixes native alert/sheet text in dark mode; `AudioPage` cleanly hides Android-only calibration (removing guaranteed `MissingPluginException`); `DeviceStateChannel.muteForVisualizer/unmuteForVisualizer` catches `MissingPluginException` alongside `PlatformException` so iOS stops crash-spamming on every Visualizer entry/exit; `CrowdSubpage` + `CrowdButton` have zero platform-specific coupling.

---

## 5. Acceptance Criteria & Testing Method

- **Criteria:**
  1. `JoinScaffold`, `StartupScreen` widget, `CrowdSegmented`, `SubpageRow`, `appInputDecoration` removed with 0 broken imports.
  2. Light and Dark `ThemeData` both derive from `CrowdTokens`; Invite QR renders dark-on-light (`luminance >= 0.7` background) in dark mode.
  3. First-run intro invokes `_startAudio()` and `_announceLiveOnEntry()` exactly once.
  4. Exiting from `MicrophonePermissionView` or `_GuestPhaseOverlay` restores `SystemUiMode.edgeToEdge`; `dispose()` never calls `setLowRefreshRate()`.
  5. `_GuestPhaseOverlay` exposes Exit in waiting, paused, and ended states.
- **Testing:** `flutter analyze --no-pub` (0 issues); widget tests covering dark/light themes, Invite QR card contrast, `EventInfoScreen` unified `CrowdSubpage` layout, `_GuestPhaseOverlay` Exit across all 3 phases, `AudioPage` platform gating, and Visualizer lifecycle mocks; physical Android verification for refresh rate & cold-start dark splash.

---

## 6. Explicitly Out of Scope

- Solo mode, manual 6-character code flow, and `BatteryOptimizationPrompt` removal (`MS-03`).
- Responsive breakpoint & 2.0× text-scale layout fixes (MS-04).
- Effect previews & Custom palette fixes (MS-05).
- Visual effect rendering & `MusicalConductor` (Stage 3).
