import '../../common/models.dart';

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
  }) : super(
          id: roomId,
          memberCount: 1,
          isActive: true,
          isLocked: isLocked,
        );

  DiscoveredRoom copyWith({
    DateTime? lastSeen,
    Map<String, String>? txtData,
  }) {
    return DiscoveredRoom(
      roomId: roomId,
      name: name,
      hostAddress: hostAddress,
      port: port,
      isLocked: isLocked,
      isListable: isListable,
      isNanPeer: isNanPeer,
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
