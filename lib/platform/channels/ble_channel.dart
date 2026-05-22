import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

/// Payload delivered when iOS discovers an Android-hosted BLE hotspot.
class BleHotspotInfo {
  final String ssid;
  final String passphrase;
  final String roomId;

  const BleHotspotInfo({
    required this.ssid,
    required this.passphrase,
    required this.roomId,
  });
}

/// Payload delivered when Android discovers an iOS Crowd host via BLE (Sprint 6).
/// The iOS device is advertising itself as a Crowd host without a WiFi network.
/// Android should respond by creating a hotspot and advertising it back via BLE.
class BleIosHostInfo {
  final String name;
  final String roomId;

  const BleIosHostInfo({required this.name, required this.roomId});
}

/// Platform channel for BLE-assisted hotspot operations.
///
/// Android host: start LocalOnlyHotspot → get SSID/pass → start BLE GATT server.
/// iOS client:   scan BLE → discover hotspot info → join network via NEHotspotConfiguration.
///
/// Sprint 6 — iOS host offline mode:
/// iOS host:     start BLE peripheral (CBPeripheralManager) advertising room info.
/// Android client: scan BLE → find iOS host → create hotspot → advertise back via BLE.
/// iOS host:     scan BLE (CBCentralManager) → find Android hotspot → join via NEHotspotConfiguration.
class BleChannel {
  static const _method = MethodChannel('crowd/ble');
  static const _events = EventChannel('crowd/ble_events');

  Stream<Map<dynamic, dynamic>>? _rawEventStream;
  Stream<BleHotspotInfo>? _hotspotStream;
  Stream<BleIosHostInfo>? _iosHostStream;

  Stream<Map<dynamic, dynamic>> get _rawEvents {
    _rawEventStream ??= _events
        .receiveBroadcastStream()
        .where((e) => e is Map)
        .cast<Map<dynamic, dynamic>>();
    return _rawEventStream!;
  }

  // ─── Android host ──────────────────────────────────────────────────────────

  /// Start Android LocalOnlyHotspot.
  /// Returns {ssid, passphrase} on success, null if unavailable.
  Future<Map<String, String>?> startHotspot() async {
    if (!Platform.isAndroid) return null;
    try {
      final result = await _method.invokeMethod<Map>('startHotspot');
      if (result == null) return null;
      return {
        'ssid': result['ssid'] as String,
        'passphrase': result['passphrase'] as String,
      };
    } on PlatformException {
      return null;
    }
  }

  Future<void> stopHotspot() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopHotspot');
    } on PlatformException {
      // ignore
    }
  }

  /// Start BLE GATT server + advertiser so iOS clients can discover hotspot info.
  Future<bool> startAdvertising({
    required String ssid,
    required String passphrase,
    required String roomId,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _method.invokeMethod<bool>('startAdvertising', {
        'ssid': ssid,
        'passphrase': passphrase,
        'roomId': roomId,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopAdvertising() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopAdvertising');
    } on PlatformException {
      // ignore
    }
  }

  // ─── iOS client ────────────────────────────────────────────────────────────

  /// Start BLE scanning for Android-hosted hotspots (all platforms).
  /// iOS uses CBCentralManager; Android uses BluetoothLeScanner.
  Future<bool> startScanning() async {
    try {
      final result = await _method.invokeMethod<bool>('startScanning');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopScanning() async {
    try {
      await _method.invokeMethod('stopScanning');
    } on PlatformException {
      // ignore
    }
  }

  /// Join a WiFi network.
  /// iOS 11+: NEHotspotConfiguration (system dialog).
  /// Android 10+: WifiNetworkSpecifier (system network picker).
  Future<bool> joinNetwork({required String ssid, required String passphrase}) async {
    try {
      final result = await _method.invokeMethod<bool>('joinNetwork', {
        'ssid': ssid,
        'passphrase': passphrase,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  // ─── iOS host (Sprint 6) ───────────────────────────────────────────────────

  /// Start BLE peripheral advertising so Android clients can discover this
  /// iOS device as a Crowd host (iOS only).
  Future<bool> startHostAdvertising({
    required String name,
    required String roomId,
  }) async {
    if (!Platform.isIOS) return false;
    try {
      final result = await _method.invokeMethod<bool>('startHostAdvertising', {
        'name': name,
        'roomId': roomId,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopHostAdvertising() async {
    if (!Platform.isIOS) return;
    try {
      await _method.invokeMethod('stopHostAdvertising');
    } on PlatformException {
      // ignore
    }
  }

  // ─── Android client scanning for iOS host (Sprint 6) ──────────────────────

  /// Start BLE scanning for iOS Crowd hosts (Android only).
  Future<bool> startScanningForIosHost() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _method.invokeMethod<bool>('startScanningForIosHost');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopScanningForIosHost() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopScanningForIosHost');
    } on PlatformException {
      // ignore
    }
  }

  // ─── Stream ────────────────────────────────────────────────────────────────

  /// iOS: stream of hotspot-found events from BLE scanning.
  Stream<BleHotspotInfo> get hotspotDiscovered {
    _hotspotStream ??= _rawEvents
        .where((e) => e['type'] == 'hotspotFound')
        .map((e) => BleHotspotInfo(
              ssid: e['ssid'] as String,
              passphrase: e['passphrase'] as String,
              roomId: e['roomId'] as String,
            ));
    return _hotspotStream!;
  }

  /// Android: stream of iOS-host-found events from BLE scanning (Sprint 6).
  Stream<BleIosHostInfo> get iosHostDiscovered {
    _iosHostStream ??= _rawEvents
        .where((e) => e['type'] == 'iosHostFound')
        .map((e) => BleIosHostInfo(
              name: e['name'] as String,
              roomId: e['roomId'] as String,
            ));
    return _iosHostStream!;
  }
}
