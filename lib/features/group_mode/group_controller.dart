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

  // Bumped by every start and stop. stop() is called from dispose() without
  // await, so a start can begin while it is still running; the stop then
  // must not wipe the new session's state or subscription.
  int _gen = 0;

  /// A room whose host has not been heard for this long is gone. Hosts beacon
  /// every 2 s over UDP and the repository re-stamps NAN rooms every 3 s, so
  /// 8 s is four missed beacons — same window as the Group Mode list.
  static const Duration roomTtl = Duration(seconds: 8);
  Timer? _pruneTimer;

  /// [rooms] without the ones last seen more than [roomTtl] before [now].
  static List<DiscoveredRoom> withoutStale(
    List<DiscoveredRoom> rooms,
    DateTime now,
  ) {
    final cutoff = now.subtract(roomTtl);
    return rooms.where((r) => !r.lastSeen.isBefore(cutoff)).toList();
  }

  /// [next] as it should replace [old]: when [next] is an older announcement of
  /// the same room (a channel that was not updated mid-show), the newer name,
  /// colours and guest count are kept and only the address and time move on.
  static DiscoveredRoom newestAnnouncement(
    DiscoveredRoom old,
    DiscoveredRoom next,
  ) {
    int rev(DiscoveredRoom r) => int.tryParse(r.txtData['v'] ?? '') ?? 0;
    if (rev(next) >= rev(old)) return next;
    return DiscoveredRoom(
      roomId: next.roomId,
      name: old.name,
      hostAddress: next.hostAddress,
      port: next.port,
      isLocked: next.isLocked,
      isListable: next.isListable,
      isNanPeer: next.isNanPeer,
      lastSeen: next.lastSeen,
      txtData: old.txtData,
    );
  }

  /// Host: keep the announced name and colours in step with the running show.
  void updateHostShow({String? name, int? paletteIndex, String? colors}) =>
      _repository.updateHostShow(
        name: name,
        paletteIndex: paletteIndex,
        colors: colors,
      );

  /// The room list used to be append-only: Home's nearby card kept showing a
  /// host that had stopped (and joined into it on tap) until Home was left.
  void _pruneStaleRooms() {
    final rooms = state.discoveredRooms;
    final kept = withoutStale(rooms, DateTime.now());
    if (kept.length != rooms.length) {
      state = state.copyWith(discoveredRooms: kept);
    }
  }

  GroupController(this._repository) : super(const GroupState());

  Future<void> startDiscovery() async {
    _gen++;
    try {
      state = state.copyWith(status: GroupConnectionStatus.discovering);

      // Listen for discovered rooms and update state
      await _discoverySubscription?.cancel();
      _discoverySubscription = _repository.discoveredRooms.listen((room) {
        final currentRooms = List<DiscoveredRoom>.from(state.discoveredRooms);
        final index = currentRooms.indexWhere((r) => r.roomId == room.roomId);
        if (index >= 0) {
          currentRooms[index] = newestAnnouncement(currentRooms[index], room);
        } else {
          currentRooms.add(room);
        }
        state = state.copyWith(discoveredRooms: currentRooms);
      });

      _pruneTimer?.cancel();
      _pruneTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _pruneStaleRooms(),
      );

      await _repository.startDiscovery();
    } catch (e) {
      _pruneTimer?.cancel();
      _pruneTimer = null;
      await _discoverySubscription?.cancel();
      _discoverySubscription = null;
      state = state.copyWith(
        status: GroupConnectionStatus.error,
        errorMessage: e.toString(),
      );
    }
  }

  /// Non-destructive discovery refresh: re-polls subnets/NAN/BLE without
  /// tearing down the live room stream or active NAN session unless requested.
  Future<void> refreshDiscovery({bool resubscribeNan = false}) async {
    if (_discoverySubscription == null || !_repository.isClientDiscovering) {
      await startDiscovery();
      return;
    }
    try {
      await _repository.refreshDiscovery(resubscribeNan: resubscribeNan);
    } catch (e) {
      AppLogger.w('GroupController', 'refreshDiscovery failed: $e');
    }
  }

  Future<void> startHosting(GroupSession session) async {
    _gen++;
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
    // Start the repository stop first, synchronously: it registers the
    // in-flight stop that the next startDiscovery/startHosting waits for. Awaiting
    // the cancels first left a window where a start in the same turn ran
    // unserialised.
    final gen = ++_gen;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    final repoStop = _repository.stop();
    final discovery = _discoverySubscription;
    final members = _memberCountSubscription;
    _discoverySubscription = null;
    _memberCountSubscription = null;
    await discovery?.cancel();
    await members?.cancel();
    await repoStop;
    if (gen == _gen) {
      state = const GroupState(status: GroupConnectionStatus.disconnected);
    }
  }

  @override
  void dispose() {
    _pruneTimer?.cancel();
    super.dispose();
  }
}
