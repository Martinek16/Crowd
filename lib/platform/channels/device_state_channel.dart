import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import '../../domain/models/device_state.dart';

/// Platform channel wrapper for device state (battery, thermal, brightness, etc.).
///
/// Uses a MethodChannel for on-demand snapshots and an EventChannel
/// for real-time state change events from native code.
class DeviceStateChannel {
  static const _methodChannel = MethodChannel('crowd/device_state');
  static const _eventChannel = EventChannel('crowd/device_state_events');

  Stream<DeviceState>? _eventStream;

  /// Stream of device state changes pushed from native.
  /// Events are debounced on the native side (100ms).
  Stream<DeviceState> get stateChanges {
    _eventStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((data) => data is Map)
        .map((data) => DeviceState.fromMap(data as Map<dynamic, dynamic>));
    return _eventStream!;
  }

  /// Get a one-shot snapshot of the current device state.
  Future<DeviceState> getSnapshot() async {
    try {
      final result = await _methodChannel
          .invokeMethod('getDeviceState')
          .timeout(const Duration(seconds: 2));
      if (result is Map) {
        return DeviceState.fromMap(result);
      }
      return const DeviceState();
    } on MissingPluginException {
      return const DeviceState();
    } on PlatformException {
      return const DeviceState();
    } on TimeoutException {
      return const DeviceState();
    }
  }

  /// Is a phone call connected (accepted), as opposed to only ringing?
  Future<bool> isInCall() async {
    try {
      return await _methodChannel
              .invokeMethod<bool>('isInCall')
              .timeout(const Duration(seconds: 2)) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Start listening for device state changes on native side.
  Future<void> startListening() async {
    try {
      await _methodChannel.invokeMethod('startListening');
    } on MissingPluginException {
      // Ignored on platforms/tests without native plugin
    } on PlatformException {
      // Native side may not support this; events will still flow via EventChannel
    }
  }

  /// Stop listening for device state changes on native side.
  Future<void> stopListening() async {
    try {
      await _methodChannel.invokeMethod('stopListening');
    } on MissingPluginException {
      // Ignored on platforms/tests without native plugin
    } on PlatformException {
      // Ignore
    }
  }

  @visibleForTesting
  static bool? isAndroidOverride;

  static bool get _isAndroid => isAndroidOverride ?? Platform.isAndroid;

  /// Mute notification and ring streams while visualizer is active (Android only).
  /// When [enableDnd] is true and DND access is granted, also enables
  /// INTERRUPTION_FILTER_NONE with crash-safe SharedPreferences persistence.
  /// Saves previous state and restores it on [unmuteForVisualizer].
  Future<void> muteForVisualizer({bool enableDnd = true}) async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod('muteForVisualizer', {
        'enableDnd': enableDnd,
      });
    } on MissingPluginException {
      // Platforms without native volume channel — silently ignored
    } on PlatformException {
      // Older Android — silently ignored
    }
  }

  /// Toggles native Stage Mode protections (on iOS: screen-edge gesture deferral,
  /// AVAudioSession system-alert suppression, and foreground notification
  /// silencing; no-op on Android).
  Future<void> setStageModeActive(bool active) async {
    try {
      await _methodChannel.invokeMethod('setStageModeActive', {
        'active': active,
      });
    } on MissingPluginException {
      // Tests or platforms without native plugin — silently ignored
    } on PlatformException {
      // Silently ignored
    }
  }

  /// Hide (or show again) the status and navigation bars natively. Needed on
  /// Android 16 (API 36), where `SystemUiMode.immersiveSticky` is ignored
  /// (issue-105). Returns false where it does nothing (Android < 16 / non-Android).
  Future<bool> setShowBarsHidden(bool hidden) async {
    if (!_isAndroid) return false;
    try {
      final ok = await _methodChannel
          .invokeMethod<bool>('setShowBarsHidden', {'hidden': hidden});
      return ok ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Restore volumes saved by [muteForVisualizer] (Android only).
  Future<void> unmuteForVisualizer() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod('unmuteForVisualizer');
    } on MissingPluginException {
      // Platforms without native volume channel — silently ignored
    } on PlatformException {
      // Older Android — silently ignored
    }
  }

  /// Returns true if Android battery optimization is active for this app
  /// (i.e. the app has NOT been exempted from Doze mode).
  /// Always false on non-Android and Android < 6.0.
  /// For long events (2+ hours), the app should be exempted via [requestBatteryExemption].
  Future<bool> isBatteryOptimized() async {
    if (!_isAndroid) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>('isBatteryOptimized');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system dialog to exempt this app from battery optimization
  /// (Android only).
  Future<void> requestBatteryExemption() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod('requestBatteryExemption');
    } on MissingPluginException {
      // Tests without native plugin — ignore
    } on PlatformException {
      // Old Android — ignore
    }
  }

  /// Returns true if the app has been granted Do Not Disturb access
  /// (Android only).
  Future<bool> hasDndPermission() async {
    if (!_isAndroid) return false;
    try {
      final result = await _methodChannel.invokeMethod<bool>('hasDndPermission');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system screen where the user can grant DND access to the app
  /// (Android only).
  Future<void> requestDndAccess() async {
    if (!_isAndroid) return;
    try {
      await _methodChannel.invokeMethod('requestDndAccess');
    } on MissingPluginException {
      // Tests without native plugin — ignore
    } on PlatformException {
      // Old Android — ignore
    }
  }
}
