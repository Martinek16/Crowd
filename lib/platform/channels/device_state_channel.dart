import 'dart:async';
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
    } on PlatformException {
      return const DeviceState();
    } on TimeoutException {
      return const DeviceState();
    }
  }

  /// Start listening for device state changes on native side.
  Future<void> startListening() async {
    try {
      await _methodChannel.invokeMethod('startListening');
    } on PlatformException {
      // Native side may not support this; events will still flow via EventChannel
    }
  }

  /// Stop listening for device state changes on native side.
  Future<void> stopListening() async {
    try {
      await _methodChannel.invokeMethod('stopListening');
    } on PlatformException {
      // Ignore
    }
  }

  /// Mute notification and ring streams while visualizer is active (Android only).
  /// Saves previous volumes and restores them on [unmuteForVisualizer].
  Future<void> muteForVisualizer() async {
    try {
      await _methodChannel.invokeMethod('muteForVisualizer');
    } on PlatformException {
      // iOS or older Android — silently ignored
    }
  }

  /// Restore volumes saved by [muteForVisualizer].
  Future<void> unmuteForVisualizer() async {
    try {
      await _methodChannel.invokeMethod('unmuteForVisualizer');
    } on PlatformException {
      // iOS or older Android — silently ignored
    }
  }
}
