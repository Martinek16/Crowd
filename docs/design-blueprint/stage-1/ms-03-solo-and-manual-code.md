# MS-03 — Solo Mode, Manual 6-Char Code & Web Join Link

> **Status:** `FINAL APPROVED (2026-11-26) — Ready for Scoped Stage 2 Execution (No Code Edits Yet)`  
> **Stage & Domain:** Stage 2/4 Bridge · Mobile Experience (UX Flow Lock & Battery Prompt Removal in Stage 2; Transport/Security Hardening in Stage 4)

---

## 1. Current State & Exact Code Locations (Facts)

1. **First-launch permission bombardment:**
   - `HomeScreen.initState` (`lib/features/home/home_screen.dart:79-105`) chains: Force-Update sheet → `OnboardingSheet` (`lib/features/startup/onboarding_sheet.dart:70-116`, 3–4 slides + mic prompt) → `_DemoPromptSheet` (`home_screen.dart:342-383`) → **unprompted `PermissionsService.ensureNanBle()` directly on Home** (`home_screen.dart:103`), popping Android Nearby Wi-Fi/BLE/Location dialogs before the user has even touched Group Mode!
2. **Solo mode is hidden/unreachable:**
   - `SetupScreen.initState` (`lib/features/settings/setup_screen.dart:271`) unconditionally runs `_startHosting()` (`:391-403`), which sets `groupEnabled = true`, `role = VisualizerRole.host`, calls `ensureNanBle()`, and starts UDP/NAN/BLE hosting immediately. `_start()` (`:435-438`) reads `appState.groupEnabled`, so **every user starts as a group host**, never `VisualizerRole.solo`.
3. **Broken manual 6-character code join:**
   - Host UI shares and copies a 6-character `_eventCode` and `https://crowdapp.live/join/$_eventCode` (`setup_screen.dart:1223, 1365-1383`).
   - `GroupModeScreen` (`lib/features/group_mode/group_mode_screen.dart:49, 312-349`) is the **only** screen with a code/search input (`_searchField`) and the **only** listener for `repo.bleHotspotJoinPending` (`:83-96`), **but it is completely unreachable dead code** (Home navigates directly to `EventInfoScreen` for 1 room or `NearbyPage` for 2+ rooms, `home_screen.dart:265-274`). Guests have nowhere to type a 6-character code.
4. **No App Links / Universal Links:**
   - `AndroidManifest.xml:93-96` only declares `MAIN`/`LAUNCHER` (`intent-filter`). `ios/Runner/Info.plist` and `Runner.entitlements` declare no `CFBundleURLTypes` or `associated-domains`. Tapping `https://crowdapp.live/join/{CODE}` opens a browser instead of Crowd.
5. **Broken Force-Update & silent permission failures:**
   - `showForceUpdateDialog` (`startup_screen.dart:131`) `"I updated, continue"` simply runs `Navigator.pop(ctx)` without opening Play Store/App Store, and `HomeScreen.initState` hits `return;` (`:85`), leaving onboarding, discovery, and permissions uninitialized.
   - On `HomeScreen`, temporary camera denial (`:285-292`) does nothing silently; permanent Nearby/BLE denial (`:259-264`) never offers `openAppSettings()`.

---

## 2. Desired Final Behavior & Visual Appearance

1. **Streamlined First Launch (Max 2 Steps, Just-In-Time Permissions):**
   - `OnboardingSheet` collapses to 2 focused slides:
     - Slide 1: Value proposition (*"Turn every phone in the room into one light show"*).
     - Slide 2: Mandatory photosensitivity acknowledgement + **Microphone permission** (optional/skippable with clear explanation).
   - **Remove `PermissionsService.ensureNanBle()` from `HomeScreen.initState`.** Nearby/Bluetooth/Location permissions are requested **only** when the user enables `"Share with Crowd"` or taps `Nearby` / `Enter Code`.
2. **Explicit Solo Mode vs. Share with Crowd (`SetupScreen` + `VisualizerScreen`):**
   - `SetupScreen` presents a clear segmented/toggle control: **`Solo`** (default on fresh install, or remembers last explicit choice) vs. **`Share with Crowd`** (Teal accent when ON).
   - When **`Solo`** is selected:
     - Zero calls to `_startHosting()` or `ensureNanBle()`.
     - Tapping `Start` requests **only Microphone permission** and launches `VisualizerScreen(role: VisualizerRole.solo)` immediately.
     - Optional subtle `"Invite / Go Live"` action on Setup or Visualizer upgrades a session into Group Host on demand (triggering Nearby/BLE permissions only then).
   - When **`Share with Crowd`** is toggled ON:
     - Requests `ensureNanBle()`, starts hosting, reveals `ShowCard` (name, Public/Private, `_SignalBadge`, live peer count) and `_InviteButton` (QR + 6-char `JetBrains Mono` code + share link).
