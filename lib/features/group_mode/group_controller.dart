import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'group_state.dart';
import 'group_repository.dart';
import 'group_session.dart';
import 'discovered_room.dart';
import '../../core/logger.dart';

class GroupController extends StateNotifier<GroupState> {
  final GroupRepository _repository;
  StreamSubscription<DiscoveredRoom>? _discoverySubscription;
  StreamSubscription<int>? _memberCountSubscription;

  GroupController(this._repository) : super(const GroupState());

  Future<void> startDiscovery() async {
    try {
      state = state.copyWith(status: GroupConnectionStatus.discovering);

      // Listen for discovered rooms and update state
      await _discoverySubscription?.cancel();
      _discoverySubscription = _repository.discoveredRooms.listen((room) {
        final currentRooms = List<DiscoveredRoom>.from(state.discoveredRooms);
        final index = currentRooms.indexWhere((r) => r.roomId == room.roomId);
        if (index >= 0) {
          currentRooms[index] = room;
        } else {
          currentRooms.add(room);
        }
        state = state.copyWith(discoveredRooms: currentRooms);
      });

      await _repository.startDiscovery();
    } catch (e) {
      state = state.copyWith(
        status: GroupConnectionStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> startHosting(GroupSession session) async {
    try {
      state = state.copyWith(
        status: GroupConnectionStatus.connecting,
        role: VisualizerRole.host,
        session: session,
      );
      await _repository.startHosting(session);

      // Subscribe to member count changes
      await _memberCountSubscription?.cancel();
      _memberCountSubscription = _repository.memberCountStream.listen((count) {
        state = state.copyWith(memberCount: count);
      });

      state = state.copyWith(
        status: GroupConnectionStatus.connected,
        hostingStartedAt: DateTime.now(),
        memberCount: 1,
      );
    } catch (e) {
      state = state.copyWith(
        status: GroupConnectionStatus.error,
        errorMessage: e.toString(),
      );
      AppLogger.e('GroupController', 'Error starting host', e);
    }
  }

  /// Client: send a join request to a discovered room.
  void joinRoom(DiscoveredRoom room, {String? pin}) {
    state = state.copyWith(
      status: GroupConnectionStatus.connecting,
      role: VisualizerRole.client,
    );
    _repository.sendJoinRequest(room, pin: pin);
  }

  /// Client: join by event code.
  /// [method]: 'qr' = scanned QR code, 'code' = manually typed.
  void joinByCode(String eventCode, {String? pin, String method = 'code'}) {
    state = state.copyWith(
      status: GroupConnectionStatus.connecting,
      role: VisualizerRole.client,
    );
    _repository.sendJoinRequestByCode(eventCode, pin: pin, method: method);
  }

  Future<void> stop() async {
    await _discoverySubscription?.cancel();
    _discoverySubscription = null;
    await _memberCountSubscription?.cancel();
    _memberCountSubscription = null;
    await _repository.stop();
    state = const GroupState(status: GroupConnectionStatus.disconnected);
  }
}
