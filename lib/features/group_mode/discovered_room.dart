import 'dart:io' show InternetAddress, InternetAddressType;

import '../../common/models.dart';

/// How a sighting of a room says its host can be reached, worst first.
enum RoomRoute {
  /// No address (BLE, or a Bonjour advert without one): broadcast only, which
  /// an iPhone signed with a free Apple ID cannot send.
  none,

  /// A Wi-Fi Aware peer id: works without a router, but thinned messages.
  nan,

  /// An IPv4 the host announced over Bonjour/NSD.
  announced,

  /// The IPv4 the host's own beacon came from: proven to work right now.
  heard,
}

class DiscoveredRoom extends Group {
  final String roomId;
  final String hostAddress;
  final int port;
  final bool isListable;
  final DateTime lastSeen;
  final Map<String, String> txtData;

  /// True = NAN peer (hostAddress is a NAN peer ID — use NAN message for join).
  /// False = mDNS/WiFi peer (hostAddress is a real IP — use UDP unicast for join).
  final bool isNanPeer;

  /// [hostAddress] is the source of a packet from the host, not a claim.
  final bool isHeard;

  /// When [hostAddress] was last confirmed. [lastSeen] also moves when the same
  /// room is heard on another channel.
  final DateTime routeSeen;

  /// The same host as a Wi-Fi Aware peer while a LAN address is the better way
  /// in. A join that got no answer tries this one.
  final DiscoveredRoom? nanPeer;

  DiscoveredRoom({
    required this.roomId,
    required super.name,
    required this.hostAddress,
    required this.port,
    required bool isLocked,
    required this.isListable,
    required this.lastSeen,
    this.txtData = const {},
    this.isNanPeer = true,
    this.isHeard = false,
    DateTime? routeSeen,
    this.nanPeer,
  }) : routeSeen = routeSeen ?? lastSeen,
       super(
         id: roomId,
         memberCount: 1,
         isActive: true,
         isLocked: isLocked,
       );

  RoomRoute get route {
    if (hostAddress.isEmpty) return RoomRoute.none;
    if (isNanPeer) return RoomRoute.nan;
    // The UDP socket is IPv4 only: an IPv6 address is no way in.
    if (InternetAddress.tryParse(hostAddress)?.type !=
        InternetAddressType.IPv4) {
      return RoomRoute.none;
    }
    return isHeard ? RoomRoute.heard : RoomRoute.announced;
  }

  /// This room after [next], another sighting of the same one.
  ///
  /// One host is heard on several channels at once. The last one used to win
  /// whole, so a Bluetooth sighting without an address, or an iPhone's dead
  /// Wi-Fi Aware id, replaced a good LAN address every few seconds. Now the
  /// name, colours and guest count come from the newest announcement (`v`), the
  /// address from the best way in that is not older than [ttl]; between equals
  /// the latest wins, so a host that moved is followed.
  DiscoveredRoom seenAgain(DiscoveredRoom next, Duration ttl) {
    int rev(DiscoveredRoom r) => int.tryParse(r.txtData['v'] ?? '') ?? 0;
    final info = rev(next) >= rev(this) ? next : this;
    final cutoff = next.lastSeen.subtract(ttl);
    var way = next;
    var nan = next.route == RoomRoute.nan ? next : null;
    for (final r in [this, ?nanPeer]) {
      if (r.routeSeen.isBefore(cutoff)) continue;
      if (r.route.index > way.route.index) way = r;
      if (r.route == RoomRoute.nan) nan ??= r;
    }
    return DiscoveredRoom(
      roomId: next.roomId,
      name: info.name,
      hostAddress: way.hostAddress,
      port: way.port,
      isLocked: info.isLocked,
      isListable: info.isListable,
      isNanPeer: way.isNanPeer,
      isHeard: way.isHeard,
      lastSeen: next.lastSeen,
      routeSeen: way.routeSeen,
      nanPeer: way.isNanPeer ? null : nan,
      txtData: info.txtData,
    );
  }

  DiscoveredRoom copyWith({
    DateTime? lastSeen,
    Map<String, String>? txtData,
    String? hostAddress,
  }) {
    return DiscoveredRoom(
      roomId: roomId,
      name: name,
      hostAddress: hostAddress ?? this.hostAddress,
      port: port,
      isLocked: isLocked,
      isListable: isListable,
      isNanPeer: isNanPeer,
      isHeard: isHeard,
      lastSeen: lastSeen ?? this.lastSeen,
      txtData: txtData ?? this.txtData,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DiscoveredRoom &&
          runtimeType == other.runtimeType &&
          roomId == other.roomId &&
          hostAddress == other.hostAddress;

  @override
  int get hashCode => Object.hash(roomId, hostAddress);
}
