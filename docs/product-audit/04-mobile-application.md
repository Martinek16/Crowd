# 04 — Mobile Application: Product, UX, Lifecycle & Compatibility Audit

**Audited codebase:** `C:\Crowd\crowd` (`1.7.3+150`, `pubspec.yaml:17`; Dart `^3.10.7`).

---

## 1. End-to-End User Flow Walkthrough & Friction Points

| Step | Code Location | What Actually Happens | Friction / Defects Found |
|---|---|---|---|
| **1. App Startup** | `lib/main.dart:85-235`, `lib/app/app.dart:355` | Locks portrait, sets `edgeToEdge`, initializes `AppInfo`, `DeviceAvatar`, `DeviceParamStore`, `SupabaseService`, `Analytics`, `upsertBetaTester`, mounts `HomeScreen` directly. | `StartupScreen` (`startup_screen.dart:218-329`) is dead code. Force-update dialog (`startup_screen.dart:131`) only calls `Navigator.pop(ctx)` (no store URL) and skips Home onboarding/discovery (`home_screen.dart:85`). |
| **2. First-Launch Gates** | `onboarding_sheet.dart:70-116`, `home_screen.dart:95-103`, `visualizer_screen.dart:1243, 4753` | User hits: (1) 3–4 slide `OnboardingSheet` + mandatory photosensitivity checkbox + Mic prompt → (2) `_DemoPromptSheet` telemetry prompt → (3) unprompted Android Nearby/BLE/Location dialogs → (4) `VisualizerIntroOverlay` → (5) Android `BatteryOptimizationPrompt` + OS Doze dialog. | 4–5 consecutive gates contradict "Open → Enjoy". `PermissionsService` (`permissions_service.dart:29,41,65,68`) checks `status.isDenied` so `Analytics.permissionsRequested` never fires for mic/camera. |
| **3. Home Screen** | `lib/features/home/home_screen.dart` | Collapsible hero + snapping sheet: `Start`, `Nearby` (2/3 width), `Scan QR` (1/3 width), carousel, social links, and `Audio` / `Feedback` / `Settings` pages. | Missing `dart_defines` renders red `_MisbuildBanner` on Home (`home_screen.dart:665-668`). |
| **4. Setup / Host Start** | `lib/features/settings/setup_screen.dart:271, 395-396, 435` | `SetupScreen.initState` **unconditionally calls `_startHosting()`**, forcing `groupEnabled = true`, `role = host`, `ensureNanBle()`, and UDP/NAN/BLE hosting immediately. | **Solo mode is unreachable.** Every user tapping "Start" becomes a network host even if alone. |
| **5. Nearby / QR / Code Join** | `home_screen.dart:265-290`, `group_mode_screen.dart`, `qr_scanner_screen.dart`, `event_info_screen.dart` | 1 room → `EventInfoScreen` auto-connects → `VisualizerScreen(role: client)`. 2+ rooms → `NearbyPage` → `EventInfoScreen`. QR scans `https://crowdapp.live/join/{CODE}`. | **`GroupModeScreen` (only screen with 6-char code input & `bleHotspotJoinPending` listener) is unreachable dead code.** Host shares & copies code, but guests cannot type it. No OS Deep Links / Universal Links exist. Minor bug: `Analytics.groupJoinAttempted` logs `'code'` instead of `'qr'` on QR scans (`event_info_screen.dart:154-156`). |
| **6. Visualizer & Exit** | `lib/features/visualizer/visualizer_screen.dart` | Full-screen `immersiveSticky`, `WakelockPlus.enable()`, `ScreenBrightness` control, `AudioReactiveController`, `SwapEffect`. Triple-tap (450 ms) or system Back exits via `_exitVisualizer()`. | **3 lifecycle bugs:** (a) `_sessionStartHeldForIntro` is read at `:1076,1109` before assignment at `:1246-1250`, causing first-run audio + LIVE announcements to fire **twice**; (b) `MicrophonePermissionView` (`:73`) and `_GuestPhaseOverlay` (`:5948`) call `Navigator.pop()` directly, leaving system bars hidden in `immersiveSticky` (`dispose()` omits `edgeToEdge`); (c) `dispose()` calls **`FlutterDisplayMode.setLowRefreshRate()`** (`:2860`), locking the whole app to low Hz after one show. |
| **7. Settings / Audio / Feedback** | `lib/features/home/widgets/home_pages.dart` | `SettingsPage` (brightness, torch, 9-locale picker, dark mode, About, Beta toggle, "Delete my data"); `AudioPage` (lock summary, latency cal, learning reset); `FeedbackPage`. | On iOS, `AudioPage` still displays the Android-only speaker-mic latency calibration button, which fails with `MissingPluginException` (`home_pages.dart:1619-1685`). Language picker has no "System default" reset. |

