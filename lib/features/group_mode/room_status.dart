/// issue-100: what a room actually did on the radio, for the session log.
///
/// Today a host session tells the telemetry only `role = host` and the peak
/// member count, so "the room was open and nobody came" cannot be told apart
/// from "the room was never visible". This records, per hosting / discovery
/// run, which channels came up and how long it took:
///
/// - host: whether the room is public, whether Wi-Fi Aware published, which
///   BLE path ran (Android hotspot, iOS peripheral, or skipped because the host
///   is on Wi-Fi), and the time from `startHosting` to the last channel up;
/// - guest: the channel that showed the first room and how long after the
///   discovery start that was.
///
/// Pure Dart, time injected. The visualizer writes [toMap] once as the `room`
/// event, behind `sync_tel_enabled` (the group-telemetry switch), so nothing
/// changes for anyone until that flag is on. Values never contain a room id,
/// name or address.
class RoomStatus {
  int? _hostStartMs;
  int? _hostReadyMs;
  bool? public;

  /// 'unsupported' | 'off' (radio off / attach failed) | 'published' | 'failed'
  String? nan;

  /// 'hotspot' | 'hotspot_failed' | 'peripheral' | 'skipped_on_wifi'
  String? ble;

  /// issue-110 LAN Bonjour bridge: 'published' | 'published_noip' | 'failed';
  /// null when `net_lan_direct_enabled` is off.
  String? mdns;

  int? _discoveryStartMs;

  /// 'udp' | 'nan' | 'ble' | 'mdns' — the channel of the first room seen
  String? seenVia;
  int? seenAfterMs;
  int roomsSeen = 0;
  final Set<String> _roomIds = {};

  /// Room ids come from unauthenticated LAN announces: the set is capped so a
  /// spoofing peer cannot grow it; `rooms` then reads "at least [maxRooms]".
  static const int maxRooms = 64;

  void hostStarted(int nowMs, {required bool isPublic}) {
    _hostStartMs = nowMs;
    _hostReadyMs = null;
    public = isPublic;
    nan = null;
    ble = null;
    mdns = null;
  }

  /// Called after every channel step; the last call marks the room ready.
  void hostChannelsUp(int nowMs) {
    if (_hostStartMs != null) _hostReadyMs = nowMs;
  }

  void discoveryStarted(int nowMs) {
    // Re-entering discovery (refresh, back to Home) keeps the first sighting.
    _discoveryStartMs ??= nowMs;
  }

  void roomSeen(String roomId, String channel, int nowMs) {
    if (_roomIds.length >= maxRooms && !_roomIds.contains(roomId)) return;
    if (!_roomIds.add(roomId)) return;
    roomsSeen = _roomIds.length;
    if (seenVia != null) return;
    seenVia = channel;
    final start = _discoveryStartMs;
    if (start != null && nowMs >= start) seenAfterMs = nowMs - start;
  }

  /// Clear the guest side (a new discovery run after leaving a room).
  void resetDiscovery() {
    _discoveryStartMs = null;
    seenVia = null;
    seenAfterMs = null;
    roomsSeen = 0;
    _roomIds.clear();
  }

  /// The host side only. The repository outlives a session, so a guest's
  /// discovery must never show up in a host session (and the other way round).
  Map<String, Object?> hostMap() {
    final start = _hostStartMs;
    final ready = _hostReadyMs;
    return {
      if (public != null) 'pub': public! ? 1 : 0,
      'nan': ?nan,
      'ble': ?ble,
      'mdns': ?mdns,
      if (start != null && ready != null && ready >= start)
        'up_ms': ready - start,
    };
  }

  /// The guest side only. `seen_ms` counts from the first discovery start of
  /// this run (Home may sit idle first), not from the join tap.
  Map<String, Object?> guestMap() => {
    'seen': ?seenVia,
    'seen_ms': ?seenAfterMs,
    if (roomsSeen > 0) 'rooms': roomsSeen,
  };

  Map<String, Object?> toMap({required bool host}) =>
      host ? hostMap() : guestMap();
}
