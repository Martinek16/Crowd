import 'package:equatable/equatable.dart';
import 'discovered_room.dart';
import 'group_session.dart';

enum GroupConnectionStatus {
  disconnected,
  discovering,
  connecting,
  connected,
  error,
}

class GroupState extends Equatable {
  final GroupConnectionStatus status;
  final VisualizerRole role;
  final List<DiscoveredRoom> discoveredRooms;
  final GroupSession? session;
  final String? errorMessage;
  final double latencyMs;
  final double packetLoss;
  final int memberCount;
  final DateTime? hostingStartedAt;

  const GroupState({
    this.status = GroupConnectionStatus.disconnected,
    this.role = VisualizerRole.solo,
    this.discoveredRooms = const [],
    this.session,
    this.errorMessage,
    this.latencyMs = 0.0,
    this.packetLoss = 0.0,
    this.memberCount = 0,
    this.hostingStartedAt,
  });

  GroupState copyWith({
    GroupConnectionStatus? status,
    VisualizerRole? role,
    List<DiscoveredRoom>? discoveredRooms,
    GroupSession? session,
    String? errorMessage,
    double? latencyMs,
    double? packetLoss,
    int? memberCount,
    DateTime? hostingStartedAt,
  }) {
    return GroupState(
      status: status ?? this.status,
      role: role ?? this.role,
      discoveredRooms: discoveredRooms ?? this.discoveredRooms,
      session: session ?? this.session,
      errorMessage: errorMessage ?? this.errorMessage,
      latencyMs: latencyMs ?? this.latencyMs,
      packetLoss: packetLoss ?? this.packetLoss,
      memberCount: memberCount ?? this.memberCount,
      hostingStartedAt: hostingStartedAt ?? this.hostingStartedAt,
    );
  }

  @override
  List<Object?> get props => [
        status,
        role,
        discoveredRooms,
        session,
        errorMessage,
        latencyMs,
        packetLoss,
        memberCount,
        hostingStartedAt,
      ];
}