---

## 2. Lifecycle, Hardware & Platform Compatibility

### Android (`android/app/build.gradle.kts`, `AndroidManifest.xml`, `DeviceStatePlugin.kt`)
- **SDK configuration:** `compileSdk`, `minSdk`, `targetSdk` delegate to `flutter.*Version` (AGP `8.11.1`, Kotlin `2.2.20`, JVM 17). Note `build.gradle.kts:22` warns PostHog requires `minSdk >= 23`, without enforcing `maxOf(..., 23)`.
- **Impeller disabled (`AndroidManifest.xml:90-92`):** `EnableImpeller = false` forces Skia globally across all Android phones (worked around x86_64 emulator issues).
- **Foreground/Background glitch (`visualizer_screen.dart:2540-2627`):** `AppLifecycleState.inactive` runs the same teardown as `paused`, stopping audio/UDP/logging whenever a system dialog, volume overlay, or Android Battery Optimization prompt appears.
- **Native DND crash risk (`DeviceStatePlugin.kt:155-175`):** `muteForVisualizer()` calls `setStreamVolume(STREAM_NOTIFICATION/RING, 0, 0)` without `try/catch`; devices already in Do Not Disturb without `ACCESS_NOTIFICATION_POLICY` throw `SecurityException`. (`ACCESS_NOTIFICATION_POLICY` is declared in manifest `:39` but never requested in UI.)
- **Dead `lib/performance/` (`4` files):** `device_profiler.dart`, `performance_manager.dart`, `performance_metrics.dart`, `runtime_monitor.dart` have **0 callers**; `RuntimeState.shouldReduceQuality` is logged but never throttles visuals.
- **Portable build issue:** `android/gradle.properties:6` hardcodes Windows `org.gradle.java.home=C:\\Program Files\\Android\\Android Studio\\jbr`, breaking CI/Linux/macOS Gradle builds.

### iOS (`ios/Runner/`)
- **Crash spam on every show (`device_state_channel.dart:62-77` + `DeviceStatePlugin.swift:39-52`):** `DeviceStatePlugin.swift` returns `FlutterMethodNotImplemented` for `muteForVisualizer`/`unmuteForVisualizer`. Dart catches `PlatformException` (which does **not** catch `MissingPluginException`), throwing unhandled exceptions into `runZonedGuarded` on every Visualizer entry and exit and triggering crash telemetry.
- **Swift compile error:** `ios/Runner/BlePlugin.swift:114` closes `class BlePlugin` early before `startHostAdvertising` (`:120-146`) — **Unverified via Xcode on Windows, visible syntax defect in source**.
- **iPad App Store violation (`project.pbxproj:365` + `Info.plist:31-34`):** `TARGETED_DEVICE_FAMILY = "1,2"` targets iPad, yet `Info.plist` only lists `UIInterfaceOrientationPortrait` without `UISupportedInterfaceOrientations~ipad` or `UIRequiresFullScreen = true`.
- **Entitlement & Info.plist gaps:** `Runner.entitlements` omits `com.apple.developer.networking.multicast` and `com.apple.developer.networking.HotspotConfiguration`; `Info.plist:65-69` declares `bluetooth-peripheral` & `bluetooth-central` background modes (requires Apple review justification); unused `image_picker: ^1.1.2` links Photo Library symbols without `NSPhotoLibraryUsageDescription`.

