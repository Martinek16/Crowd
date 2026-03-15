import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/group_mode/group_repository.dart';
import '../features/group_mode/group_controller.dart';
import '../features/group_mode/group_state.dart';
import '../features/group_mode/group_session.dart';
import '../core/udp_transport.dart';
import '../common/app_state.dart';
import '../audio/audio_reactive_controller.dart';
import '../core/device/device_checker.dart';
import '../platform/channels/wifi_aware_channel.dart';
import '../platform/channels/ble_channel.dart';
import '../platform/channels/device_state_channel.dart';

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

final appStateProvider = StateNotifierProvider<AppStateNotifier, AppStateData>((ref) {
  return AppStateNotifier();
});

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

// BLE Channel (hotspot discovery + LocalOnlyHotspot)
final bleChannelProvider = Provider((ref) => BleChannel());

// Group Repository
final groupRepositoryProvider = Provider((ref) {
  final repo = GroupRepository(
    ref.watch(udpTransportProvider),
    ref.watch(wifiAwareChannelProvider),
    ref.watch(bleChannelProvider),
  );
  ref.onDispose(() async {
    await repo.stop();
    repo.dispose();
  });
  return repo;
});

// Group Controller
final groupControllerProvider = StateNotifierProvider<GroupController, GroupState>((ref) {
  return GroupController(ref.watch(groupRepositoryProvider));
});

// Pending group session — replaces static GroupSettingsScreen.pendingSession.
// Set by GroupSettingsScreen when user taps Done; cleared on cold start in main().
final pendingGroupSessionProvider = StateProvider<GroupSession?>((ref) => null);

