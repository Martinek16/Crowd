import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/group_mode/group_repository.dart';
import '../features/group_mode/group_controller.dart';
import '../features/group_mode/group_state.dart';
import '../features/group_mode/group_session.dart';
import '../core/app_health_diagnostics.dart';
import '../core/udp_transport.dart';
import '../common/app_state.dart';
import '../common/models.dart';
import '../audio/audio_reactive_controller.dart';
import '../core/device/device_checker.dart';
import '../platform/channels/wifi_aware_channel.dart';
import '../platform/channels/ble_channel.dart';
import '../platform/channels/device_state_channel.dart';
import '../platform/torch_service.dart';

// --- Core ---

// Shared Preferences
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Initialize this in main.dart via overrides');
});

// Audio Pipeline Control
final audioControllerProvider = Provider<AudioReactiveController>((ref) {
  final controller = AudioReactiveController();
  ref.onDispose(() => controller.dispose());
  return controller;
});

// Device Check (simple battery/thermal/grade)
final deviceCheckerProvider = Provider<DeviceChecker>((ref) {
  return DeviceChecker();
});

// --- App State ---

final appStateProvider = StateNotifierProvider<AppStateNotifier, AppStateData>((
  ref,
) {
  return AppStateNotifier(ref.watch(sharedPreferencesProvider));
});

// The language the user picked in Settings, or null to follow the phone.
// Stored as a language code under [appLocaleKey].
const appLocaleKey = 'app_locale';
final appLocaleProvider = StateProvider<Locale?>((ref) {
  final code = ref.watch(sharedPreferencesProvider).getString(appLocaleKey);
  return code == null ? null : Locale(code);
});

// Show settings from the top of Settings. Both default ON, which is how every
// show behaved before the switches existed.
//
// Off: the screen holds one steady level (60 % of the battery/thermal cap)
// instead of following the music's energy.
const musicBrightnessKey = 'settings_music_brightness';
final musicBrightnessProvider = StateProvider<bool>(
  (ref) =>
      ref.watch(sharedPreferencesProvider).getBool(musicBrightnessKey) ?? true,
);

// Careful mode (epilepsy): no Flash effect or flashlight and a calmer colour
// limiter on this phone, and the show's other phones are told it is on. One
// switch; off by default.
const carefulModeKey = 'settings_careful_mode';
final carefulModeProvider = StateProvider<bool>(
  (ref) => ref.watch(sharedPreferencesProvider).getBool(carefulModeKey) ?? false,
);

// The finer comfort options under the careful-mode switch. They are saved on
// the phone and nothing reads them yet, so SafetyPage shows them only in test
// builds. Health-adjacent: never put them in telemetry.
const comfortSofterLightKey = 'settings_comfort_softer_light';
const comfortLessMotionKey = 'settings_comfort_less_motion';
const comfortClearColoursKey = 'settings_comfort_clear_colours';

/// Android-only: automatically enable Do Not Disturb during Stage Mode
/// (requires ACCESS_NOTIFICATION_POLICY). Default OFF until granted & enabled.
const androidHideNotificationsKey = 'settings_android_hide_notifications';
final androidHideNotificationsProvider = StateProvider<bool>(
  (ref) =>
      ref.watch(sharedPreferencesProvider).getBool(androidHideNotificationsKey) ??
      false,
);

/// iOS-only: optional Shortcuts x-callback-url ("Crowd Stage On" / "Off")
/// triggered on Stage Mode entry/exit. Default OFF.
const iosStageSilenceKey = 'settings_ios_stage_silence';
final iosStageSilenceProvider = StateProvider<bool>(
  (ref) =>
      ref.watch(sharedPreferencesProvider).getBool(iosStageSilenceKey) ?? false,
);

/// iOS-only: one-time dismissible tip above "Start Light Show" on Your Show.
const iosShowDndTipDismissedKey = 'setup_ios_dnd_tip_dismissed';

/// Hardware capability check: true when this device has a controllable rear flash.
final hasTorchProvider = FutureProvider<bool>((ref) => TorchService.hasTorch());

// Analytics opt-in — overridden in main() with value from SharedPreferences.
// Any widget can watch this to reactively show/hide beta indicators.
final analyticsOptInProvider = StateProvider<bool>((ref) => false);

