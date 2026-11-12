import 'package:equatable/equatable.dart';

/// Error types for Wi-Fi Aware operations.
enum WifiAwareError {
  notSupported,
  permissionDenied,
  sessionFailed,
  discoveryTimeout,
  dataPathFailed,
  attachFailed,
  /// Hardware supports NAN but it is currently unavailable — almost always
  /// because the Wi-Fi radio is switched off (NAN needs the radio on even
  /// without an access point).
  wifiOff,
  unknown;

  static WifiAwareError fromString(String? value) {
    switch (value) {
      case 'notSupported':
        return WifiAwareError.notSupported;
      case 'permissionDenied':
        return WifiAwareError.permissionDenied;
      case 'sessionFailed':
        return WifiAwareError.sessionFailed;
      case 'discoveryTimeout':
        return WifiAwareError.discoveryTimeout;
      case 'dataPathFailed':
        return WifiAwareError.dataPathFailed;
      case 'attachFailed':
        return WifiAwareError.attachFailed;
      case 'wifiOff':
        return WifiAwareError.wifiOff;
      default:
        return WifiAwareError.unknown;
    }
  }
}

/// A discovered peer via Wi-Fi Aware.
class WifiAwarePeer extends Equatable {
  /// Opaque identifier for the peer (not a MAC address).
  final String id;

  /// Service-specific info string provided during publish.
  final String? serviceInfo;

  /// Timestamp when this peer was discovered.
  final DateTime discoveredAt;

  const WifiAwarePeer({
    required this.id,
    this.serviceInfo,
    required this.discoveredAt,
  });

