import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import '../../core/app_health_diagnostics.dart';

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
  static const _shortTimeout = Duration(seconds: 2);
  static const _longTimeout = Duration(seconds: 5);
  static const _joinTimeout = Duration(seconds: 25);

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
      final result = await _method
          .invokeMethod<Map>('startHotspot')
          .timeout(_longTimeout);
      if (result == null) return null;
      return {
        'ssid': result['ssid'] as String,
        'passphrase': result['passphrase'] as String,
      };
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> stopHotspot() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopHotspot');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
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
      }).timeout(_shortTimeout);
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stopAdvertising() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopAdvertising');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  Future<bool> _guardedScanInvoke(String methodName) async {
    final diag = AppHealthDiagnostics.instance;
    if (!diag.radioBreaker.allow('ble', diag.nowMs)) return false;
    final sw = Stopwatch()..start();
    var ok = false;
    var timedOut = false;
    var countAsFailure = true;
    String? err;
    try {
      final result = await _method
          .invokeMethod<bool>(methodName)
          .timeout(_shortTimeout);
      ok = result ?? false;
      if (!ok) err = 'scan_false';
      return ok;
    } on TimeoutException {
      timedOut = true;
      err = 'timeout';
      return false;
    } on PlatformException catch (e) {
      err = e.code;
      // Fast BT_OFF / NO_PERM are expected user states, not stalled HALs — keep
      // telemetry accurate without blocking BLE recovery if Bluetooth is toggled ON.
      if (e.code == 'BT_OFF' || e.code == 'NO_PERM') {
        countAsFailure = false;
      }
      return false;
    } on MissingPluginException {
      // Expected where a platform/test harness does not register the plugin.
      countAsFailure = false;
      err = 'unimplemented';
      return false;
    } catch (e) {
      err = e.runtimeType.toString();
      return false;
    } finally {
      sw.stop();
      diag.radioBreaker.record(
        'ble',
        nowMs: diag.nowMs,
        durationMs: sw.elapsedMilliseconds,
        ok: ok,
        timedOut: timedOut,
        countAsFailure: countAsFailure,
        error: err,
      );
    }
  }

  // ─── iOS client ────────────────────────────────────────────────────────────

  /// Start BLE scanning for Android-hosted hotspots (all platforms).
  /// iOS uses CBCentralManager; Android uses BluetoothLeScanner.
  Future<bool> startScanning() => _guardedScanInvoke('startScanning');

  Future<void> stopScanning() async {
    try {
      await _method.invokeMethod('stopScanning');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  /// Join a WiFi network.
  /// iOS 11+: NEHotspotConfiguration (system dialog).
  /// Android < 29: legacy WifiManager.addNetwork.
  /// Android 10+ (API 29+): WifiNetworkSpecifier (gated behind [allowApi29]).
  Future<bool> joinNetwork({
    required String ssid,
    required String passphrase,
    bool allowApi29 = false,
    int timeoutMs = 20000,
  }) async {
    try {
      final result = await _method.invokeMethod<bool>('joinNetwork', {
        'ssid': ssid,
        'passphrase': passphrase,
        'allowApi29': allowApi29,
        'timeoutMs': timeoutMs.clamp(5000, 30000),
      }).timeout(_joinTimeout);
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Unbind any process-bound Android API 29+ WifiNetworkSpecifier network.
  /// No-op on iOS (`NEHotspotConfiguration` uses `joinOnce = true`).
  Future<void> leaveNetwork() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('leaveNetwork');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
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
      }).timeout(_shortTimeout);
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> stopHostAdvertising() async {
    if (!Platform.isIOS) return;
    try {
      await _method.invokeMethod('stopHostAdvertising');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  // ─── Android client scanning for iOS host (Sprint 6) ──────────────────────

  /// Start BLE scanning for iOS Crowd hosts (Android only).
  Future<bool> startScanningForIosHost() async {
    if (!Platform.isAndroid) return false;
    return _guardedScanInvoke('startScanningForIosHost');
  }

  Future<void> stopScanningForIosHost() async {
    if (!Platform.isAndroid) return;
    try {
      await _method.invokeMethod('stopScanningForIosHost');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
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
