# issue-143: Platform separation (Android/iOS), Stage Mode gestures, and local notifications

## Scope
1. **Strict Android / iOS platform separation**
   - `lib/common/platform_system_ui.dart`: platform-scoped `SystemUiOverlayStyle` and `isLicencePackageAllowedForPlatform` filtering so Android builds never list iOS/Apple/desktop/web licences and iOS builds never list Android/desktop/web licences.
   - `lib/features/home/widgets/home_pages.dart`: applies platform licence filtering in `LicencesPage._load`.
   - `lib/features/group_mode/connection_prompts.dart` & `lib/platform/channels/device_state_channel.dart`: keeps Android one-time DND permission & auto-mute intact; isolates iOS into a clean no-op hook for future iOS-specific handling.
   - `lib/features/settings/setup_screen.dart` & `lib/l10n/app_*.arb`: guards Android-only nearby copy and removes cross-platform mentions.
2. **Stage Mode tap gesture hierarchy**
   - `lib/features/visualizer/stage_gesture_controller.dart` & `lib/features/visualizer/visualizer_screen.dart`:
     - 1× tap: no-op (no UI, no haptics).
     - 2× tap: briefly reveals status only (auto-dismisses after 4 s).
     - 3× tap: opens Stage Mode controls / exit overlay (Continue / Exit).
3. **Minimalistic zero-Firebase local notifications**
   - `pubspec.yaml`: `flutter_local_notifications`, `timezone`.
   - `android/app/build.gradle.kts` & `android/app/src/main/AndroidManifest.xml`: core library desugaring, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, boot/scheduled receivers, `crowd_reminders` channel.
   - `ios/Runner/AppDelegate.swift`: `UNUserNotificationCenter.current().delegate = self` (no APNs/Push capability).
   - `lib/core/local_notifications_service.dart`: daily 19:00 local-time rotating reminders (`Crowd.`), tap opens Home, suppressed in Stage Mode, debug-only 10 s test trigger in Settings.
