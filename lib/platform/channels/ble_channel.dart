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

/// Platform channel for BLE-assisted hotspot operations.
///
/// Android host: start LocalOnlyHotspot → get SSID/pass → start BLE GATT server.
/// iOS client:   scan BLE → discover hotspot info → join network via NEHotspotConfiguration.
class BleChannel {
  static const _method = MethodChannel('crowd/ble');
  static const _events = EventChannel('crowd/ble_events');

  Stream<BleHotspotInfo>? _hotspotStream;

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

  /// Start BLE scanning for Android hosts (iOS only).
  Future<bool> startScanning() async {
    if (!Platform.isIOS) return false;
    try {
      final result = await _method.invokeMethod<bool>('startScanning');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> stopScanning() async {
    if (!Platform.isIOS) return;
    try {
      await _method.invokeMethod('stopScanning');
    } on PlatformException {
      // ignore
    }
  }

  /// Join a WiFi network via NEHotspotConfiguration (iOS 11+).
  Future<bool> joinNetwork({required String ssid, required String passphrase}) async {
    if (!Platform.isIOS) return false;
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

  // ─── Stream ────────────────────────────────────────────────────────────────

  /// iOS: stream of hotspot-found events from BLE scanning.
  Stream<BleHotspotInfo> get hotspotDiscovered {
    _hotspotStream ??= _events
        .receiveBroadcastStream()
        .where((e) => e is Map && e['type'] == 'hotspotFound')
        .map((e) {
      final m = e as Map;
      return BleHotspotInfo(
        ssid: m['ssid'] as String,
        passphrase: m['passphrase'] as String,
        roomId: m['roomId'] as String,
      );
    });
    return _hotspotStream!;
  }
}