  factory WifiAwarePeer.fromMap(Map<dynamic, dynamic> map) {
    return WifiAwarePeer(
      id: (map['id'] as String?) ?? '',
      serviceInfo: map['serviceInfo'] as String?,
      discoveredAt: DateTime.fromMillisecondsSinceEpoch(
        (map['discoveredAt'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'serviceInfo': serviceInfo,
      'discoveredAt': discoveredAt.millisecondsSinceEpoch,
    };
  }

  @override
  List<Object?> get props => [id, serviceInfo];

  @override
  String toString() => 'WifiAwarePeer(id: $id, info: $serviceInfo)';
}

/// Immutable snapshot of Wi-Fi Aware state.
class WifiAwareState extends Equatable {
  /// Whether the device hardware supports Wi-Fi Aware (NAN).
  final bool isSupported;

  /// Whether Wi-Fi Aware is currently usable at runtime — i.e. the Wi-Fi radio
  /// is on. Distinct from [isSupported] (hardware capability): a supported
  /// device reports `isAvailable == false` while Wi-Fi is switched off.
  final bool isAvailable;

  /// Whether the device supports Wi-Fi Aware Pairing (NAN 4.0 / API 34+).
  final bool isAwarePairingSupported;

  /// Whether a Wi-Fi Aware session is currently attached.
  final bool isEnabled;

  /// Whether we are publishing a service.
  final bool isPublishing;

  /// Whether we are subscribing for services.
  final bool isSubscribing;

  /// Currently discovered peers.
  final List<WifiAwarePeer> peers;

  /// The peer we are connected to via data path, if any.
  final WifiAwarePeer? connectedPeer;

  /// Last error, if any.
  final WifiAwareError? lastError;

  /// Local NAN link-local IPv6 address (available after NAN data path established).
  final String? nanLocalIpv6;

  /// Peer NAN IPv6 address — client mode: host's NAN address for direct UDP.
  final String? nanPeerIpv6;

  /// Host mode: list of connected clients' NAN IPv6 addresses.
  final List<String> nanClientIpv6List;

  /// True once the native NAN socket / NWConnection is ready for data.
  final bool nanReady;

  /// Host and client: NAN peer ids with a live data path. A build whose native
  /// side does not send the key reports none.
  final List<String> nanLinkedPeerIds;

  const WifiAwareState({
    this.isSupported = false,
    this.isAvailable = false,
    this.isAwarePairingSupported = false,
    this.isEnabled = false,
    this.isPublishing = false,
    this.isSubscribing = false,
    this.peers = const [],
    this.connectedPeer,
    this.lastError,
    this.nanLocalIpv6,
    this.nanPeerIpv6,
    this.nanClientIpv6List = const [],
    this.nanReady = false,
    this.nanLinkedPeerIds = const [],
  });

  factory WifiAwareState.fromMap(Map<dynamic, dynamic> map) {
    final peersList = (map['peers'] as List<dynamic>?)
            ?.map((p) => WifiAwarePeer.fromMap(p as Map<dynamic, dynamic>))
            .toList() ??
        [];
    final connected = map['connectedPeer'] as Map<dynamic, dynamic>?;
    final error = map['lastError'] as String?;

    final nanClients = (map['nanClientIpv6List'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [];

    return WifiAwareState(
      isSupported: (map['isSupported'] as bool?) ?? false,
      isAvailable: (map['isAvailable'] as bool?) ?? false,
      isAwarePairingSupported:
          (map['isAwarePairingSupported'] as bool?) ?? false,
      isEnabled: (map['isEnabled'] as bool?) ?? false,
      isPublishing: (map['isPublishing'] as bool?) ?? false,
      isSubscribing: (map['isSubscribing'] as bool?) ?? false,
      peers: peersList,
      connectedPeer:
          connected != null ? WifiAwarePeer.fromMap(connected) : null,
      lastError: error != null ? WifiAwareError.fromString(error) : null,
      nanLocalIpv6: map['nanLocalIpv6'] as String?,
      nanPeerIpv6: map['nanPeerIpv6'] as String?,
      nanClientIpv6List: nanClients,
      nanReady: (map['nanReady'] as bool?) ?? false,
      nanLinkedPeerIds: (map['nanLinkedPeerIds'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const [],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'isSupported': isSupported,
      'isAvailable': isAvailable,
      'isAwarePairingSupported': isAwarePairingSupported,
      'isEnabled': isEnabled,
      'isPublishing': isPublishing,
      'isSubscribing': isSubscribing,
      'peers': peers.map((p) => p.toMap()).toList(),
      'connectedPeer': connectedPeer?.toMap(),
      'lastError': lastError?.name,
    };
  }

  WifiAwareState copyWith({
    bool? isSupported,
    bool? isAvailable,
    bool? isAwarePairingSupported,
    bool? isEnabled,
    bool? isPublishing,
    bool? isSubscribing,
    List<WifiAwarePeer>? peers,
    WifiAwarePeer? connectedPeer,
    WifiAwareError? lastError,
    String? nanLocalIpv6,
    String? nanPeerIpv6,
    List<String>? nanClientIpv6List,
    bool? nanReady,
    List<String>? nanLinkedPeerIds,
  }) {
    return WifiAwareState(
      isSupported: isSupported ?? this.isSupported,
      isAvailable: isAvailable ?? this.isAvailable,
      isAwarePairingSupported:
          isAwarePairingSupported ?? this.isAwarePairingSupported,
      isEnabled: isEnabled ?? this.isEnabled,
      isPublishing: isPublishing ?? this.isPublishing,
      isSubscribing: isSubscribing ?? this.isSubscribing,
      peers: peers ?? this.peers,
      connectedPeer: connectedPeer ?? this.connectedPeer,
      lastError: lastError ?? this.lastError,
      nanLocalIpv6: nanLocalIpv6 ?? this.nanLocalIpv6,
      nanPeerIpv6: nanPeerIpv6 ?? this.nanPeerIpv6,
      nanClientIpv6List: nanClientIpv6List ?? this.nanClientIpv6List,
      nanReady: nanReady ?? this.nanReady,
      nanLinkedPeerIds: nanLinkedPeerIds ?? this.nanLinkedPeerIds,
    );
  }

  @override
  List<Object?> get props => [
        isSupported,
        isAvailable,
        isAwarePairingSupported,
        isEnabled,
        isPublishing,
        isSubscribing,
        peers,
        connectedPeer,
        lastError,
        nanLocalIpv6,
        nanPeerIpv6,
        nanClientIpv6List,
        nanReady,
        nanLinkedPeerIds,
      ];

  @override
  String toString() =>
      'WifiAwareState(supported: $isSupported, available: $isAvailable, '
      'enabled: $isEnabled, '
      'pub: $isPublishing, sub: $isSubscribing, peers: ${peers.length}, '
      'connected: ${connectedPeer?.id}, error: ${lastError?.name})';
}