// --- Group Mode ---

// Network Layer (UDP)
final udpTransportProvider = Provider((ref) => UdpTransport());

// Device State Channel
final deviceStateChannelProvider = Provider((ref) => DeviceStateChannel());

// Wi-Fi Aware Channel
final wifiAwareChannelProvider = Provider((ref) => WifiAwareChannel());

/// One key from the remote config the startup/visualizer cached, or null when
/// the cache is empty, unreadable or does not carry it. Checks the v2 LKG cache
/// (`dsp_config_lkg_v1`) first and falls back to `'remote_config_cache'`.
Object? cachedRemoteConfigValue(SharedPreferences prefs, String key) {
  for (final cacheKey in const ['dsp_config_lkg_v1', 'remote_config_cache']) {
    try {
      final raw = prefs.getString(cacheKey) ?? '';
      if (raw.isEmpty) continue;
      final cfg = jsonDecode(raw);
      if (cfg is Map && cfg.containsKey(key)) return cfg[key];
    } catch (_) {}
  }
  return null;
}

/// Merged cached remote config (`remote_config_cache` overridden by v2 LKG
/// `dsp_config_lkg_v1`) so startup kill switches apply before first build.
Map<String, dynamic> readMergedCachedRemoteConfig(SharedPreferences prefs) {
  final out = <String, dynamic>{};
  for (final cacheKey in const ['remote_config_cache', 'dsp_config_lkg_v1']) {
    try {
      final raw = prefs.getString(cacheKey) ?? '';
      if (raw.isEmpty) continue;
      final cfg = jsonDecode(raw);
      if (cfg is Map) {
        out.addAll(cfg.cast<String, dynamic>());
      }
    } catch (_) {}
  }
  return out;
}

// BLE Channel (hotspot discovery + LocalOnlyHotspot)
final bleChannelProvider = Provider((ref) => BleChannel());

// Group Repository
final groupRepositoryProvider = Provider((ref) {
  final repo = GroupRepository(
    ref.watch(udpTransportProvider),
    ref.watch(wifiAwareChannelProvider),
    ref.watch(bleChannelProvider),
    // issue-12 B arm, default off. The startup screen caches the
    // remote_config table as JSON. iOS has no NAN data path (stub plugin).
    nanDataPathEnabled: () =>
        Platform.isAndroid &&
        GroupRepository.parseFlag(
          cachedRemoteConfigValue(
            ref.read(sharedPreferencesProvider),
            'nan_data_path_enabled',
          ),
        ),
    netLowLatencyEnabled: () => GroupRepository.parseFlag(
      cachedRemoteConfigValue(
        ref.read(sharedPreferencesProvider),
        'net_low_latency_enabled',
      ),
    ),
    androidHotspotJoinEnabled: () =>
        AppHealthDiagnostics.instance.androidHotspotJoinEnabled,
    qrHotspotEnabled: () => AppHealthDiagnostics.instance.qrHotspotEnabled,
    // Bonjour + unicast is the only way in or out of an iPhone.
    lanDirectEnabled: () =>
        Platform.isIOS || AppHealthDiagnostics.instance.lanDirectEnabled,
  );
  ref.onDispose(() async {
    await repo.stop();
    repo.dispose();
  });
  return repo;
});

// Group Controller
final groupControllerProvider =
    StateNotifierProvider<GroupController, GroupState>((ref) {
      final controller = GroupController(ref.watch(groupRepositoryProvider));
      // A hosting phone's colours go out with its announcements, wherever they
      // are changed (Your Show or during the show).
      ref.listen(
        appStateProvider.select(
          (s) => (
            s.settings.palette,
            s.settings.customColor1,
            s.settings.customColor2,
          ),
        ),
        (_, _) {
          final settings = ref.read(appStateProvider).settings;
          controller.updateHostShow(
            paletteIndex: settings.palette.index,
            colors: customColorsHex(settings),
          );
        },
      );
      return controller;
    });

// The group config the host built on Setup, handed to VisualizerScreen. A cold
// start begins with a fresh ProviderScope, so there is nothing to clear.
final pendingGroupSessionProvider = StateProvider<GroupSession?>((ref) => null);