### Foldables, Tablets & Accessibility (Issues 73 & WCAG)
- **Layout & Cutouts (Issue 73, uncommitted):** `CrowdTokens` caps widths (`440`/`520`/`480`), `homeMetrics` adapts to wide/short windows, sheets scroll cleanly, `values*/styles.xml` sets `shortEdges` cutout mode and `forceDarkAllowed="false"`, verified across 12 viewports and 1.0×–3.0× text scales in `test/common/device_compatibility_test.dart` (641 L).
- **Accessibility gaps:**
  - `MaterialApp.builder` caps `textScaler` at `1.6` (`app.dart:334-336`; WCAG 1.4.4 targets 2.0×).
  - Only **8 files** in `lib/` use `Semantics` / `semanticLabel`; icon back buttons and visualizer overlays lack screen-reader labels.
  - Light theme accents (`accentStart` 4.0:1, `accentJoin` 3.5:1, `accentQr` 3.1:1 on `#EFE9D3`) only meet AA for large text/icons, not small text (`crowd_tokens.dart:118-126`). `Colors.white38` hints in Visualizer/MicPermission fail contrast.
- **Photosensitivity / WCAG 2.3.1 (Critical):** `FlashLimiter` (`flash_limiter.dart:62`, max 3 flashes/s) is **disabled fleet-wide** in `tools/eval/config/1.7.3.json:29` (`"fl_enabled": 0`), is only wired to `SwapEffect` (`visualizer_screen.dart:4573`), and defines `isSaturatedRed` (`flash_limiter.dart:170`) without calling it in `admit()`.

---

## 3. App Store, Google Play & Localization Readiness

| Requirement | Current State (Evidence) | Gap / Blocker |
|---|---|---|
| **Google Play Restricted Permissions** | `AndroidManifest.xml:42` requests `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`. `FOREGROUND_SERVICE_MICROPHONE` present (`:33-36`); `POST_NOTIFICATIONS` absent; `CAMERA` lacks `required="false"`; legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` lack `maxSdkVersion="30"`. | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` triggers Google Play rejection for non-exempt app categories. `FOREGROUND_SERVICE_MICROPHONE` requires Play Console video justification. |
| **Release Signing & Packaging** | `build.gradle.kts:28-62` falls back to `debug` signing if `key.properties` missing; `build_apk.sh` outputs `.apk`. `build.gradle.kts:191-241` enforces `SUPABASE_URL`/`KEY`/`GIT_SHA`. | Silent debug-signing fallback risks misconfigured release builds; Play Store requires `.aab` (`flutter build appbundle`); `POSTHOG_KEY` is not enforced at build time. |
| **Crash Reporting** | Dart errors caught by `runZonedGuarded` → `SupabaseService.sendCrashReport` (`main.dart:34-55`). `ErrorWidget.builder` renders raw `details.exception` in English (`main.dart:121-147`). | **Zero native crash or ANR reporting** (no Firebase Crashlytics or Sentry for Kotlin/JNI/Swift crashes). |
| **Consent & Data Safety** | `Analytics.setOptIn` never calls `Posthog().optIn()/optOut()`. Supabase uploads ignore opt-in (`BetaTelemetryService` defaults `_samplePct=100`). | **P0 blocker:** Violates GDPR and Google Play Data Safety / Apple App Tracking/Privacy declarations. |
| **Legal & Support Links** | `AboutPage` links `crowdapp.live/privacy`, `crowdapp.live/terms`, `info@crowdapp.live`. | Not surfaced during onboarding/opt-in prompt; no automated data deletion; live HTTP status **Unverified**. |
| **Localization (9 locales)** | `en`: 419 keys. `sl`, `hr`: 625 keys (0 missing from `en`, 206 orphan). `de`, `es`, `fr`, `id`, `it`, `pt`: **610 keys (15 missing from `en`, 206 orphan)**. | **6 missing keys are live UI strings** (`eventErrHotspotUnavailable`, `eventErrNanWifiOff`, `paletteCustom`, `settingsEditShow`, `settingsShowIcon`, `settingsShowIconHint`) silently falling back to English in 6 languages! |
