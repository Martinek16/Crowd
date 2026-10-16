import 'dart:async';
import 'package:flutter/services.dart';
import '../../domain/models/wifi_aware_state.dart';

/// Platform channel wrapper for Wi-Fi Aware (NAN) operations.
///
/// Android 8+:    full NAN — service discovery, NAN messages, NAN UDP socket (API 29+).
/// iOS 14.1+:     NAN via NWParameters.dtls (iPhone 12+, A14 Bionic); iOS↔iOS only.
/// iOS 26+:       NAN via NWParameters.udp + explicit wifiAware interface; iOS↔Android
///                cross-platform NAN enabled (same raw UDP protocol as Android NAN).
/// Both platforms: mDNS bridge (_crowd-sync._udp) for router-based discovery.
class WifiAwareChannel {
  static const _methodChannel = MethodChannel('crowd/wifi_aware');
  static const _eventChannel = EventChannel('crowd/wifi_aware_events');
  static const _nanDataChannel = EventChannel('crowd/nan_data');

  Stream<WifiAwareState>? _eventStream;
  Stream<Map<dynamic, dynamic>>? _nanDataStream;

  /// Stream of Wi-Fi Aware state changes (discovery, connections, errors).
  Stream<WifiAwareState> get stateChanges {
    _eventStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((data) => data is Map)
        .map((data) => WifiAwareState.fromMap(data as Map<dynamic, dynamic>));
    return _eventStream!;
  }

  /// Check if Wi-Fi Aware is supported on this device.
  Future<bool> isSupported() async {
    try {
      final result = await _methodChannel
          .invokeMethod<bool>('isSupported')
          .timeout(const Duration(seconds: 2));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Check if Wi-Fi Aware is usable right now (Wi-Fi radio on). Unlike
  /// [isSupported] (a static hardware check), this reflects runtime state: a
  /// capable device returns false while Wi-Fi is switched off.
  Future<bool> isAvailable() async {
    try {
      final result = await _methodChannel
          .invokeMethod<bool>('isAvailable')
          .timeout(const Duration(seconds: 2));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Get a snapshot of the current Wi-Fi Aware state.
  Future<WifiAwareState> getSnapshot() async {
    try {
      final result = await _methodChannel
          .invokeMethod('getState')
          .timeout(const Duration(seconds: 2));
      if (result is Map) {
        return WifiAwareState.fromMap(result);
      }
      return const WifiAwareState();
    } on PlatformException {
      return const WifiAwareState();
    } on TimeoutException {
      return const WifiAwareState();
    }
  }

  /// Start Wi-Fi Aware session (attach to WifiAwareManager).
  Future<bool> start() async {
    try {
      final result = await _methodChannel
          .invokeMethod<bool>('start')
          .timeout(const Duration(seconds: 5));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Stop Wi-Fi Aware session (detach).
  Future<void> stop() async {
    try {
      await _methodChannel.invokeMethod('stop');
    } on PlatformException {
      // Ignore
    }
  }

  /// Publish a service for discovery by other devices.
  Future<bool> publish({
    required String serviceName,
    String? serviceInfo,
    bool instantMode = false,
  }) async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('publish', {
        'serviceName': serviceName,
        'serviceInfo': serviceInfo,
        'instantMode': instantMode,
      }).timeout(const Duration(seconds: 5));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Subscribe to discover services published by other devices.
  Future<bool> subscribe({
    required String serviceName,
    bool instantMode = false,
  }) async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('subscribe', {
        'serviceName': serviceName,
        'instantMode': instantMode,
      }).timeout(const Duration(seconds: 5));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Request a NAN data path to [peerId] (one per peer; the PSK is derived
  /// from [roomId] on both sides). Resolves true when the request was issued,
  /// or a link to that peer already exists. False below API 29, when no data
  /// path is free, or on error. The link itself shows up later in
  /// [WifiAwareState.nanLinkedPeerIds].
  Future<bool> connect({required String peerId, required String roomId}) async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('connect', {
        'peerId': peerId,
        'roomId': roomId,
      }).timeout(const Duration(seconds: 10));
      return result ?? false;
    } on PlatformException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  /// Tear down the data path to [peerId], or every data path when null.
  Future<void> disconnect({String? peerId}) async {
    try {
      await _methodChannel.invokeMethod('disconnect', {'peerId': ?peerId});
    } on PlatformException {
      // Ignore
    }
  }

  // ─── NAN data transport ──────────────────────────────────────────────────

  /// Stream of raw NAN data events from the native layer.
  /// Each event is a Map with keys: type (String), bytes (Uint8List),
  /// address (String), port (int), and optionally peerId (String).
  Stream<Map<dynamic, dynamic>> get nanDataStream {
    _nanDataStream ??= _nanDataChannel
        .receiveBroadcastStream()
        .where((data) => data is Map)
        .cast<Map<dynamic, dynamic>>();
    return _nanDataStream!;
  }

  /// Send raw bytes via NAN UDP to a peer's NAN IPv6 address.
  /// Fire-and-forget — does not await the platform response.
  void sendNanDataNoWait(Uint8List bytes, String targetIp, int port) {
    _methodChannel.invokeMethod<void>('sendNanData', {
      'bytes': bytes,
      'targetIp': targetIp,
      'port': port,
    });
  }

  /// Send the same bytes over every live NAN data path (host fan-out: one
  /// platform call per tick instead of one per guest).
  void sendNanDataAllNoWait(Uint8List bytes, int port) {
    _methodChannel.invokeMethod<void>('sendNanDataAll', {
      'bytes': bytes,
      'port': port,
    });
  }

  /// Send the same NAN message to each of [peerIds] in one platform call.
  void sendNanMessageManyNoWait(List<String> peerIds, Uint8List bytes) {
    _methodChannel.invokeMethod<void>('sendNanMessageMany', {
      'peerIds': peerIds,
      'bytes': bytes,
    });
  }

  /// Send a NAN message to a peer identified by NAN peer ID.
  /// NAN messages work immediately after service discovery — no data path needed.
  /// Fire-and-forget — does not await the platform response.
  void sendNanMessageNoWait(String peerId, Uint8List bytes) {
    _methodChannel.invokeMethod<void>('sendNanMessage', {
      'peerId': peerId,
      'bytes': bytes,
    });
  }

  /// Returns the list of connected NAN client IPv6 addresses (host mode only).
  Future<List<String>> getNanClientAddresses() async {
    try {
      final result = await _methodChannel
          .invokeMethod<List<dynamic>>('getNanClientAddresses')
          .timeout(const Duration(seconds: 2));
      return result?.cast<String>() ?? [];
    } on PlatformException {
      return [];
    } on TimeoutException {
      return [];
    }
  }
}
