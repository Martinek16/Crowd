import '../group_mode/discovered_room.dart';

/// What the Home "nearby" tile is currently saying.
enum NearbyState {
  /// Android has not granted the NAN/BLE permissions. Home asks once on its
  /// own when it opens; once that was denied, tapping the tile asks again.
  /// iOS never reaches this state — `ensureNanBle` is a no-op there.
  permissionNeeded,

  /// No IPv4 interface and nothing discovered. Distinct from [searching] only
  /// so the copy can tell the user the one thing that might fix it.
  noNetwork,

  /// Discovery is running and has found nothing yet.
  searching,

  /// Exactly one joinable room. Tapping joins it — but only once the list has
  /// held still, see [canJoinDirectly]; before that the tap does nothing.
  one,

  /// Two or more joinable rooms. Tapping opens the picker page.
  many,

  /// The user already joined a show, returned to Home, and that same show is
  /// still active nearby. Tapping rejoins directly with one tap.
  rejoin,
}

/// The decision logic behind the Home nearby tile.
///
/// Deliberately free of Flutter, platform channels and wall-clock reads: the
/// widget owns the plumbing (permission probe, connectivity probe, discovery
/// subscription, lifecycle) and feeds the results in, while every rule that
/// could be wrong lives here where a test can drive it. `nowMs` is injected for
/// the same reason the DSP modules inject it.
///
/// Two rules exist purely to stop a mistap:
///  - a one-room list must hold still for [settleMs] before a tap joins it, so
///    a room appearing under a descending finger cannot hijack the tap;
///  - any accepted tap locks the tile for [debounceMs], so a double tap cannot
///    push two routes.
class HomeNearbyController {
  /// How long the room list must be unchanged before a single room becomes a
  /// direct-join target.
  static const int settleMs = 1000;

  /// Dead time after an accepted tap.
  static const int debounceMs = 600;

  bool _permissionGranted = false;
  bool _hasNetwork = true;

  List<DiscoveredRoom> _rooms = const [];
  Set<String> _roomIds = const {};
  int _lastChangeMs = 0;
  int? _lastAcceptedTapMs;
  String? _lastJoinedRoomId;

  /// Joinable rooms, in discovery order. Private rooms are already filtered
  /// out and the order is never re-sorted, which is what lets the sheet stay
  /// live without a row moving under the user's finger.
  List<DiscoveredRoom> get rooms => _rooms;

  void setPermissionGranted(bool value) => _permissionGranted = value;

  void setHasNetwork(bool value) => _hasNetwork = value;

  /// Tracks the room the user most recently joined so Home can offer a 1-tap
  /// Rejoin if that room is still active.
  void setLastJoinedRoomId(String? roomId) =>
      _lastJoinedRoomId = _normalizeRoomKey(roomId);

  static String? _normalizeRoomKey(String? raw) {
    final trimmed = raw?.trim().toUpperCase();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.startsWith('ROOM_') ? trimmed.substring(5) : trimmed;
  }

  /// The still-active room matching [_lastJoinedRoomId], if any.
  DiscoveredRoom? get rejoinRoom {
    final target = _lastJoinedRoomId;
    if (target == null) return null;
    for (final room in _rooms) {
      if (_normalizeRoomKey(room.roomId) == target) return room;
    }
    return null;
  }

  /// Feed the latest discovery snapshot in.
  ///
  /// Stability is keyed on the set of room IDs, not on the room objects: hosts
  /// re-broadcast every beacon, so `lastSeen` and `members` move constantly and
  /// object equality would reset the settle window forever.
  void updateRooms(List<DiscoveredRoom> all, {required int nowMs}) {
    // A locked show (only an old host can still be one: the PIN left the host
    // UI on 2026-09-28) cannot be joined without a PIN the app no longer asks
    // for, so it is not offered. Its QR still opens the normal join.
    final visible = all
        .where((r) => r.isListable && !r.isLocked)
        .toList(growable: false);
    final ids = visible.map((r) => r.roomId).toSet();

    _rooms = visible;
    if (ids.length != _roomIds.length || !ids.containsAll(_roomIds)) {
      _roomIds = ids;
      _lastChangeMs = nowMs;
    }
  }