3. **Manual 6-Character Code Entry & `crowdapp.live/join/{CODE}` Deep Link:**
   - Add a clean **`Enter Code`** action (accessible right next to/below `Nearby` & `Scan QR` on Home or via a compact Join Bar / `NearbyPage` header) opening a focused `EnterCodeSheet` / `CrowdSubpage`:
     - Uppercase `JetBrains Mono` 6-character input field (`A-Z`, `2-9`, matching `SetupScreen`'s 31-char alphabet excluding `0/O/1/I/L`), auto-trimmed, real-time filter on discovered rooms + direct `"Join"` CTA submitting `directCode` to `EventInfoScreen`.
     - Wire `repo.bleHotspotJoinPending` snackbar feedback into `EventInfoScreen` (since `GroupModeScreen` is retired).
   - Add Android App Link `<intent-filter android:autoVerify="true">` for `https://crowdapp.live/join/` in `AndroidManifest.xml` + shared Dart link parser (`parseCrowdJoinUri(Uri) -> String? code`) routing directly to `EventInfoScreen(directCode: code)`.
4. **Working Force-Update & Honest Permission Prompts:**
   - `showForceUpdateDialog` opens the Play Store (`market://details?id=com.crowd.lightshow` / `https://play.google.com/store/apps/details?id=com.crowd.lightshow`) or App Store URL via `url_launcher` and **does not pop** while `isUpdateRequired` remains true.
   - Camera / Nearby permanent denials open a clear `CrowdConfirm` sheet explaining *why* the permission is needed with an `"Open Settings"` button.
5. **Remove `BatteryOptimizationPrompt` & Restricted Permission in Stage 2 (Locked):**
   - Remove `BatteryOptimizationPrompt` (`lib/features/visualizer/battery_optimization_prompt.dart`, its `VisualizerScreen` call site, and related dead prefs/l10n if unused) plus `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` from `AndroidManifest.xml:42`.
   - *Safety rationale:* `AudioCaptureService` (`FOREGROUND_SERVICE_MICROPHONE`) and `WakelockPlus.enable()` already sustain active shows; avoiding the Play-restricted exemption prompt simplifies first-show UX immediately. Only add passive contextual help later if field testing reveals OEM background kills.

---

## 3. Rules We Must Not Violate (Invariants)

- **Just-In-Time Permissions:** Never request Nearby, Bluetooth, Location, or Camera permissions on cold launch or Solo start.
- Preserve existing `GroupRepository` join handshake (`[0, 6000, 15000]` ms retries, 30 s timeout, `roomId` verification, `JoinRateLimiter` 5/60s).
- Never weaken or hide the `eventFlashWarning` notice on `EventInfoScreen`.
- Deep-link parser must strictly sanitize/validate codes (`^[A-HJ-NP-Z2-9]{6}$`) before attempting network joins.

---

## 4. Android & iOS Impact (D2 Check)

- **Android:** Adds `<intent-filter android:autoVerify="true">` to `MainActivity` in `AndroidManifest.xml` (requires `/.well-known/assetlinks.json` on `crowdapp.live` in Stage 5). Just-In-Time `ensureNanBle()` works with existing `PermissionsService` + `RadioCircuitBreaker`.
- **iOS:** Shared Dart `parseCrowdJoinUri()` and `EnterCodeSheet` work identically on iOS without platform channels; `url_launcher` Force-Update switches by `Platform.isIOS ? appStoreUrl : playStoreUrl`; `Info.plist` / `Runner.entitlements` `associated-domains` (`applinks:crowdapp.live`) queued cleanly for Stage 6 Xcode parity.

---

## 5. Acceptance Criteria & Testing Method

- **Criteria:**
  1. Fresh install → Onboarding (2 slides) → Home → Tap Start (Solo) triggers **0** calls to `ensureNanBle()` or `startHosting()`, and launches `VisualizerRole.solo`.
  2. Toggling `"Share with Crowd"` ON triggers `ensureNanBle()` and `startHosting()`, exposing QR + 6-char code.
  3. Typing a valid 6-char code in `EnterCodeSheet` or opening `https://crowdapp.live/join/ABC234` navigates directly to `EventInfoScreen(directCode: 'ABC234')` and rejects malformed codes inline.
  4. Force-Update dialog launches store URL and cannot be dismissed to reach an uninitialized Home screen.
  5. `BatteryOptimizationPrompt` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` are removed with 0 broken references and active shows continue running cleanly via `AudioCaptureService` FGS + `WakelockPlus`.
- **Testing:** Widget & unit tests for Solo vs. Host flow (mocked `PermissionsService` + `GroupController` call counts), `parseCrowdJoinUri()` edge cases, 6-char code validation, `EnterCodeSheet` UX, `BatteryOptimizationPrompt` removal check, and Force-Update blocking; physical Android test verifying `adb shell am start -a android.intent.action.VIEW -d "https://crowdapp.live/join/ABC234"` + 2-phone code join.

---

## 6. Explicitly Out of Scope

- Replacing `_DemoPromptSheet` consent logic / GDPR deletion (Stage 4).
- Hosting `crowdapp.live/join/{CODE}` HTML + `assetlinks.json` (Stage 5).
- Fixing underlying NAN-only code-join transport discovery (Stage 4 networking reliability).