  NearbyState get state {
    if (rejoinRoom != null) return NearbyState.rejoin;
    // A visible room outranks both "can't search" states: the permission only
    // gates NAN (UDP finds rooms without it) and NAN reaches peers with no
    // IPv4 at all, so either message would contradict what is on screen.
    if (_rooms.length >= 2) return NearbyState.many;
    if (_rooms.length == 1) return NearbyState.one;
    if (!_permissionGranted) return NearbyState.permissionNeeded;
    if (!_hasNetwork) return NearbyState.noNetwork;
    return NearbyState.searching;
  }

  /// True when a tap should join the single room outright instead of opening
  /// the sheet.
  bool canJoinDirectly({required int nowMs}) =>
      _rooms.length == 1 && nowMs - _lastChangeMs >= settleMs;

  /// Claim the tap. Returns false when it lands inside the dead time after a
  /// previous accepted tap, in which case the caller must do nothing.
  bool acceptTap({required int nowMs}) {
    final last = _lastAcceptedTapMs;
    if (last != null && nowMs - last < debounceMs) return false;
    _lastAcceptedTapMs = nowMs;
    return true;
  }

  /// Phones in a room, as advertised by its beacon.
  ///
  /// A beacon with no (or a junk) `members` field still has a host behind it,
  /// so the floor is 1 — "0 phones" would be a lie about a live room.
  static int phonesIn(DiscoveredRoom room) {
    final n = int.tryParse(room.txtData['members'] ?? '') ?? 0;
    return n > 0 ? n : 1;
  }

  /// Drop all evidence. Called when discovery is paused, so a stale room list
  /// cannot survive a trip to another screen and be tapped on return.
  void reset() {
    _rooms = const [];
    _roomIds = const {};
    _lastChangeMs = 0;
    _lastAcceptedTapMs = null;
  }
}

/// Adaptive discovery retry cadence for Home's "nearby" search.
///
/// Bursts every [fastIntervalMs] during the first [fastWindowMs] so hosts
/// coming up right after the guest are discovered quickly, then relaxes to
/// [steadyIntervalMs]. Full NAN resubscribes are spaced by
/// [nanFullResubscribeEveryMs] so passive NAN sessions aren't torn down on
/// every fast UDP/BLE poll. When [enabled] is false (`net_fast_discovery_enabled=0`),
/// falls back to [legacyIntervalMs] (20 s).
class DiscoveryRescanSchedule {
  static const int fastIntervalMs = 4000;
  static const int fastWindowMs = 32000;
  static const int steadyIntervalMs = 12000;
  static const int legacyIntervalMs = 20000;
  static const int nanFullResubscribeEveryMs = 16000;

  bool enabled = true;
  int _startedAtMs = -1;
  int _lastNanResubscribeMs = -1;

  void start(int nowMs) {
    _startedAtMs = nowMs;
    _lastNanResubscribeMs = nowMs;
  }

  void reset() {
    _startedAtMs = -1;
    _lastNanResubscribeMs = -1;
  }

  Duration nextDelay(int nowMs) {
    if (!enabled) return const Duration(milliseconds: legacyIntervalMs);
    if (_startedAtMs < 0 || nowMs - _startedAtMs < fastWindowMs) {
      return const Duration(milliseconds: fastIntervalMs);
    }
    return const Duration(milliseconds: steadyIntervalMs);
  }

  bool shouldFullNanResubscribe(int nowMs) {
    if (!enabled) return true;
    return _lastNanResubscribeMs < 0 ||
        nowMs - _lastNanResubscribeMs >= nanFullResubscribeEveryMs;
  }

  void markNanResubscribed(int nowMs) {
    _lastNanResubscribeMs = nowMs;
  }
}
