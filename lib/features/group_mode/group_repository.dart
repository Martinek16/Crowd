import '../../audio/basic_show_link.dart';
import '../../audio/session_clock.dart';
import '../../audio/audio_analyzer.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show visibleForTesting;
import '../../core/udp_transport.dart';
import '../../core/binary_protocol.dart';
import '../../core/logger.dart';
import '../../core/analytics.dart';
import '../../core/device/device_avatar.dart';
import '../../core/connectivity_checker.dart';
import '../../core/supabase_service.dart';
import '../../audio/time_sync.dart';
import '../../platform/channels/wifi_aware_channel.dart';
import '../../platform/channels/ble_channel.dart';
import '../../domain/models/wifi_aware_state.dart';
import 'discovered_room.dart';
import 'group_session.dart';
import 'guest_roster.dart';
import 'join_ack_codec.dart';
import 'room_status.dart';

/// A guest who is waiting for host approval to join.
class PendingApproval {
  final String id;
  final BinaryPacket packet;

  /// Human-readable label — source IP or NAN peer ID.
  final String displayName;
  final DateTime arrivedAt;

  const PendingApproval({
    required this.id,
    required this.packet,
    required this.displayName,
    required this.arrivedAt,
  });
}

/// Transport abstraction for group sync.
///
/// Data path priority (best → fallback):
///   1. NAN message  — join handshake, works immediately after NAN discovery, no router.
///   2. NAN UDP      — sync ticks after NAN data path established, no router (Android 10+).
///   3. UDP unicast  — to known client IPs, requires shared LAN / router.
///   4. UDP broadcast — fallback, requires router.
class GroupRepository {
  final UdpTransport _transport;
  final WifiAwareChannel _wifiAware;
  final BleChannel _ble;

  // Discovery stream (for nearby UI)
  final StreamController<DiscoveredRoom> _discoveryController =
      StreamController.broadcast();

  // Merged packets stream (UDP + NAN) — exposed to callers
  final StreamController<BinaryPacket> _mergedController =
      StreamController.broadcast();

  StreamSubscription<BinaryPacket>?
  _packetSubscription; // host UDP join handling
  StreamSubscription<BinaryPacket>? _udpMergeSubscription; // UDP → merged
  StreamSubscription<BinaryPacket>?
  _announceRxSubscription; // client: UDP roomAnnounce → discovered room
  StreamSubscription<Map<dynamic, dynamic>>? _nanDataSubscription;
  StreamSubscription<WifiAwareState>? _wifiAwareSubscription;
  StreamSubscription<BleHotspotInfo>? _bleSubscription;
  StreamSubscription<BleIosHostInfo>? _bleIosHostSubscription; // Sprint 6

  // Host state
  GroupSession? _hostSession;

  /// ts2 dark-launch gate: reply to timeSyncPing probes only when the remote
  /// config enables two-way clock sync for this app version. Set by
  /// VisualizerScreen after the config fetch (same flag gates client pings).
  bool timeSyncPongEnabled = false;
  bool _showStarted = false; // true once visualization (live phase) is running
  int _currentPhase =
      0; // authoritative show phase: 0=waiting,1=live,2=ended,3=paused

  // Known UDP client addresses (for unicast sync)
  final List<InternetAddress> _clientAddresses = [];

  // NAN state (updated from WifiAwareState stream)
  String? _nanPeerIpv6; // client: host's NAN IPv6
  List<String> _nanClientIpv6List = []; // host: client NAN IPv6 addresses

  // NAN attach/recovery tracking. _nanAvailable mirrors the radio being usable
  // (set true once start() attaches, cleared when the radio goes off). The
  // state-change listener re-runs the NAN attach when it transitions back to
  // available. _clientDiscovering marks an active client discovery session so
  // recovery knows whether to re-subscribe or re-publish.
  bool _nanAvailable = false;
  bool _clientDiscovering = false;
  bool _nanWarningEmitted = false;
  // Guards against overlapping re-attach: multiple ACTION_WIFI_AWARE_STATE_CHANGED
  // broadcasts can fire before an in-flight _startHostNan/_startClientNan sets
  // _nanAvailable, which would trigger duplicate publish/subscribe sessions.
  bool _nanStarting = false;

  // Client: host NAN peer ID stored after JOIN_ACK for data path + reconnect
  String? _hostNanPeerId;

  // Sprint 1: NAN-joined peer IDs for message fallback (clients without data path)
  final Set<String> _nanJoinedPeerIds = {};
  // Peers with a live NAN data path (native state). Joined peers outside this
  // set get sync over NAN messages.
  Set<String> _nanLinkedPeerIds = {};

  // issue-12 B arm `nan_data_path_enabled`: request a per-peer NAN data path
  // (host on accept, guest on JOIN_ACK). Read once per startHosting /
  // startDiscovery so a session never changes transport halfway.
  final bool Function() _nanDataPathEnabled;

  /// The flag as it reads now — what the next session would use. The host's
  /// Setup page reads it to say which link tier a show without Wi-Fi gets.
  bool get nanDataPathEnabled => _nanDataPathEnabled();
  bool _nanDataPath = false;
  int _lastNanMsgSyncMs = 0;
  static const int _nanMsgSyncIntervalMs = 200; // 5 Hz max for NAN messages

  // Unicast fan-out cap for sync ticks. Above this many UDP clients the host
  // rotates: each tick unicasts to 12 of them, or a quarter if that is more
  // (round-robin), while the broadcast still goes out EVERY tick and clients
  // dedupe by sequence, so the host send loop stops scaling linearly with N
  // (at 50 clients × 30 Hz the full loop is ~1500 packets/s from one phone —
  // the dominant capacity cost). An iPhone signed with a free Apple ID neither
  // sends nor hears broadcast, so the unicast copy is all it gets: a tick that
  // changes the light ([_changesLight]) goes to everyone. Control packets
  // (settings, showPhase, heartbeat, audience) always get full fan-out too:
  // they are low-rate and must not be thinned.
  static const int _unicastRotateThreshold = 12;
  int _unicastRotation = 0;
  int _lastTickLook = 0;

  /// A tick that starts a beat (byte 60) or moves the shown colour or torch
  /// (byte 75, [decodeSyncTickByte75]). A guest that misses it changes late.
  bool _changesLight(Uint8List tick) {
    final look = tick.length > 75 ? tick[75] : 0;
    final changed = look != _lastTickLook || (tick.length > 60 && tick[60] == 1);
    _lastTickLook = look;
    return changed;
  }

  // Member count stream — emits whenever memberCount changes
  final StreamController<int> _memberCountController =
      StreamController<int>.broadcast();

  // iOS pre-dialog: emits SSID just before NEHotspotConfiguration dialog appears.
  // UI should show an informational message so the system dialog doesn't surprise the user.
  final StreamController<String> _hotspotJoinPendingController =
      StreamController<String>.broadcast();

  // Human-readable, non-fatal network warnings surfaced to the UI so transport
  // failures (e.g. Wi-Fi Aware unavailable because the radio is off) are visible
  // instead of dying in a log line.
  final StreamController<String> _networkWarningController =
      StreamController<String>.broadcast();

  // Approval queue — populated when session.requireApproval == true
  final List<PendingApproval> _pendingApprovals = [];
  final StreamController<List<PendingApproval>> _pendingApprovalController =
      StreamController<List<PendingApproval>>.broadcast();
  int _approvalIdCounter = 0;

  // Join rate limit, accepted/known guests, last-seen and pruning (45 s).
  final JoinRateLimiter _joinLimiter = JoinRateLimiter();
  final GuestRoster _roster = GuestRoster();

  // Approval queue expiry timer — runs every 60 s while hosting.
  // Pending approvals older than 5 minutes are auto-rejected so the queue
  // never accumulates stale requests from guests who already left.
  Timer? _approvalExpiryTimer;
  static const Duration _approvalTimeout = Duration(minutes: 5);

  // Prune check for guests that went dark (see [GuestRoster.pruneAfterMs]).
  Timer? _clientTimeoutTimer;
  static const Duration _clientTimeoutCheckInterval = Duration(seconds: 30);

  // Presence beacon timer (host mode). Broadcasts a roomAnnounce packet over UDP
  // so guests on the same LAN auto-discover the room without scanning a QR code,
  // even when Wi-Fi Aware is unavailable (e.g. iOS host or NAN-unsupported phone).
  Timer? _announceTimer;
  static const Duration _announceInterval = Duration(seconds: 1);

  // Host heartbeat timer (host mode). Sends a heartbeat to all connected guests
  // for the entire hosting lifetime — independent of the visualizer screen — so
  // guests never falsely time out while the host is in the setup/lobby screen
  // between shows. Previously the only host→guest keepalive lived in the
  // visualizer, so leaving the visualizer (triple-tap back to setup) made every
  // guest hit the 5 s timeout and show a false "Host disconnected".
  Timer? _hostHeartbeatTimer;
  static const Duration _hostHeartbeatInterval = Duration(seconds: 2);

  static const int _nanPort = 4445;

  Timer? _nanRoomRefreshTimer;
  static const Duration _nanRoomRefreshEvery = Duration(seconds: 3);

  final BasicShowLink basicLink = BasicShowLink();
  Timer? _basicTimer;
  String? _basicHostAddress;

  // issue-29: dark-launch flag `net_low_latency_enabled` (default OFF).
  // Gates: (1) client->host UDP unicast + broadcast fallback, (2) socket-level
  // `receivedAtMs` timestamp consumption in TimeSync/ClockSync, and (3) API 33+
  // NAN Instant Communication Mode during publish/subscribe.
  final bool Function() _netLowLatencyEnabled;
  bool _netLowLatency = false;
  bool get netLowLatency => _netLowLatency;

  // issue-90: dark-launch flags (default OFF) for Android 10+ LocalOnlyHotspot
  // joining via WifiNetworkSpecifier and embedding hotspot creds in QR #s=&p=.
  final bool Function() _androidHotspotJoinEnabled;
  final bool Function() _qrHotspotEnabled;
  bool get qrHotspotEnabled => _qrHotspotEnabled();

  // issue-110: dark-launch flag `net_lan_direct_enabled` (default OFF).
  // An iPhone signed with a free Apple ID has no multicast entitlement, so it
  // can neither send nor receive UDP broadcast (Apple TN "Local Network
  // Privacy FAQ-3"): the room beacon, the broadcast JOIN and the broadcast
  // JOIN_ACK all vanish, and a free-account iPhone never finds or joins a
  // room even on a shared Wi-Fi. Bonjour for a declared service type and UDP
  // unicast need no entitlement. With the flag on:
  //   1. host and guest run the Bonjour/NSD bridge independent of Wi-Fi
  //      Aware (before, Android only advertised it after a NAN publish
  //      succeeded, so a phone without NAN was invisible to an iPhone);
  //   2. the host writes its LAN IPv4 into the TXT record (`ip`), because the
  //      iOS browser reports a service, not an address;
  //   3. a guest that knows the host's IPv4 sends heartbeats, pings and
  //      rejoins by unicast too (broadcast stays as the fallback).
  // Host->guest already unicasts to every joined guest. Paid-account and
  // Android builds are unaffected apart from one extra unicast per packet.
  final bool Function() _lanDirectEnabled;
  bool _lanDirect = false;
  bool get lanDirect => _lanDirect;

  /// Rooms found over Bonjour/NSD, by uppercase room id, with the time of
  /// the last native sighting. The browsers report a service once (Android
  /// resolves it once; iOS fires on change), so the room TTL in
  /// `GroupController` would drop a live room after 8 s. Discovery re-stamps
  /// rooms seen within [_mdnsRoomMaxAgeMs], and restarts the native browse
  /// about every 9 s (and on every `refreshDiscovery`), which re-reports
  /// every live service.
  final Map<String, ({DiscoveredRoom room, int seenMs})> _mdnsRooms = {};
  static const int _mdnsRoomMaxAgeMs = 20000;
  static const int _maxMdnsRooms = 16;
  int _mdnsBrowseTicks = 0;

  /// Host: this phone's LAN IPv4 for the Bonjour TXT record. Injected by
  /// tests; production reads the network interfaces.
  final Future<String?> Function() _localLanIpv4;

  ({String ssid, String passphrase})? _activeHotspotCredentials;
  ({String ssid, String passphrase})? get activeHotspotCredentials =>
      _activeHotspotCredentials;
  final StreamController<({String ssid, String passphrase})?>
  _hotspotCredentialsController = StreamController.broadcast();
  Stream<({String ssid, String passphrase})?> get hotspotCredentialsStream =>
      _hotspotCredentialsController.stream;

  // Bounded cache of BLE-discovered hotspot credentials keyed by uppercase
  // roomId so explicit joins on Android 10+ use them without triggering
  // unsolicited OS Wi-Fi picker dialogs during passive Home discovery.
  final Map<String, ({String ssid, String passphrase})> _bleHotspotByRoomId =
      {};
  static const int _maxCachedBleHotspots = 16;

  // Count of UDP packets observed during the current discovery/join attempt so
  // timeouts can detect router client isolation (has Wi-Fi, 0 UDP RX).
  int _udpRxCount = 0;
  int get udpRxCount => _udpRxCount;

  // Client: known host IPv4 address for direct UDP unicast (populated from
  // startBasicClient, sendJoinRequest, updateHostAddress, or room-verified
  // UDP joinAck).
  InternetAddress? _hostUdpAddress;
  String? _expectedEventCode;

  /// Client: clock pings that may still go by unicast alone. Every answer fills
  /// it up again. 0: no answer yet, ping both ways. -1: unicast alone stayed
  /// unanswered, so ping both ways until the host is joined again.
  int _pingTrust = 0;
  static const int _pingTrustMax = 5;

  final Future<List<String>> Function() _subnetBroadcastsLoader;
  List<InternetAddress> _subnetBroadcastAddresses = const [];

  /// [nowMs]: wall clock for join limits, rosters and the NAN-message tick
  /// thinning; injected by tests that run host and guest on simulated time.
  GroupRepository(
    this._transport,
    this._wifiAware,
    this._ble, {
    bool Function()? nanDataPathEnabled,
    bool Function()? netLowLatencyEnabled,
    bool Function()? androidHotspotJoinEnabled,
    bool Function()? qrHotspotEnabled,
    bool Function()? lanDirectEnabled,
    Future<String?> Function()? localLanIpv4,
    Future<List<String>> Function()? subnetBroadcasts,
    int Function()? nowMs,
    int Function()? rejoinDelayMs,
  }) : _nanDataPathEnabled = nanDataPathEnabled ?? (() => false),
       _netLowLatencyEnabled = netLowLatencyEnabled ?? (() => false),
       _androidHotspotJoinEnabled =
           androidHotspotJoinEnabled ?? (() => false),
       _qrHotspotEnabled = qrHotspotEnabled ?? (() => false),
       _lanDirectEnabled = lanDirectEnabled ?? (() => false),
       _localLanIpv4 = localLanIpv4 ?? ConnectivityChecker.localLanIpv4,
       _subnetBroadcastsLoader =
           subnetBroadcasts ?? ConnectivityChecker.localSubnetBroadcasts,
       _clock = nowMs ?? _wallMs,
       _rejoinDelayMs = rejoinDelayMs ?? (() => Random().nextInt(1000));

  ({String ssid, String passphrase})? bleHotspotForRoom(String roomId) {
    final upper = roomId.toUpperCase();
    final direct = _bleHotspotByRoomId[upper];
    if (direct != null) return direct;
    if (upper.startsWith('ROOM_')) {
      return _bleHotspotByRoomId[upper.substring(5)];
    }
    return _bleHotspotByRoomId['ROOM_$upper'];
  }

  Future<void> _refreshSubnetBroadcasts() async {
    try {
      final rawList = await _subnetBroadcastsLoader();
      final seen = <String>{};
      final addrs = <InternetAddress>[];
      for (final raw in rawList) {
        if (raw == '255.255.255.255') continue;
        final parsed = InternetAddress.tryParse(raw);
        if (parsed != null &&
            parsed.type == InternetAddressType.IPv4 &&
            seen.add(parsed.address)) {
          addrs.add(parsed);
        }
      }
      _subnetBroadcastAddresses = addrs;
    } catch (_) {}
  }

  void _sendBroadcast(BinaryPacket packet) =>
      _sendBroadcastBytes(packet.toBytes());

  void _sendBroadcastBytes(Uint8List bytes) {
    _transport.sendBytes(bytes, InternetAddress('255.255.255.255'), 4444);
    for (final bcast in _subnetBroadcastAddresses) {
      _transport.sendBytes(bytes, bcast, 4444);
    }
  }

  final int Function() _clock;
  static int _wallMs() => DateTime.now().millisecondsSinceEpoch;

  /// Remote-config flag value -> on/off. Numeric or numeric string, on at
  /// >= 0.5; missing, null or anything else is off.
  static bool parseFlag(Object? value) {
    final v = value is num
        ? value.toDouble()
        : value is String
        ? double.tryParse(value.trim())
        : null;
    return v != null && v >= 0.5;
  }

  int _nowMs() => _clock();

  /// Guest key: the NAN peer id when the packet came over NAN (message or
  /// data path), else the UDP source IP.
  static String? _sourceOf(BinaryPacket p) => p.nanPeerId ?? p.sourceAddress;

  void configureBasic(Map<String, dynamic> cfg) {
    if (cfg.containsKey('net_low_latency_enabled')) {
      _netLowLatency = parseFlag(cfg['net_low_latency_enabled']);
    }
    basicLink.configure(cfg);
  }

  /// Client: record the host's IPv4 address when learned from join/rejoin or
  /// the first syncTick so client->host UDP packets can use unicast + broadcast.
  void updateHostAddress(String? raw) {
    if (raw == null || raw.isEmpty) return;
    final parsed = InternetAddress.tryParse(raw);
    if (parsed != null && parsed.type == InternetAddressType.IPv4) {
      _hostUdpAddress = parsed;
      _pingTrust = 0;
    }
  }

  bool _ackMatchesExpectedRoom(Uint8List payload) {
    final ackRoom = _ackRoomId(payload);
    if (ackRoom == null) return false;
    final expected = _expectedEventCode;
    if (expected == null || expected.isEmpty) return false;
    final normAck = (ackRoom.startsWith('room_') ? ackRoom.substring(5) : ackRoom)
        .toUpperCase();
    final normExp =
        (expected.startsWith('room_') ? expected.substring(5) : expected)
            .toUpperCase();
    return normAck == normExp;
  }

  void startBasicClient(GroupSession session) {
    _expectedEventCode = session.eventCode.isNotEmpty
        ? session.eventCode
        : session.roomId;
    updateHostAddress(session.hostAddress);
    if (basicLink.room == session.roomId && !basicLink.host) return;
    _basicHostAddress = session.hostAddress;
    basicLink.start(session.roomId, isHost: false, nowMs: SessionClock.nowMs);
    _startBasicTimer();
  }

  void observeBasic(AnalyzedAudio a) {
    if (_hostSession == null || !basicLink.enabled) return;
    basicLink.show.observe(
      a,
      SessionClock.nowMs,
      captureAgeMs: (DateTime.now().millisecondsSinceEpoch - a.raw.timestamp)
          .clamp(0, 500),
    );
  }

  void _startBasicTimer() {
    _basicTimer?.cancel();
    _basicTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      basicLink.expectedPeers = (memberCount - 1).clamp(0, 10000);
      final bytes = basicLink.poll(SessionClock.nowMs);
      if (bytes != null) {
        sendSyncPacket(
          BinaryPacket(type: PacketType.basicShow, payload: bytes),
        );
      }
    });
  }

  void _mergePacket(BinaryPacket packet) {
    if (packet.type == PacketType.timeSyncPong && packet.nanPeerId == null) {
      if (_pingTrust >= 0) _pingTrust = _pingTrustMax;
    }
    if (_hostSession == null &&
        packet.type == PacketType.joinAck &&
        packet.nanPeerId == null &&
        _ackMatchesExpectedRoom(packet.payload)) {
      updateHostAddress(packet.sourceAddress);
    }
    if (packet.type == PacketType.basicShow) {
      final source = packet.nanPeerId ?? packet.sourceAddress;
      final allowed =
          source != null &&
          (_hostSession != null
              ? _roster.isAccepted(source) ||
                    _clientAddresses.any((a) => a.address == source) ||
                    _nanClientIpv6List.contains(source)
              : source == _basicHostAddress ||
                    source == _nanPeerIpv6 ||
                    source == _hostNanPeerId);
      if (!allowed) return;
      final reply = basicLink.receive(
        packet.payload,
        source,
        SessionClock.nowMs,
      );
      if (reply != null) _replyBasic(packet, reply);
    }
    _mergedController.add(packet);
  }

  void _replyBasic(BinaryPacket request, Uint8List payload) {
    final packet = BinaryPacket(type: PacketType.basicShow, payload: payload);
    final addr = request.sourceAddress;
    // Data-path packets carry a peer id too: answer on the path they came on.
    if (addr != null && addr.contains(':')) {
      _wifiAware.sendNanDataNoWait(
        packet.toBytes(),
        addr,
        request.sourcePort ?? _nanPort,
      );
    } else if (request.nanPeerId != null) {
      _wifiAware.sendNanMessageNoWait(request.nanPeerId!, packet.toBytes());
    } else if (addr != null) {
      _transport.send(
        packet,
        InternetAddress(addr),
        request.sourcePort ?? 4444,
      );
    }
  }

  // ─── Public streams ───────────────────────────────────────────────────────

  Stream<DiscoveredRoom> get discoveredRooms => _discoveryController.stream;

  /// issue-100: which channels this room / discovery run actually brought up.
  final RoomStatus roomStatus = RoomStatus();

  void _emitRoom(DiscoveredRoom room, String channel) {
    roomStatus.roomSeen(room.roomId, channel, SessionClock.nowMs);
    _discoveryController.add(room);
  }

  /// Merged stream of all incoming packets (UDP + NAN).
  Stream<BinaryPacket> get packets => _mergedController.stream;

  /// Stream of member count updates (emits on every join/leave).
  Stream<int> get memberCountStream => _memberCountController.stream;

  /// Stream of pending join-approval requests (requireApproval sessions only).
  /// Emits the full list on every change.
  Stream<List<PendingApproval>> get approvalRequests =>
      _pendingApprovalController.stream;

  /// iOS: emits hotspot SSID just before the NEHotspotConfiguration system dialog
  /// appears. Listen to show an in-app message so the dialog doesn't surprise users.
  Stream<String> get bleHotspotJoinPending =>
      _hotspotJoinPendingController.stream;

  /// Non-fatal network warnings for the UI (e.g. "turn Wi-Fi on for sync without
  /// a router"). Emitted when a transport silently fails so the user gets told.
  Stream<String> get networkWarnings => _networkWarningController.stream;

  /// Pre-built UDP client addresses for sync delivery (UDP unicast).
  List<InternetAddress> get clientAddresses =>
      List.unmodifiable(_clientAddresses);

  /// NAN client IPv6 addresses for sync delivery (NAN UDP).
  List<String> get nanClientIpv6Addresses =>
      List.unmodifiable(_nanClientIpv6List);

  /// Client: the host's NAN data-path IPv6 (null until the path is up).
  String? get hostNanIpv6 => _nanPeerIpv6;

  bool get isNanReady => _nanClientIpv6List.isNotEmpty || _nanPeerIpv6 != null;

  int get memberCount => _roster.memberCount;

  /// Mark whether the live visualization has started (host only).
  /// Used to enforce the allowLateJoin setting.
  void setShowStarted(bool started) => _showStarted = started;

  /// Broadcast a show phase change to all connected clients.
  /// [phase]: 0=waiting, 1=live, 2=ended, 3=paused (host adjusting settings).
  /// [holdingEffect]: 0=Dark, 1=Branding (for waiting screen).
  void sendShowPhase(int phase, int holdingEffect) {
    // Track the latest phase so a late-joiner's joinAck reflects the true state
    // (e.g. paused), not just whether the show ever went live.
    _currentPhase = phase;
    if (phase == 1) _showStarted = true;
    final buf = Uint8List(2);
    buf[0] = phase;
    buf[1] = holdingEffect;
    sendSyncPacket(BinaryPacket(type: PacketType.showPhase, payload: buf));
  }

  /// Number of clients with an active NAN data path (host mode).
  int get nanClientCount => _nanClientIpv6List.length;

  // ─── Discovery (client) ───────────────────────────────────────────────────

  Future<void> startDiscovery() async {
    await _awaitPendingStop();
    await leaveHotspotNetwork();
    _udpRxCount = 0;
    if (!_clientDiscovering) roomStatus.resetDiscovery();
    roomStatus.discoveryStarted(SessionClock.nowMs);
    _nanDataPath = _nanDataPathEnabled();
    _netLowLatency = _netLowLatencyEnabled();
    _lanDirect = _lanDirectEnabled();
    await _refreshSubnetBroadcasts();
    // Start UDP transport for join/ack and fallback sync
    if (!_transport.isRunning) await _transport.startClient();

    // Merge UDP packets into combined stream
    await _udpMergeSubscription?.cancel();
    _udpMergeSubscription = _transport.packets.listen((packet) {
      _udpRxCount++;
      _mergePacket(packet);
    });

    // Client: turn UDP presence beacons into discovered rooms (LAN auto-discovery).
    await _announceRxSubscription?.cancel();
    _announceRxSubscription = _transport.packets.listen((packet) {
      if (packet.type == PacketType.roomAnnounce) _handleRoomAnnounce(packet);
    });

    // Subscribe to NAN data (join ACK via NAN message, sync via NAN UDP)
    await _nanDataSubscription?.cancel();
    _nanDataSubscription = _wifiAware.nanDataStream.listen(_onNanData);

    // Track NAN state changes for IP address updates
    await _wifiAwareSubscription?.cancel();
    _wifiAwareSubscription = _wifiAware.stateChanges.listen(
      _onWifiAwareStateChange,
    );

    // Wi-Fi Aware service discovery (extracted so the radio-state listener can
    // re-run it when Wi-Fi comes back on mid-session).
    _clientDiscovering = true;
    await _startClientNan();
    if (_lanDirect && _clientDiscovering && _hostSession == null) {
      await _startMdnsBrowse();
    }

    _startRoomRefresh();

    // All platforms: BLE scan for Android-hosted hotspots (offline cross-platform).
    // iOS uses CBCentralManager; Android uses BluetoothLeScanner.
    await _bleSubscription?.cancel();
    _bleSubscription = _ble.hotspotDiscovered.listen(_onBleHotspot);
    await _ble.startScanning();
    AppLogger.d('GroupRepo', 'BLE hotspot scanning started');

    // Android: BLE scan for iOS Crowd hosts (Sprint 6 — iOS host offline mode)
    if (Platform.isAndroid) {
      await _bleIosHostSubscription?.cancel();
      _bleIosHostSubscription = _ble.iosHostDiscovered.listen(_onIosHostFound);
      await _ble.startScanningForIosHost();
      AppLogger.d('GroupRepo', 'BLE iOS host scanning started (Android)');
    }
  }

  /// NAN rooms arrive only when the native state changes, and a passive
  /// subscriber hears a host once — so a live NAN room never refreshed its
  /// lastSeen and the room TTL dropped it. Re-stamp the peers the native side
  /// still holds. (API 34+ removes a lost host natively; below that a host
  /// that left stays listed until discovery restarts.)
  void _startRoomRefresh() {
    _nanRoomRefreshTimer?.cancel();
    _nanRoomRefreshTimer = Timer.periodic(_nanRoomRefreshEvery, (_) async {
      if (_hostSession != null) return;
      restampMdnsRooms();
      // Android NSD resolves a service once and the iOS browser reports only
      // changes, and Home stops rescanning while a room is shown: restart the
      // browse every third tick (~9 s) so a live host keeps being reported
      // inside the 20 s cache window.
      if (_lanDirect && ++_mdnsBrowseTicks % 3 == 0) {
        unawaited(_startMdnsBrowse());
      }
      if (!_nanAvailable) return;
      final snapshot = await _wifiAware.getSnapshot();
      if (!_clientDiscovering) return;
      for (final peer in snapshot.peers) {
        _handleWifiAwarePeer(peer);
      }
    });
  }

  /// Guest in a room, app in the background: stop looking for rooms but keep
  /// everything known about the host. [restartClientTransport] looks again,
  /// so a host that comes back on another address is found.
  Future<void> pauseDiscovery() async {
    if (_hostSession != null || !_clientDiscovering) return;
    _nanRoomRefreshTimer?.cancel();
    _nanRoomRefreshTimer = null;
    await _ble.stopScanning();
  }

  /// Looking for rooms right now (not paused by the background).
  bool get isClientDiscovering =>
      _clientDiscovering && _nanRoomRefreshTimer != null;

  /// Non-destructive discovery refresh used by Home's adaptive rescan loop.
  /// Keeps live listeners and NAN discovery intact when healthy, re-stamps
  /// active NAN peers, and re-arms subnet broadcasts, UDP client socket, NAN
  /// (when unavailable or [resubscribeNan] is true), and BLE scanning.
  Future<void> refreshDiscovery({bool resubscribeNan = false}) async {
    await _awaitPendingStop();
    if (!_clientDiscovering || _hostSession != null) return;

    await _refreshSubnetBroadcasts();
    if (!_clientDiscovering || _hostSession != null) return;

    if (!_transport.isRunning) {
      await _transport.startClient();
      if (!_clientDiscovering || _hostSession != null) return;
    }

    if (!_nanAvailable || resubscribeNan) {
      await _startClientNan();
    } else {
      final snapshot = await _wifiAware.getSnapshot();
      if (!_clientDiscovering || _hostSession != null) return;
      for (final peer in snapshot.peers) {
        _handleWifiAwarePeer(peer);
      }
    }
    if (!_clientDiscovering || _hostSession != null) return;
    if (_lanDirect) {
      await _startMdnsBrowse();
      if (!_clientDiscovering || _hostSession != null) return;
    }

    await _ble.startScanning();
    if (!_clientDiscovering || _hostSession != null) return;

    if (Platform.isAndroid) {
      await _ble.startScanningForIosHost();
    }
  }

  // ─── Hosting (host) ───────────────────────────────────────────────────────

  Future<void> startHosting(GroupSession session) async {
    await _awaitPendingStop();
    final sameRoom = _hostSession?.roomId == session.roomId;
    _hostSession = session;
    _stopBeaconUpdates();
    _beaconName = session.eventName;
    _beaconPalette = session.paletteIndex;
    _beaconColors = session.paletteColorsHex;
    _beaconRev = _newRev();
    roomStatus.hostStarted(SessionClock.nowMs, isPublic: session.isPublic);
    _nanDataPath = _nanDataPathEnabled();
    _netLowLatency = _netLowLatencyEnabled();
    _lanDirect = _lanDirectEnabled();
    await _refreshSubnetBroadcasts();
    basicLink.start(session.roomId, isHost: true, nowMs: SessionClock.nowMs);
    _startBasicTimer();
    // Immediate-live events are live from the moment hosting begins, so the
    // joinAck reports phase=1 and guests skip the waiting overlay. Organized
    // events pass liveOnStart=false: they wait in the warmup lobby until the
    // host starts the show (setShowStarted/sendShowPhase from the dashboard).
    _showStarted = session.liveOnStart;
    _currentPhase = session.liveOnStart ? 1 : 0;
    if (sameRoom) {
      // A changed setting or link opens the room again: its guests are still in
      // it, hear it, and would not ask to join a second time.
      _roster.heardAll(_nowMs());
    } else {
      _roster.reset();
      _clientAddresses.clear();
    }
    _memberCountController.add(memberCount);

    if (_transport.isRunning) await _transport.stop();
    await _transport.startHost(4444);

    // Handle UDP join requests
    await _packetSubscription?.cancel();
    _packetSubscription = _transport.packets.listen(_onHostPacket);

    // Merge UDP packets into combined stream
    await _udpMergeSubscription?.cancel();
    _udpMergeSubscription = _transport.packets.listen(_mergePacket);

    // Handle NAN join requests and NAN UDP packets
    await _nanDataSubscription?.cancel();
    _nanDataSubscription = _wifiAware.nanDataStream.listen(_onNanData);

    // Track NAN client IPs
    await _wifiAwareSubscription?.cancel();
    _wifiAwareSubscription = _wifiAware.stateChanges.listen(
      _onWifiAwareStateChange,
    );

    // Approval queue expiry — auto-reject pending requests older than 5 minutes.
    _approvalExpiryTimer?.cancel();
    _approvalExpiryTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _expireOldApprovals();
    });

    // Client timeout — prune clients that have gone dark (no heartbeat for 45 s).
    _clientTimeoutTimer?.cancel();
    _lastPruneMs = _nowMs();
    _clientTimeoutTimer = Timer.periodic(_clientTimeoutCheckInterval, (_) {
      _pruneStaleClients();
    });

    // The guest count is part of what the room says about itself.
    _beaconMembersSub = _memberCountController.stream.listen(
      (_) => _beaconChanged(),
    );

    // Presence beacon — broadcast room info so guests auto-discover it on the LAN
    // (works with plain Wi-Fi, no NAN required). Sent immediately, then every 2 s.
    _announceTimer?.cancel();
    _broadcastRoomAnnounce();
    _announceTimer = Timer.periodic(_announceInterval, (_) => _announceTick());

    // Host heartbeat — keep guests' connection alive for the whole hosting
    // lifetime, including the warmup/setup screen between shows. Routes through
    // sendSyncPacket (same path as sync ticks), so it also reaches NAN-only
    // clients.
    _hostHeartbeatTimer?.cancel();
    _hostHeartbeatTimer = Timer.periodic(_hostHeartbeatInterval, (_) {
      sendSyncPacket(
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
      );
    });

    // Publish via Wi-Fi Aware (auto-starts NAN host responder on Android).
    // Extracted so the radio-state listener can re-publish on Wi-Fi recovery.
    await _startHostNan(session);
    if (_lanDirect) await _startMdnsHost(session);

    // Android: if no local network, start LocalOnlyHotspot + BLE advertising
    // so iOS clients can discover and join automatically.
    if (Platform.isAndroid) {
      await _startBleHotspotIfNeeded(session);
    }

    // iOS: advertise as BLE peripheral so Android clients can find this host,
    // and also scan for Android relay hotspot (Android creates one in response).
    if (Platform.isIOS) {
      await _startBlePeripheralIfNeeded(session);
      await _bleSubscription?.cancel();
      _bleSubscription = _ble.hotspotDiscovered.listen(_onBleHotspot);
      await _ble.startScanning();
      AppLogger.d('GroupRepo', 'iOS host: scanning for Android relay hotspot');
    }

    roomStatus.hostChannelsUp(SessionClock.nowMs);
    AppLogger.i('GroupRepo', 'Hosting "${session.eventName}" on UDP 4444');
  }

  // ─── Wi-Fi Aware attach + recovery ────────────────────────────────────────

  /// Attach the NAN session and subscribe (client mode). Safe to call again on
  /// Wi-Fi recovery — the native `start` is idempotent once a session exists.
  Future<void> _startClientNan() async {
    if (_nanStarting) return;
    _nanStarting = true;
    try {
      if (!await _wifiAware.isSupported()) {
        AppLogger.w(
          'GroupRepo',
          'Wi-Fi Aware NOT supported — relying on UDP/mDNS/BLE only',
        );
        return;
      }
      if (!_clientDiscovering || _hostSession != null) return;
      final started = await _wifiAware.start();
      if (!started) {
        await _warnIfNanRadioOff();
        return;
      }
      if (!_clientDiscovering || _hostSession != null) return;
      _nanAvailable = true;
      _nanWarningEmitted = false;
      final subscribed = await _wifiAware.subscribe(
        serviceName: 'crowd_lightshow',
        instantMode: _netLowLatency,
      );
      AppLogger.i('GroupRepo', 'NAN discovery: subscribe=$subscribed');
    } catch (e) {
      AppLogger.w('GroupRepo', 'Wi-Fi Aware unavailable: $e');
    } finally {
      _nanStarting = false;
    }
  }

  /// Attach the NAN session and publish the room (host mode). Safe to re-run on
  /// Wi-Fi recovery.
  Future<void> _startHostNan(GroupSession session) async {
    if (_nanStarting) return;
    _nanStarting = true;
    try {
      if (!await _wifiAware.isSupported()) {
        roomStatus.nan = 'unsupported';
        Analytics.groupNetworkMode(mode: 'udp');
        return;
      }
      final started = await _wifiAware.start();
      if (!started) {
        roomStatus.nan = 'off';
        Analytics.groupNetworkMode(mode: 'udp');
        await _warnIfNanRadioOff();
        return;
      }
      _nanAvailable = true;
      _nanWarningEmitted = false;
      final serviceInfo = utf8.decode(
        _fitNanPayload(
          _roomInfo(session),
          'name',
          headerBytes: 0,
        ),
      );
      await _wifiAware.publish(
        serviceName: 'crowd_lightshow',
        serviceInfo: serviceInfo,
        instantMode: _netLowLatency,
      );
      roomStatus.nan = 'published';
      AppLogger.i('GroupRepo', 'NAN host service published');
      Analytics.groupNetworkMode(mode: 'nan_udp');
    } catch (e) {
      roomStatus.nan = 'failed';
      AppLogger.w('GroupRepo', 'Wi-Fi Aware publish failed: $e');
      Analytics.groupNetworkMode(mode: 'udp');
    } finally {
      _nanStarting = false;
    }
  }

  /// When NAN attach fails because the Wi-Fi radio is off, tell the user once.
  /// Capability-gated: phones that don't support Wi-Fi Aware never see any NAN
  /// message — they simply rely on UDP/BLE and we stay silent about NAN.
  Future<void> _warnIfNanRadioOff() async {
    if (_nanWarningEmitted) return;
    // No NAN hardware → say nothing.
    if (!await _wifiAware.isSupported()) return;
    final available = await _wifiAware.isAvailable();
    if (available) return; // attach failed for another reason — not radio-off
    _nanWarningEmitted = true;
    _emitNetworkWarning('eventErrNanWifiOff');
  }

  // ─── What the room says about itself ──────────────────────────────────────

  String? _beaconName;
  int? _beaconPalette;
  String? _beaconColors;
  int _beaconRev = 0;
  Timer? _republishTimer;
  StreamSubscription<int>? _beaconMembersSub;

  /// How long changes are collected before Bonjour/NSD is updated, so a swipe
  /// through the palettes or a burst of joins re-registers once.
  static const Duration beaconRepublishDelay = Duration(seconds: 2);

  /// Room info for every announcement (UDP beacon, NAN, Bonjour/NSD). All keys
  /// past `isPublic` are additive: an older guest ignores what it does not know.
  Map<String, dynamic> _roomInfo(GroupSession session) => {
    'roomId': session.roomId,
    'name': _beaconName ?? session.eventName,
    'isLocked': session.isLocked,
    'isPublic': session.isPublic,
    if (session.maxGuests != null) 'maxGuests': session.maxGuests,
    // Six hex characters that draw this phone's avatar. Not an identifier:
    // see [DeviceAvatar].
    if (DeviceAvatar.cachedSeed != null) 'avatar': DeviceAvatar.cachedSeed,
    'members': memberCount,
    'pal': ?_beaconPalette,
    'cc': ?_beaconColors,
    // Grows with every change, so a guest that hears the same room on two
    // channels never lets an older announcement overwrite a newer one.
    'v': _beaconRev,
  };

  static int _newRev() => DateTime.now().millisecondsSinceEpoch ~/ 100;

  /// Host: the show's name or colours changed while it is announced. The UDP
  /// beacon carries it within a second and Bonjour/NSD is re-registered. NAN is
  /// left alone: re-publishing there closes every guest's data link.
  void updateHostShow({String? name, int? paletteIndex, String? colors}) {
    if (_hostSession == null) return;
    final newName = name ?? _beaconName;
    final newPalette = paletteIndex ?? _beaconPalette;
    // Colours travel with a custom palette only, so a curated one clears them.
    final newColors = paletteIndex != null ? colors : _beaconColors;
    if (newName == _beaconName &&
        newPalette == _beaconPalette &&
        newColors == _beaconColors) {
      return;
    }
    _beaconName = newName;
    _beaconPalette = newPalette;
    _beaconColors = newColors;
    _beaconChanged();
  }

  void _beaconChanged() {
    _beaconRev = _newRev();
    if (!_lanDirect || (_republishTimer?.isActive ?? false)) return;
    _republishTimer = Timer(beaconRepublishDelay, () {
      final session = _hostSession;
      if (session != null) unawaited(_startMdnsHost(session));
    });
  }

  void _stopBeaconUpdates() {
    _republishTimer?.cancel();
    _republishTimer = null;
    unawaited(_beaconMembersSub?.cancel());
    _beaconMembersSub = null;
  }

  // ─── Bonjour/NSD bridge without Wi-Fi Aware (issue-110) ───────────────────

  /// The IPv4 in the advert that is out now.
  String? _publishedIp;
  int _announceTicks = 0;

  /// Host: advertise the room over Bonjour (iOS) / NSD (Android) on the LAN,
  /// with this phone's IPv4 in the TXT record. Independent of Wi-Fi Aware.
  Future<void> _startMdnsHost(GroupSession session) async {
    try {
      final ip = await _localLanIpv4();
      if (_hostSession == null) return;
      _publishedIp = ip;
      final info = utf8.decode(
        _fitNanPayload(
          {..._roomInfo(session), 'ip': ?ip},
          'name',
          // One TXT string holds 255 bytes, "info=" included. Android refuses a
          // longer one and advertises the room with no information at all.
          headerBytes: 5,
        ),
      );
      await _wifiAware.startMdnsHost(serviceInfo: info);
      roomStatus.mdns = ip == null ? 'published_noip' : 'published';
      AppLogger.i('GroupRepo', 'LAN Bonjour host published (ip=$ip)');
    } on UnimplementedError {
      // Test fakes without the bridge.
    } catch (e) {
      roomStatus.mdns = 'failed';
      AppLogger.w('GroupRepo', 'LAN Bonjour host failed: $e');
    }
  }

  /// Host: the phone joined or changed its Wi-Fi after the advert went out. A
  /// guest that only knows the old address could never reach it.
  Future<void> _followOwnAddress() async {
    if (!_lanDirect || (_republishTimer?.isActive ?? false)) return;
    final ip = await _localLanIpv4();
    final session = _hostSession;
    if (session == null || ip == null || ip == _publishedIp) return;
    await _startMdnsHost(session);
  }

  /// Guest: browse Bonjour/NSD for rooms on the LAN. Independent of NAN.
  Future<void> _startMdnsBrowse() async {
    try {
      await _wifiAware.startMdnsBrowse();
      AppLogger.d('GroupRepo', 'LAN Bonjour browse started');
    } on UnimplementedError {
      // Test fakes without the bridge.
    } catch (e) {
      AppLogger.w('GroupRepo', 'LAN Bonjour browse failed: $e');
    }
  }

  void _rememberMdnsRoom(DiscoveredRoom room) {
    final key = _normCode(room.roomId);
    // An iPhone host up to build 192 advertises the room twice, once without
    // its address; that one must not wipe the address out.
    final known = mdnsHostFor(room.roomId);
    if (room.route == RoomRoute.none && known != null) {
      room = room.copyWith(hostAddress: known);
    }
    if (!_mdnsRooms.containsKey(key) && _mdnsRooms.length >= _maxMdnsRooms) {
      _mdnsRooms.remove(_mdnsRooms.keys.first);
    }
    _mdnsRooms[key] = (room: room, seenMs: _nowMs());
  }

  /// Re-emit Bonjour rooms still inside [_mdnsRoomMaxAgeMs] with a fresh
  /// `lastSeen`, and forget older ones.
  @visibleForTesting
  void restampMdnsRooms() {
    if (_mdnsRooms.isEmpty || _discoveryController.isClosed) return;
    final now = _nowMs();
    _mdnsRooms.removeWhere((_, v) => now - v.seenMs > _mdnsRoomMaxAgeMs);
    for (final v in _mdnsRooms.values) {
      _emitRoom(v.room.copyWith(lastSeen: DateTime.now()), 'mdns');
    }
  }

  static String _normCode(String id) {
    final up = id.toUpperCase();
    return up.startsWith('ROOM_') ? up.substring(5) : up;
  }

  /// The IPv4 of the host Bonjour found for [eventCode], if any.
  String? mdnsHostFor(String eventCode) {
    final hit = _mdnsRooms[_normCode(eventCode)];
    if (hit == null || _nowMs() - hit.seenMs > _mdnsRoomMaxAgeMs) return null;
    final ip = hit.room.hostAddress;
    return InternetAddress.tryParse(ip)?.type == InternetAddressType.IPv4
        ? ip
        : null;
  }

  /// The address to reach a Bonjour/NSD host at. A resolved IPv4 wins; the
  /// iOS browser reports none (empty) and Android may resolve an iPhone to
  /// an IPv6 the IPv4 socket cannot use, so with [useTxtIp] a private IPv4
  /// from the TXT record's `ip` fills in. Anything else is ignored: the TXT
  /// record is written by whoever is on the network, so only a private LAN
  /// address is accepted.
  @visibleForTesting
  static String mdnsHostAddress(
    String resolved,
    String? serviceInfo, {
    required bool useTxtIp,
  }) {
    final parsed = InternetAddress.tryParse(resolved);
    if (parsed != null && parsed.type == InternetAddressType.IPv4) {
      return resolved;
    }
    if (!useTxtIp || serviceInfo == null || serviceInfo.isEmpty) {
      return resolved;
    }
    try {
      final ip = (jsonDecode(serviceInfo) as Map)['ip'];
      if (ip is String &&
          InternetAddress.tryParse(ip)?.type == InternetAddressType.IPv4 &&
          ConnectivityChecker.isPrivateIpv4(ip) &&
          !ip.startsWith('169.254.')) {
        return ip;
      }
    } catch (_) {}
    return resolved;
  }

  void _emitNetworkWarning(String message) {
    AppLogger.w('GroupRepo', 'Network warning: $message');
    if (!_networkWarningController.isClosed) {
      _networkWarningController.add(message);
    }
  }

  void _announceTick() {
    _broadcastRoomAnnounce();
    if (++_announceTicks % 3 == 0) unawaited(_followOwnAddress());
  }

  /// Broadcast a presence beacon so LAN guests auto-discover the room.
  /// Payload mirrors the NAN serviceInfo so the client builds an identical room.
  void _broadcastRoomAnnounce() {
    final session = _hostSession;
    if (session == null) return;
    unawaited(_refreshSubnetBroadcasts());
    final info = jsonEncode(_roomInfo(session));
    final packet = BinaryPacket(
      type: PacketType.roomAnnounce,
      payload: Uint8List.fromList(utf8.encode(info)),
    );
    try {
      _sendBroadcast(packet);
    } catch (_) {}
  }

  /// Client: a UDP presence beacon arrived — surface it as a discovered room.
  /// hostAddress is the beacon's real source IP, enabling fast UDP-unicast join.
  void _handleRoomAnnounce(BinaryPacket packet) {
    if (_hostSession != null) return; // ignore our own broadcast while hosting
    final hostIp = packet.sourceAddress;
    if (hostIp == null || hostIp.isEmpty) return;
    AppLogger.i('GroupRepo', 'UDP roomAnnounce received from $hostIp');
    try {
      final data =
          jsonDecode(utf8.decode(packet.payload)) as Map<String, dynamic>;
      final roomId = data['roomId'] as String? ?? '';
      if (roomId.isEmpty) return;
      final room = DiscoveredRoom(
        roomId: roomId,
        name: data['name'] as String? ?? 'Unknown Room',
        hostAddress: hostIp,
        port: 4444,
        isLocked: data['isLocked'] as bool? ?? false,
        isListable: data['isPublic'] as bool? ?? true,
        isNanPeer: false, // LAN peer — join via UDP unicast/broadcast, not NAN
        isHeard: true,
        lastSeen: DateTime.now(),
        txtData: {
          if (data['maxGuests'] != null)
            'capacity': data['maxGuests'].toString(),
          if (data['members'] != null) 'members': data['members'].toString(),
          if (data['avatar'] != null) 'avatar': data['avatar'].toString(),
          if (data['pal'] != null) 'pal': data['pal'].toString(),
          if (data['cc'] != null) 'cc': data['cc'].toString(),
          if (data['v'] != null) 'v': data['v'].toString(),
        },
      );
      if (!_discoveryController.isClosed) {
        _emitRoom(room, 'udp');
        AppLogger.i(
          'GroupRepo',
          'Room discovered via UDP: ${room.name} @ $hostIp',
        );
      }
    } catch (e) {
      AppLogger.w(
        'GroupRepo',
        'Failed to parse UDP roomAnnounce from $hostIp: $e',
      );
    }
  }

  Future<void> _startBleHotspotIfNeeded(GroupSession session) async {
    // Only start a LocalOnlyHotspot when the host has NO real Wi-Fi.
    //
    // startLocalOnlyHotspot disconnects the device from its current Wi-Fi, which
    // breaks the common case where host and guests are on the same router: the
    // guest's UDP-broadcast JOIN never reaches the host ("host not responding").
    // When the host already has Wi-Fi, peers reach it via UDP broadcast + NAN, so
    // no hotspot is needed. The hotspot is the offline ("without Wi-Fi") path that
    // lets cross-platform/iOS clients join when there is no shared network.
    if (await ConnectivityChecker.hasWifiNetwork()) {
      AppLogger.i(
        'GroupRepo',
        'Host already on Wi-Fi — skipping LocalOnlyHotspot (peers join via UDP/NAN)',
      );
      roomStatus.ble = 'skipped_on_wifi';
      return;
    }
    AppLogger.i(
      'GroupRepo',
      'No Wi-Fi — starting LocalOnlyHotspot + BLE advertising',
    );
    final hotspot = await _ble.startHotspot();
    if (hotspot == null) {
      AppLogger.w('GroupRepo', 'LocalOnlyHotspot unavailable');
      roomStatus.ble = 'hotspot_failed';
      _emitNetworkWarning('eventErrHotspotUnavailable');
      return;
    }
    final ssid = hotspot['ssid']!;
    final passphrase = hotspot['passphrase']!;
    if (_hostSession?.roomId != session.roomId) return;
    AppLogger.i('GroupRepo', 'Hotspot: $ssid');

    final creds = (ssid: ssid, passphrase: passphrase);
    _activeHotspotCredentials = creds;
    if (!_hotspotCredentialsController.isClosed) {
      _hotspotCredentialsController.add(creds);
    }

    await _ble.startAdvertising(
      ssid: ssid,
      passphrase: passphrase,
      roomId: session.roomId,
    );
    AppLogger.i(
      'GroupRepo',
      'BLE advertising hotspot for room ${session.roomId}',
    );
    roomStatus.ble = 'hotspot';
    Analytics.groupNetworkMode(mode: 'hotspot');
  }

  // Sprint 6: iOS host — always advertise as BLE peripheral.
  // Android clients cannot discover iOS hosts via NAN service discovery (different protocols).
  // BLE peripheral is the only reliable path for Android clients to find an iOS host,
  // regardless of whether iOS is already connected to a NAN session with other iOS devices.
  Future<void> _startBlePeripheralIfNeeded(GroupSession session) async {
    AppLogger.i('GroupRepo', 'iOS host: starting BLE peripheral advertising');
    await _ble.startHostAdvertising(
      name: session.eventName,
      roomId: session.roomId,
    );
    roomStatus.ble = 'peripheral';
    Analytics.groupNetworkMode(mode: 'ble_peripheral');
  }

  // Sprint 6: Android client — iOS host found via BLE.
  // Create a LocalOnlyHotspot and advertise it via BLE so the iOS host can join.
  Future<void> _onIosHostFound(BleIosHostInfo info) async {
    AppLogger.i(
      'GroupRepo',
      'iOS Crowd host found via BLE: ${info.name} room=${info.roomId}',
    );

    final hotspot = await _ble.startHotspot();
    if (hotspot == null) {
      AppLogger.w(
        'GroupRepo',
        'LocalOnlyHotspot unavailable for iOS host relay',
      );
      return;
    }
    final ssid = hotspot['ssid']!;
    final passphrase = hotspot['passphrase']!;
    AppLogger.i('GroupRepo', 'Hotspot for iOS relay: $ssid');

    // Advertise the hotspot back via BLE so the iOS host can scan and join.
    await _ble.startAdvertising(
      ssid: ssid,
      passphrase: passphrase,
      roomId: info.roomId,
    );
    AppLogger.i(
      'GroupRepo',
      'BLE advertising hotspot for iOS host room ${info.roomId}',
    );

    // Start UDP transport on the new hotspot network.
    if (!_transport.isRunning) await _transport.startClient();

    // Emit a discovered room so the Android client UI can show the iOS host.
    final room = DiscoveredRoom(
      roomId: info.roomId,
      name: info.name,
      hostAddress: '', // iOS joins the hotspot; reach it via UDP broadcast
      port: 4444,
      isLocked: false,
      isListable: true,
      isNanPeer: false,
      lastSeen: DateTime.now(),
    );
    if (!_discoveryController.isClosed) {
      _emitRoom(room, 'ble');
    }
  }

  // ─── NAN state tracking ───────────────────────────────────────────────────

  void _onWifiAwareStateChange(WifiAwareState state) {
    // NAN radio recovery: attach() fails hard while Wi-Fi is off and never
    // retries on its own. When the radio comes back (user re-enabled Wi-Fi
    // mid-session), re-attach and re-publish/subscribe so NAN sync resumes.
    if (state.isAvailable && !_nanAvailable) {
      if (_hostSession != null) {
        AppLogger.i('GroupRepo', 'Wi-Fi Aware available again — re-publishing');
        unawaited(_startHostNan(_hostSession!));
      } else if (_clientDiscovering) {
        AppLogger.i(
          'GroupRepo',
          'Wi-Fi Aware available again — re-subscribing',
        );
        unawaited(_startClientNan());
      }
    } else if (!state.isAvailable && _nanAvailable) {
      AppLogger.w('GroupRepo', 'Wi-Fi Aware lost (radio off) — NAN suspended');
      _nanAvailable = false;
    }

    // Update host's NAN peer IPv6 (client: this is where we reached the host)
    if (state.nanPeerIpv6 != null) _nanPeerIpv6 = state.nanPeerIpv6;

    // Update NAN client list (host mode)
    _nanClientIpv6List = List<String>.from(state.nanClientIpv6List);
    _nanLinkedPeerIds = state.nanLinkedPeerIds.toSet();

    // Also emit any newly discovered rooms from Wi-Fi Aware peer list
    for (final peer in state.peers) {
      _handleWifiAwarePeer(peer);
    }
  }

  void _handleWifiAwarePeer(WifiAwarePeer peer) {
    if (peer.serviceInfo == null || peer.serviceInfo!.isEmpty) return;
    try {
      final data = jsonDecode(peer.serviceInfo!) as Map<String, dynamic>;
      final room = DiscoveredRoom(
        roomId: data['roomId'] as String? ?? '',
        name: data['name'] as String? ?? 'Unknown Room',
        hostAddress: peer.id, // NAN peer ID — used for sendNanMessage
        port: 4444,
        isLocked: data['isLocked'] as bool? ?? false,
        isListable: data['isPublic'] as bool? ?? true,
        // Stamp "now": a peer present in the current NAN state is live right now.
        // Using discoveredAt (first-seen) would let the TTL prune drop a still-
        // active long-running NAN room.
        lastSeen: DateTime.now(),
        txtData: {
          if (data['maxGuests'] != null)
            'capacity': data['maxGuests'].toString(),
          if (data['members'] != null) 'members': data['members'].toString(),
          if (data['avatar'] != null) 'avatar': data['avatar'].toString(),
          if (data['pal'] != null) 'pal': data['pal'].toString(),
          if (data['cc'] != null) 'cc': data['cc'].toString(),
          if (data['v'] != null) 'v': data['v'].toString(),
        },
      );
      if (room.roomId.isNotEmpty && !_discoveryController.isClosed) {
        _emitRoom(room, 'nan');
        AppLogger.d('GroupRepo', 'NAN peer discovered: ${room.name}');
      }
    } catch (e) {
      AppLogger.e('GroupRepo', 'Failed to parse NAN peer info', e);
    }
  }

  // ─── NAN data handler ─────────────────────────────────────────────────────

  void _onNanData(Map<dynamic, dynamic> event) {
    // Sprint 5: handle mDNS-discovered room events from NsdManager (Android) or
    // WiFi NWBrowser (iOS) — these are NOT binary packets, just discovery info.
    if (event['type'] == 'mdnsRoom') {
      _handleMdnsRoom(event);
      return;
    }
    // iOS: the host took its room down. Stop vouching for it; the room list
    // drops it after its usual 8 s without a sighting.
    if (event['type'] == 'mdnsGone') {
      try {
        final info = jsonDecode(event['serviceInfo'] as String) as Map;
        _mdnsRooms.remove(_normCode(info['roomId'] as String));
      } catch (_) {}
      return;
    }

    final bytes = _extractBytes(event['bytes']);
    if (bytes == null) return;

    // NAN messages arrive with address "" (no IP). Left as "", every
    // `sourceAddress ?? nanPeerId` key collapsed to the same "" — all NAN guests
    // shared one rate limit, one member slot, one heartbeat clock.
    final rawAddress = event['address'] as String?;
    final address = (rawAddress == null || rawAddress.isEmpty)
        ? null
        : rawAddress;
    final port = event['port'] as int?;
    final nanPeerId = event['peerId'] as String?;
    final rxMs = (event['rxMs'] as num?)?.toInt();

    // Parse as BinaryPacket (same wire format as UDP)
    final packet = BinaryPacket.fromBytes(
      bytes,
      sourceAddress: address,
      sourcePort: port,
      nanPeerId: nanPeerId,
      receivedAtMs: rxMs,
    );
    if (packet == null) return;

    // Route to merged stream for all consumers
    _mergePacket(packet);

    // Host: also process join requests arriving via NAN
    if (_hostSession != null && packet.type == PacketType.joinRequest) {
      _handleJoinRequest(packet);
    }

    // Host: heartbeats arriving via NAN must refresh the client's last-seen
    // time too, otherwise live NAN-only clients are pruned after 45 s.
    // timeSyncPings can arrive over the NAN data path / NAN message as well —
    // route them to the same handler so the pong goes back the same way.
    if (_hostSession != null &&
        (packet.type == PacketType.heartbeat ||
            packet.type == PacketType.timeSyncPing)) {
      _onHostPacket(packet);
    }

    // Client: JOIN_ACK over NAN. Keep the host's peer id (heartbeats, message
    // fallback, rejoin) and, with the data-path arm on, ask for the link on
    // EVERY ack — native ignores the request while a link exists, so a lost
    // or failed request is retried by the next ack (resend / rejoin).
    if (_hostSession == null && packet.type == PacketType.joinAck) {
      final peerId = packet.nanPeerId;
      if (peerId != null) {
        _hostNanPeerId = peerId;
        final roomId = _nanDataPath ? _ackRoomId(packet.payload) : null;
        if (roomId != null) {
          unawaited(_wifiAware.connect(peerId: peerId, roomId: roomId));
          AppLogger.d(
            'GroupRepo',
            'Client requesting NAN data path to host $peerId',
          );
        }
      }
    }
  }

  static String? _ackRoomId(Uint8List payload) {
    try {
      final id = (jsonDecode(utf8.decode(payload)) as Map)['roomId'];
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }

  // BLE: client found Android-hosted hotspot — join network, then emit room.
  // iOS: NEHotspotConfiguration dialog. Android: WifiNetworkSpecifier picker (API 29+).
  /// Unbinds the process from any temporarily joined LocalOnlyHotspot network.
  Future<void> leaveHotspotNetwork() async {
    try {
      await _ble.leaveNetwork();
    } on UnimplementedError {
      // Minimal Fake BleChannel test stubs may not override leaveNetwork().
    }
  }

  /// Explicitly join a host's LocalOnlyHotspot (from QR fragment or cached BLE
  /// info on explicit user join) and refresh UDP sockets on success.
  Future<bool> joinHotspotNetwork({
    required String ssid,
    required String passphrase,
  }) async {
    if (ssid.isEmpty) return false;
    if ((Platform.isIOS ||
            (Platform.isAndroid && _androidHotspotJoinEnabled())) &&
        !_hotspotJoinPendingController.isClosed) {
      _hotspotJoinPendingController.add(ssid);
      // Small delay so UI renders the prompt before the OS dialog blocks input.
      await Future.delayed(const Duration(milliseconds: 400));
    }

    final joined = await _ble.joinNetwork(
      ssid: ssid,
      passphrase: passphrase,
      allowApi29: Platform.isAndroid && _androidHotspotJoinEnabled(),
    );
    if (!joined) return false;

    await _refreshSubnetBroadcasts();
    // Unconditionally rebind the UDP client socket so fwmark picks up the newly
    // bound LocalOnlyHotspot even when Home discovery had started UDP earlier.
    await _transport.startClient();
    return true;
  }

  Future<void> _onBleHotspot(BleHotspotInfo info) async {
    AppLogger.i(
      'GroupRepo',
      'BLE hotspot found: ${info.ssid} room=${info.roomId}',
    );

    if (Platform.isAndroid && _androidHotspotJoinEnabled()) {
      // Cache credentials for explicit user join so passive Home discovery
      // never interrupts the user with an OS Wi-Fi picker dialog.
      final key = info.roomId.toUpperCase();
      if (!_bleHotspotByRoomId.containsKey(key) &&
          _bleHotspotByRoomId.length >= _maxCachedBleHotspots) {
        _bleHotspotByRoomId.remove(_bleHotspotByRoomId.keys.first);
      }
      _bleHotspotByRoomId[key] = (
        ssid: info.ssid,
        passphrase: info.passphrase,
      );
    } else {
      final joined = await joinHotspotNetwork(
        ssid: info.ssid,
        passphrase: info.passphrase,
      );
      if (!joined) {
        AppLogger.w('GroupRepo', 'Failed to join hotspot ${info.ssid}');
        // iOS must join the hotspot to reach the host. Android may still work via NAN.
        if (Platform.isIOS) return;
      } else {
        AppLogger.i('GroupRepo', 'Joined hotspot ${info.ssid}');
      }
    }

    // Emit discovered room so UI can show it for the user to tap
    final room = DiscoveredRoom(
      roomId: info.roomId,
      name: 'Nearby Group',
      hostAddress: '', // use broadcast — host is on same hotspot network
      port: 4444,
      isLocked: false,
      isListable: true,
      isNanPeer: false,
      lastSeen: DateTime.now(),
    );
    if (!_discoveryController.isClosed) {
      _emitRoom(room, 'ble');
    }
  }

  // Sprint 5: create DiscoveredRoom from an mDNS discovery event.
  // hostIp is a real IP (Android NSD resolved iOS host) or empty string
  // (iOS WiFi browser — no IP, join goes via UDP broadcast fallback).
  void _handleMdnsRoom(Map<dynamic, dynamic> event) {
    final serviceInfo = event['serviceInfo'] as String?;
    final hostIp = mdnsHostAddress(
      event['hostIp'] as String? ?? '',
      serviceInfo,
      useTxtIp: _lanDirect,
    );
    final serviceName =
        event['serviceName'] as String?; // Android NSD service instance name

    // Primary path: serviceInfo TXT record present — full room data available.
    if (serviceInfo != null && serviceInfo.isNotEmpty) {
      try {
        final data = jsonDecode(serviceInfo) as Map<String, dynamic>;
        final room = DiscoveredRoom(
          roomId: data['roomId'] as String? ?? '',
          name: data['name'] as String? ?? 'Unknown Room',
          hostAddress: hostIp,
          port: 4444,
          isLocked: data['isLocked'] as bool? ?? false,
          isListable: data['isPublic'] as bool? ?? true,
          isNanPeer: false, // mDNS peer — join via UDP, not NAN message
          lastSeen: DateTime.now(),
          txtData: {
            if (data['maxGuests'] != null)
              'capacity': data['maxGuests'].toString(),
            if (data['members'] != null) 'members': data['members'].toString(),
            if (data['avatar'] != null) 'avatar': data['avatar'].toString(),
            if (data['pal'] != null) 'pal': data['pal'].toString(),
            if (data['cc'] != null) 'cc': data['cc'].toString(),
            if (data['v'] != null) 'v': data['v'].toString(),
          },
        );
        if (room.roomId.isNotEmpty && !_discoveryController.isClosed) {
          if (_lanDirect) _rememberMdnsRoom(room);
          _emitRoom(room, 'mdns');
          AppLogger.d(
            'GroupRepo',
            'mDNS room discovered: ${room.name} @ $hostIp',
          );
        }
      } catch (e) {
        AppLogger.e('GroupRepo', 'Failed to parse mDNS room', e);
      }
      return;
    }

    // Fallback path: TXT record missing (e.g. mDNS delay or iOS pre-fix build).
    // Use serviceName or hostIp as a stable identifier so the room is still surfaced.
    // The user will need to enter the event code manually to complete joining.
    final fallbackId = serviceName?.isNotEmpty == true ? serviceName! : hostIp;
    if (fallbackId.isEmpty || _discoveryController.isClosed) return;

    final room = DiscoveredRoom(
      roomId: fallbackId,
      name: 'Nearby Host',
      hostAddress: hostIp,
      port: 4444,
      isLocked: false,
      isListable: true,
      isNanPeer: false,
      lastSeen: DateTime.now(),
    );
    AppLogger.d(
      'GroupRepo',
      'mDNS fallback room (no TXT record): $fallbackId @ $hostIp',
    );
    _emitRoom(room, 'mdns');
  }

  Uint8List? _extractBytes(dynamic raw) {
    if (raw is Uint8List) return raw;
    if (raw is List) return Uint8List.fromList(raw.cast<int>());
    return null;
  }

  // ─── Host: incoming packet handling ──────────────────────────────────────

  /// 0 means the phone saw no link when it began to host. A guest heard over
  /// UDP proves there is one: the first guest on an iPhone's own hotspot brings
  /// the hotspot's network up with it.
  int? _guestCap(BinaryPacket packet) {
    final cap = _hostSession?.maxGuests;
    return cap == 0 && packet.nanPeerId == null ? hostMaxGuests : cap;
  }

  void _onHostPacket(BinaryPacket packet) {
    if (packet.type == PacketType.joinRequest) {
      _handleJoinRequest(packet);
    } else if (packet.type == PacketType.heartbeat) {
      // Client is alive — refresh last-seen. A guest pruned during a radio
      // gap is taken back here: it already joined this session.
      final source = _sourceOf(packet);
      if (source != null &&
          _roster.heartbeat(
            source,
            _nowMs(),
            maxGuests: _guestCap(packet),
          )) {
        _linkGuest(packet);
        _memberCountController.add(memberCount);
        AppLogger.i(
          'GroupRepo',
          'Client $source back after a timeout. Members: $memberCount',
        );
      }
    } else if (packet.type == PacketType.timeSyncPing) {
      _handleTimeSyncPing(packet);
    }
  }

  /// ts2: answer a client's two-way clock-sync probe. Stamp the receive time
  /// FIRST (before any routing work) so host processing shows up between
  /// hostRxMs and hostTxMs, where the client's rtt math cancels it out.
  /// Reply goes back over the channel the ping arrived on; no broadcast — a
  /// pong is meaningful only to the prober (it echoes the prober's t0).
  void _handleTimeSyncPing(BinaryPacket packet) {
    final nowMs = _nowMs();
    final hostRxMs = (_netLowLatency ? packet.receivedAtMs : null) ?? nowMs;
    if (!timeSyncPongEnabled || _hostSession == null) return;
    final clientTxMs = TimeSync.parsePing(packet.payload);
    if (clientTxMs == null) return;
    final hostTxMs = _nowMs();
    final pong = BinaryPacket(
      type: PacketType.timeSyncPong,
      payload: TimeSync.buildPong(
        clientTxMs: clientTxMs,
        hostRxMs: hostRxMs <= hostTxMs ? hostRxMs : hostTxMs,
        hostTxMs: hostTxMs,
      ),
    );
    final addr = packet.sourceAddress;
    if (addr != null && addr.contains(':')) {
      // IPv6 source ⇒ ping came over the NAN data path (which also carries a
      // peer id) — the plain UDP socket can't route link-local IPv6, so reply
      // through the NAN socket.
      _wifiAware.sendNanDataNoWait(
        pong.toBytes(),
        addr,
        packet.sourcePort ?? _nanPort,
      );
    } else if (packet.nanPeerId != null) {
      _wifiAware.sendNanMessageNoWait(packet.nanPeerId!, pong.toBytes());
    } else if (addr != null && addr.isNotEmpty) {
      _transport.send(pong, InternetAddress(addr), packet.sourcePort ?? 4444);
    }
  }

  /// Host-side mirror of the joiner's join_attempts telemetry. Fire-and-forget:
  /// never throws, never blocks the join/reject flow. `method` is passed when
  /// the caller already decoded the join payload; otherwise it is re-decoded
  /// here (rejectGuest / approval expiry paths).
  void _logHostReject(BinaryPacket packet, String reason, {String? method}) {
    final session = _hostSession;
    if (session == null) return;
    var m = method;
    if (m == null) {
      try {
        final d =
            jsonDecode(utf8.decode(packet.payload)) as Map<String, dynamic>;
        m = d['method'] as String? ?? 'code';
      } catch (_) {
        m = 'code';
      }
    }
    unawaited(
      SupabaseService.sendJoinAttempt(
        eventCode: session.eventCode,
        method: m,
        result: reason,
        transport: packet.nanPeerId != null ? 'nan' : 'udp',
        side: 'host',
      ),
    );
  }

  void _handleJoinRequest(BinaryPacket packet) {
    final session = _hostSession;
    if (session == null) return;

    try {
      final jsonStr = utf8.decode(packet.payload);
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;

      // Rate-limit by source IP (preferred) or NAN peer ID.
      // Reject immediately if neither is present — we cannot identify the sender.
      final source = _sourceOf(packet);
      if (source == null) {
        AppLogger.w('GroupRepo', 'Join rejected: no identifiable source');
        return;
      }

      // Over UDP one JOIN arrives up to three times (unicast and one copy per
      // broadcast address). Each copy used to count as a join: three answers,
      // and a guest's second resend was over the limit and dropped.
      if (packet.nanPeerId == null &&
          _joinLimiter.isCopy(source, packet.payload, _nowMs())) {
        return;
      }

      if (!_joinLimiter.tryAttempt(source, _nowMs())) {
        AppLogger.d('GroupRepo', 'Join rejected: rate limited ($source)');
        return;
      }
      // A guest accepted earlier this session (auto-rejoin mid-show, or after
      // a prune) already passed QR-only, late-join and approval once.
      final known = _roster.isKnown(source);

      final pin = data['pin'] as String?;
      final eventCode = data['eventCode'] as String?;
      final method = data['method'] as String? ?? 'code';

      // Every client build sends eventCode; a join without one is not from
      // Crowd and was accepted before (null skipped the check).
      if (eventCode == null || eventCode != session.eventCode) {
        AppLogger.w('GroupRepo', 'Join rejected: wrong event code');
        Analytics.groupJoinRejected(reason: 'wrong_code');
        _logHostReject(packet, 'wrong_code', method: method);
        _sendJoinReject(packet, 0x02);
        return;
      }
      // QR-only restriction: reject joins when allowCodeJoin == false unless the
      // packet genuinely arrived via NAN (nanPeerId != null) or used 'qr' method.
      // Checking nanPeerId ensures 'method=nearby' spoofed over UDP is rejected.
      // Known sources (reconnects) bypass this — they already proved they
      // had the QR code (or were approved) in their first join.
      final isNanPeer = packet.nanPeerId != null;
      if (!session.allowCodeJoin && !isNanPeer && method != 'qr' && !known) {
        AppLogger.w('GroupRepo', 'Join rejected: QR-only mode ($source)');
        Analytics.groupJoinRejected(reason: 'qr_only');
        _logHostReject(packet, 'qr_only', method: method);
        _sendJoinReject(packet, 0x05);
        return;
      }
      if (session.isLocked && (pin == null || pin != session.lockPin)) {
        AppLogger.w('GroupRepo', 'Join rejected: wrong PIN');
        Analytics.groupJoinRejected(reason: 'wrong_pin');
        _logHostReject(packet, 'wrong_pin', method: method);
        _sendJoinReject(packet, 0x01);
        return;
      }
      // A guest that is still counted takes no new slot, so its rejoin is
      // never "full".
      final cap = _guestCap(packet);
      if (cap != null &&
          !_roster.isAccepted(source) &&
          _roster.acceptedCount >= cap) {
        AppLogger.w(
          'GroupRepo',
          'Join rejected: event full (${_roster.acceptedCount}/$cap)',
        );
        Analytics.groupJoinRejected(reason: 'full');
        _logHostReject(packet, 'full', method: method);
        _sendJoinReject(packet, 0x03);
        return;
      }
      if (!session.allowLateJoin && _showStarted && !known) {
        AppLogger.w('GroupRepo', 'Join rejected: late join not allowed');
        Analytics.groupJoinRejected(reason: 'late_join');
        _logHostReject(packet, 'late_join', method: method);
        _sendJoinReject(packet, 0x04);
        return;
      }

      // Host-approval gate: queue new clients and wait for host action.
      // Known sources (rejoins) bypass the queue so reconnects work.
      if (session.requireApproval && !known) {
        final alreadyQueued = _pendingApprovals.any(
          (a) =>
              (a.packet.sourceAddress != null &&
                  a.packet.sourceAddress == packet.sourceAddress) ||
              (a.packet.nanPeerId != null &&
                  a.packet.nanPeerId == packet.nanPeerId),
        );
        if (!alreadyQueued) {
          if (_pendingApprovals.length >= 50) {
            AppLogger.w(
              'GroupRepo',
              'Approval queue full (50), rejecting $source',
            );
            _logHostReject(packet, 'full', method: method);
            _sendJoinReject(packet, 0x03);
            return;
          }
          final pending = PendingApproval(
            id: 'approval_${_approvalIdCounter++}',
            packet: packet,
            displayName: packet.sourceAddress ?? packet.nanPeerId ?? 'Guest',
            arrivedAt: DateTime.now(),
          );
          _pendingApprovals.add(pending);
          _pendingApprovalController.add(List.unmodifiable(_pendingApprovals));
          AppLogger.i('GroupRepo', 'Join queued for approval from $source');
        }
        return; // Hold — don't send ACK until host approves
      }

      // Only genuinely new clients raise the member count (not rejoins).
      final isNewClient = _roster.accept(source, _nowMs());
      if (isNewClient) _memberCountController.add(memberCount);
      _linkGuest(packet);
      AppLogger.i(
        'GroupRepo',
        'Client ${isNewClient ? "joined" : "re-joined"}. Members: $memberCount',
      );

      _sendJoinAck(packet, session);
    } catch (e) {
      AppLogger.e('GroupRepo', 'Failed to parse join request', e);
    }
  }

  /// Answer [request] on the channel it came on. Over UDP: unicast to the
  /// requester AND broadcast as a fallback. Broadcast is the proven-reliable
  /// host→client path — the same way the room-announce beacon reaches clients —
  /// whereas many APs silently drop client-to-client unicast even when broadcast
  /// floods fine. The client verifies the ack's roomId before accepting, so a
  /// broadcast ack can't pull a guest into the wrong room.
  void _sendJoinAck(BinaryPacket request, GroupSession session) {
    final ack = _joinAck(session);
    final peerId = request.nanPeerId;
    if (peerId != null) {
      _wifiAware.sendNanMessageNoWait(peerId, ack.toBytes());
      return;
    }
    final addr = request.sourceAddress;
    if (addr != null && addr.isNotEmpty) {
      _transport.send(ack, InternetAddress(addr), request.sourcePort ?? 4444);
    }
    _broadcastJoinAck();
  }

  BinaryPacket _joinAck(GroupSession session) => BinaryPacket(
    type: PacketType.joinAck,
    payload: _fitNanPayload(
      JoinAckCodec.buildAckMap(session: session, phase: _currentPhase),
      'eventName',
    ),
  );

  /// The broadcast ACK says the same to every guest, and broadcast is the
  /// slowest traffic there is on Wi-Fi: when a crowd joins at once, the first
  /// goes out right away and one more per [ackBroadcastGap] covers the rest.
  static const Duration ackBroadcastGap = Duration(milliseconds: 250);
  Timer? _ackBroadcastTimer;
  bool _ackBroadcastDue = false;

  void _broadcastJoinAck() {
    final session = _hostSession;
    if (session == null) return;
    if (_ackBroadcastTimer?.isActive ?? false) {
      _ackBroadcastDue = true;
      return;
    }
    _sendBroadcast(_joinAck(session));
    _ackBroadcastTimer = Timer(ackBroadcastGap, () {
      if (!_ackBroadcastDue) return;
      _ackBroadcastDue = false;
      _ackBroadcastTimer = null;
      _broadcastJoinAck();
    });
  }

  // ─── Host: approval queue actions ────────────────────────────────────────

  /// Approve a pending guest by approval ID. Sends JOIN_ACK and adds them.
  void approveGuest(String approvalId) {
    final index = _pendingApprovals.indexWhere((a) => a.id == approvalId);
    if (index < 0) return;
    final approval = _pendingApprovals.removeAt(index);
    _pendingApprovalController.add(List.unmodifiable(_pendingApprovals));

    final session = _hostSession;
    if (session == null) return;

    final source = _sourceOf(approval.packet) ?? 'unknown';
    if (_roster.accept(source, _nowMs())) {
      _memberCountController.add(memberCount);
    }
    _linkGuest(approval.packet);

    _sendJoinAck(approval.packet, session);
    AppLogger.i(
      'GroupRepo',
      'Approved guest $approvalId. Members: $memberCount',
    );
  }

  /// Reject a pending guest by approval ID. Sends JOIN_REJECT and removes them.
  void rejectGuest(String approvalId) {
    final index = _pendingApprovals.indexWhere((a) => a.id == approvalId);
    if (index < 0) return;
    final approval = _pendingApprovals.removeAt(index);
    _pendingApprovalController.add(List.unmodifiable(_pendingApprovals));
    _logHostReject(approval.packet, 'rejected');
    _sendJoinReject(approval.packet, 0x00); // 0x00 = general reject by host
    AppLogger.i('GroupRepo', 'Rejected guest $approvalId');
  }

  /// Auto-reject pending approvals that have been waiting longer than [_approvalTimeout].
  /// Called every 60 s by [_approvalExpiryTimer] while hosting.
  void _expireOldApprovals() {
    final cutoff = DateTime.now().subtract(_approvalTimeout);
    final expired = _pendingApprovals
        .where((a) => a.arrivedAt.isBefore(cutoff))
        .toList();
    if (expired.isEmpty) return;
    for (final a in expired) {
      _pendingApprovals.remove(a);
      _logHostReject(a.packet, 'timeout');
      _sendJoinReject(a.packet, 0x06); // 0x06 = timed out
      AppLogger.i(
        'GroupRepo',
        'Approval request from ${a.displayName} expired after 5 min',
      );
    }
    _pendingApprovalController.add(List.unmodifiable(_pendingApprovals));
  }

  /// Routes for an accepted guest — call BEFORE its JOIN_ACK goes out, so
  /// with the data-path arm on the host's responder request is already in
  /// place when the guest answers the ACK with its own (method-channel calls
  /// reach native in order).
  void _linkGuest(BinaryPacket packet) {
    final peerId = packet.nanPeerId;
    if (peerId == null) {
      _registerClientAddress(packet.sourceAddress);
      return;
    }
    // Sprint 1: track NAN peer for message fallback (no data path).
    _nanJoinedPeerIds.add(peerId);
    final session = _hostSession;
    if (_nanDataPath && session != null) {
      unawaited(_wifiAware.connect(peerId: peerId, roomId: session.roomId));
    }
  }

  int _lastPruneMs = 0;

  /// Drop guests silent for [GuestRoster.pruneAfterMs] and stop sending to
  /// them. Called every [_clientTimeoutCheckInterval]. They stay known: a
  /// heartbeat or rejoin brings them back without the join checks.
  void _pruneStaleClients() {
    // This phone slept: it could not have heard anyone.
    final now = _nowMs();
    final gap = now - _lastPruneMs;
    _lastPruneMs = now;
    if (gap > 2 * _clientTimeoutCheckInterval.inMilliseconds) {
      _roster.heardAll(now);
      return;
    }
    final stale = _roster.prune(_nowMs());
    if (stale.isEmpty) return;
    for (final source in stale) {
      // Source string matches both IP addresses and NAN peer IDs.
      _clientAddresses.removeWhere((a) => a.address == source);
      if (_nanJoinedPeerIds.remove(source) && _nanDataPath) {
        unawaited(_wifiAware.disconnect(peerId: source));
      }
      AppLogger.w(
        'GroupRepo',
        'Client $source timed out — members: $memberCount',
      );
    }
    _memberCountController.add(memberCount);
  }

  /// Send a join rejection back to the requester with a reason code.
  /// 0x01 = wrong PIN, 0x02 = not found, 0x03 = full.
  void _sendJoinReject(BinaryPacket request, int reasonCode) {
    final rejectPacket = BinaryPacket(
      type: PacketType.joinReject,
      payload: Uint8List.fromList([reasonCode]),
    );
    if (request.nanPeerId != null) {
      _wifiAware.sendNanMessageNoWait(
        request.nanPeerId!,
        rejectPacket.toBytes(),
      );
    } else {
      final addr = request.sourceAddress;
      final port = request.sourcePort ?? 4444;
      if (addr != null && addr.isNotEmpty) {
        _transport.send(rejectPacket, InternetAddress(addr), port);
      } else {
        _sendBroadcast(rejectPacket);
      }
    }
  }

  // ─── Client: join request send ────────────────────────────────────────────

  /// Wall-clock ms of the first join request of the current attempt (the
  /// user's tap, give or take). Retries within 60 s belong to the same
  /// attempt. The visualizer takes it once, at the first synced beat, for the
  /// join-to-sync time (issue-23); the next request starts a new attempt.
  int? consumeJoinRequestedAtMs() {
    final v = _joinRequestedAtMs;
    _joinRequestedAtMs = null;
    return v;
  }

  int? _joinRequestedAtMs;
  int _lastJoinRequestMs = 0;

  void _noteJoinRequest() {
    final now = _nowMs();
    if (_joinRequestedAtMs == null || now - _lastJoinRequestMs > 60000) {
      _joinRequestedAtMs = now;
    }
    _lastJoinRequestMs = now;
  }

  /// Send join request. Routes based on how the room was discovered:
  /// - NAN peer (isNanPeer=true): NAN message (no router) + UDP broadcast fallback.
  /// - mDNS peer (isNanPeer=false, has IP): UDP unicast + UDP broadcast fallback.
  /// - mDNS peer (isNanPeer=false, no IP): UDP broadcast only (iOS WiFi discovery).
  void sendJoinRequest(DiscoveredRoom room, {String? pin}) {
    _noteJoinRequest();
    final eventCode = room.roomId.startsWith('room_')
        ? room.roomId.substring(5)
        : room.roomId;
    _expectedEventCode = eventCode;
    final joinData = <String, String>{
      'eventCode': eventCode,
      'method': 'nearby', // NAN/discovered — always allowed by allowCodeJoin
    };
    if (pin != null) joinData['pin'] = pin;
    final payload = Uint8List.fromList(utf8.encode(jsonEncode(joinData)));
    final joinPacket = BinaryPacket(
      type: PacketType.joinRequest,
      payload: payload,
    );

    if (room.isNanPeer && room.hostAddress.isNotEmpty) {
      // NAN peer: use NAN message (no router needed)
      _wifiAware.sendNanMessageNoWait(room.hostAddress, joinPacket.toBytes());
      AppLogger.d(
        'GroupRepo',
        'Sent JOIN via NAN message to ${room.hostAddress}',
      );
    } else if (!room.isNanPeer && room.hostAddress.isNotEmpty) {
      // Sprint 5: mDNS/UDP peer with real IP — use UDP unicast
      updateHostAddress(room.hostAddress);
      try {
        _transport.send(joinPacket, InternetAddress(room.hostAddress), 4444);
        AppLogger.d(
          'GroupRepo',
          'Sent JOIN via UDP unicast to ${room.hostAddress}',
        );
      } catch (_) {}
    }

    // Always broadcast as fallback (QR/manual code + iOS-discovers-Android WiFi path)
    _sendBroadcast(joinPacket);
    AppLogger.d('GroupRepo', 'Sent JOIN via UDP broadcast');
  }

  /// Send join request by event code only (QR / manual entry).
  /// Uses UDP broadcast — requires shared LAN.
  /// [method]: 'qr' = scanned QR code, 'code' = manually typed code.
  void sendJoinRequestByCode(
    String eventCode, {
    String? pin,
    String method = 'code',
  }) {
    _noteJoinRequest();
    _expectedEventCode = eventCode;
    final joinData = <String, String>{'eventCode': eventCode, 'method': method};
    if (pin != null) joinData['pin'] = pin;
    final payload = Uint8List.fromList(utf8.encode(jsonEncode(joinData)));
    final joinPacket = BinaryPacket(
      type: PacketType.joinRequest,
      payload: payload,
    );
    // A free-account iPhone cannot broadcast: when Bonjour already found
    // this room, send the code straight to its host as well.
    final known = _lanDirect ? mdnsHostFor(eventCode) : null;
    if (known != null) {
      // Not recorded as the host address: the TXT record is unauthenticated,
      // so heartbeats go unicast only after a room-verified JOIN_ACK.
      try {
        _transport.send(joinPacket, InternetAddress(known), 4444);
      } catch (_) {}
    }
    _sendBroadcast(joinPacket);
    AppLogger.d('GroupRepo', 'Sent JOIN by code: $eventCode');
  }

  // ─── Host: sync packet routing ────────────────────────────────────────────

  /// Host: sync ticks sent per channel since [resetTxTicks] — 'nd' NAN data
  /// path (one native fan-out), 'udp' (unicast and/or broadcast), 'nm' NAN
  /// message (thinned to ~5 Hz). A guest's received count over the host's
  /// sent count is that channel's loss (issue-23 M1); a guest cannot tell a
  /// thinned NAN tick from a lost one by sequence number.
  Map<String, int> get txTicks => Map.unmodifiable(_txTicks);
  final Map<String, int> _txTicks = {};
  void resetTxTicks() => _txTicks.clear();
  void _countTx(BinaryPacket p, String channel) {
    if (p.type == PacketType.syncTick) {
      _txTicks[channel] = (_txTicks[channel] ?? 0) + 1;
    }
  }

  /// Send a packet — works in both directions:
  ///   host → clients : sync ticks, settings, show phase
  ///   client → host  : heartbeat (via _nanPeerIpv6 / broadcast)
  /// Called at up to 20 Hz — must be fast and non-blocking.
  void sendSyncPacket(BinaryPacket packet) {
    final bytes = packet.toBytes();

    // ── Client → host path ────────────────────────────────────────────────────
    // When running as a client (no host session, no known clients), route to the
    // host directly.  On NAN-only links the host's NAN IPv6 must be used because
    // UDP broadcast can't traverse a NAN data path (no router present).
    if (_hostSession == null &&
        _clientAddresses.isEmpty &&
        _nanClientIpv6List.isEmpty) {
      if (packet.type == PacketType.heartbeat && _hostNanPeerId != null) {
        // Heartbeats must carry our NAN peer ID: the host keys last-seen by the
        // source accepted at join time (peer ID) and cannot map a data-path
        // IPv6 back to it. 1 packet / 20 s — well within NAN message limits.
        _wifiAware.sendNanMessageNoWait(_hostNanPeerId!, bytes);
        return;
      }
      if (_nanPeerIpv6 != null) {
        // NAN data path established — send directly to host's link-local IPv6.
        _wifiAware.sendNanDataNoWait(bytes, _nanPeerIpv6!, _nanPort);
      } else if (_hostNanPeerId != null) {
        // NAN discovered but data path not yet up — use NAN message as fallback.
        _wifiAware.sendNanMessageNoWait(_hostNanPeerId!, bytes);
      } else {
        // No NAN — when net_low_latency_enabled is on and the host's IPv4 is
        // known, send unicast first so TimeSync avoids 802.11 broadcast DTIM
        // buffering, plus broadcast fallback so APs with client isolation still
        // deliver heartbeats and pings.
        if ((_netLowLatency || _lanDirect) && _hostUdpAddress != null) {
          _transport.sendBytes(bytes, _hostUdpAddress!, 4444);
          // The host answers every copy of a clock ping. While its answers
          // come in, the unicast copy is enough.
          if (packet.type == PacketType.timeSyncPing &&
              _pingTrust > 0) {
            if (--_pingTrust == 0) _pingTrust = -1;
            return;
          }
        }
        _sendBroadcastBytes(bytes);
      }
      return;
    }

    // ── Host → clients path ───────────────────────────────────────────────────

    // 1. NAN UDP — fastest, no router needed (Android 10+ clients with data
    // path). One platform call; native fans out over every live link.
    final nanClients = _nanClientIpv6List;
    if (nanClients.isNotEmpty) {
      _wifiAware.sendNanDataAllNoWait(bytes, _nanPort);
      _countTx(packet, 'nd');
    }

    // 2. UDP — unicast to known clients PLUS a broadcast fallback.
    // Many APs silently drop client-to-client unicast even when broadcast
    // floods fine (the same reason JOIN_ACK is broadcast — see
    // _handleJoinRequest). Without the broadcast, guests receive the JOIN_ACK
    // (broadcast) but never the sync ticks (unicast), so they stay on
    // "starting soon" and then time out as a false "host disconnected".
    // The client allowlists by source and verifies roomId, so a broadcast
    // tick can't pull a guest into the wrong room.
    final udpClients = _clientAddresses;
    final thin =
        packet.type == PacketType.syncTick && !_changesLight(packet.payload);
    if (thin && udpClients.length > _unicastRotateThreshold) {
      // Large rooms, nothing new to show: take turns (see
      // [_unicastRotateThreshold]). Up to 48 guests this costs what 12 do.
      final share = max(_unicastRotateThreshold, (udpClients.length + 3) >> 2);
      for (var i = 0; i < share; i++) {
        _transport.sendBytes(
          bytes,
          udpClients[(_unicastRotation + i) % udpClients.length],
          4444,
        );
      }
      _unicastRotation = (_unicastRotation + share) % udpClients.length;
    } else {
      for (final addr in udpClients) {
        _transport.sendBytes(bytes, addr, 4444);
      }
    }
    if (udpClients.isNotEmpty ||
        (nanClients.isEmpty && _nanJoinedPeerIds.isEmpty)) {
      _sendBroadcastBytes(bytes);
      _countTx(packet, 'udp');
    }

    // 3. Sprint 1: NAN message fallback for joined peers without a data path
    // (beyond the ~4–8 links a chip holds, data-path arm off, or link not up
    // yet). Peers in [_nanLinkedPeerIds] already got the packet in step 1.
    // Rate-limited to stay within the NAN message rate limit (~255/sec).
    final unlinked = _nanJoinedPeerIds.difference(_nanLinkedPeerIds);
    if (unlinked.isNotEmpty) {
      final now = _nowMs();
      // Adaptive interval: total NAN messages/sec must stay under ~255.
      // At 200 ms base and N peers we send N*5 msg/s — fine up to ~50 peers,
      // but scale the interval beyond 12 to keep headroom for join/heartbeat.
      final overflow = unlinked.length;
      final intervalMs = overflow > 12
          ? (overflow * 25).clamp(_nanMsgSyncIntervalMs, 2000)
          : _nanMsgSyncIntervalMs;
      // Only the high-rate grid tick is thinned. Control packets (showPhase,
      // settings, heartbeat, audience commands, basicShow) are rare and some
      // are never re-sent, so they always go out — before, they shared the
      // tick's 200 ms gate and reached message-only guests ~1 time in 6, and
      // a lost showPhase left a guest stuck in waiting/paused.
      final isTick = packet.type == PacketType.syncTick;
      if (!isTick || now - _lastNanMsgSyncMs >= intervalMs) {
        if (isTick) _lastNanMsgSyncMs = now;
        if (bytes.length <= nanMessageMaxBytes) {
          _wifiAware.sendNanMessageManyNoWait(unlinked.toList(), bytes);
          _countTx(packet, 'nm');
        } else {
          AppLogger.w(
            'GroupRepo',
            'NAN message skipped: ${packet.type} is ${bytes.length} B > $nanMessageMaxBytes B',
          );
        }
      }
    }
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────

  /// Smallest NAN follow-up message / service-specific-info every chip must
  /// accept (Wi-Fi Aware spec minimum; Android exposes the real value through
  /// Characteristics.getMaxServiceSpecificInfoLength). Larger sends are dropped
  /// by the framework with only a log line, so the guest silently misses them.
  static const int nanMessageMaxBytes = 255;

  /// JSON-encodes [data] so that, with a [headerBytes] packet header, it fits a
  /// NAN message: the free-text field [shrinkKey] (an event name, up to 40
  /// characters of any script) is shortened until it does. Everything else in
  /// these maps is short and fixed. Used for packets that also travel over UDP,
  /// which has no such limit — the trim only matters for long non-Latin names.
  @visibleForTesting
  static Uint8List fitNanPayloadForTest(
    Map<String, dynamic> data,
    String shrinkKey, {
    int headerBytes = 7,
  }) =>
      _fitNanPayload(data, shrinkKey, headerBytes: headerBytes);

  static Uint8List _fitNanPayload(
    Map<String, dynamic> data,
    String shrinkKey, {
    int headerBytes = 7,
  }) {
    var out = Uint8List.fromList(utf8.encode(jsonEncode(data)));
    final name = data[shrinkKey];
    if (name is! String) return out;
    var runes = name.runes.toList();
    while (out.length + headerBytes > nanMessageMaxBytes && runes.isNotEmpty) {
      runes = runes.sublist(0, runes.length - 1);
      out = Uint8List.fromList(
        utf8.encode(
          jsonEncode({...data, shrinkKey: String.fromCharCodes(runes)}),
        ),
      );
    }
    return out;
  }

  void _registerClientAddress(String? address) {
    if (address == null || address.isEmpty) return;
    if (_clientAddresses.any((a) => a.address == address)) return;
    try {
      _clientAddresses.add(InternetAddress(address));
    } catch (_) {}
  }

  // ─── Host transport restart (after app resume) ───────────────────────────

  /// Restart the host UDP socket after the app was backgrounded.
  /// Called by VisualizerScreen on resume when role == host.
  /// The show and Home may both ask on the same resume: they share one restart.
  Future<void> restartHostTransport() => _restart(_restartHostTransport);

  Future<void>? _restarting;
  Future<void> _lastRestart = Future.value();
  int _stops = 0;

  /// One restart at a time. Another ask joins it until the new socket begins to
  /// open, and waits its turn after that: the app may have gone to the
  /// background again and closed that socket.
  Future<void> _restart(Future<void> Function(int stops) run) {
    final waiting = _restarting;
    if (waiting != null) return waiting;
    final stops = _stops;
    final restart = _lastRestart.then((_) => run(stops));
    _restarting = restart;
    _lastRestart = restart
        .catchError((Object _) {})
        .whenComplete(() {
          if (identical(_restarting, restart)) _restarting = null;
        });
    return restart;
  }

  /// Back from the background with a room under a page that is not the show
  /// (Setup, the join page). iOS takes the socket of a suspended app away.
  Future<void> restartTransport() =>
      _hostSession != null ? restartHostTransport() : restartClientTransport();

  Future<void> _restartHostTransport(int stops) async {
    if (_hostSession == null || stops != _stops) return;
    // Guests could not be heard meanwhile. Keep them, so the light comes back
    // with the first tick instead of with their next rejoin.
    _roster.heardAll(_nowMs());
    // Always stop first — the pause-time stop() may not have completed yet
    // because didChangeAppLifecycleState cannot await async calls.
    await _transport.stop();
    await _refreshSubnetBroadcasts();
    if (stops != _stops) return; // the room was closed meanwhile
    _restarting = null;
    await _transport.startHost(4444);
    if (stops != _stops) return;
    _packetSubscription?.cancel().ignore();
    _packetSubscription = _transport.packets.listen(_onHostPacket);
    _udpMergeSubscription?.cancel().ignore();
    _udpMergeSubscription = _transport.packets.listen(_mergePacket);
    // Re-arm periodic timers if they were cancelled during stop().
    _approvalExpiryTimer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      _expireOldApprovals();
    });
    _clientTimeoutTimer ??= Timer.periodic(_clientTimeoutCheckInterval, (_) {
      _pruneStaleClients();
    });
    _announceTimer ??= Timer.periodic(
      _announceInterval,
      (_) => _announceTick(),
    );
    _publishedIp = null; // the advert may have died in the background
    _hostHeartbeatTimer ??= Timer.periodic(_hostHeartbeatInterval, (_) {
      sendSyncPacket(
        BinaryPacket(type: PacketType.heartbeat, payload: Uint8List(0)),
      );
    });
    AppLogger.d('GroupRepo', 'Host UDP transport restarted after resume');
  }

  // ─── Client transport restart (after app resume) ──────────────────────────

  /// Restart the client UDP socket and re-feed packets into the merged stream.
  /// Called by VisualizerScreen on resume when role == client.
  /// The UDP isolate is killed on pause; without this, the merged stream stays
  /// silent after resume and the client never receives sync ticks again.
  Future<void> restartClientTransport() => _restart(_restartClientTransport);

  Future<void> _restartClientTransport(int stops) async {
    if (stops != _stops) return;
    if (_clientDiscovering && _nanRoomRefreshTimer == null) {
      _startRoomRefresh(); // see [pauseDiscovery]
      if (_lanDirect) unawaited(_startMdnsBrowse());
    }
    // Always stop before starting — the pause-time stop() is fire-and-forget
    // (unawaited in didChangeAppLifecycleState), so isRunning may still be true
    // even though the socket is dead. A clean stop → start ensures a fresh socket.
    await _transport.stop();
    await _refreshSubnetBroadcasts();
    if (stops != _stops) return; // the guest left meanwhile
    _restarting = null;
    await _transport.startClient();
    if (stops != _stops) return;
    _udpMergeSubscription?.cancel().ignore();
    _udpMergeSubscription = _transport.packets.listen((packet) {
      _udpRxCount++;
      _mergePacket(packet);
    });
    AppLogger.d('GroupRepo', 'Client UDP transport restarted after resume');
  }

  // ─── Client: rejoin request ────────────────────────────────────────────────

  /// Re-send a JOIN_REQUEST for an existing session.
  /// Used by the "Reconnect" button when the host comes back after going offline.
  /// The host will respond with JOIN_ACK, which clears the connection-lost state.
  ///
  /// When a host drops out, every guest notices in the same instant and would
  /// ask again in the same instant: each waits a random moment first.
  void sendRejoinRequest(String eventCode, {String? pin}) {
    _expectedEventCode = eventCode;
    _rejoinTimer?.cancel();
    final delayMs = _rejoinDelayMs();
    if (delayMs <= 0) {
      _sendRejoin(eventCode, pin);
    } else {
      _rejoinTimer = Timer(
        Duration(milliseconds: delayMs),
        () => _sendRejoin(eventCode, pin),
      );
    }
  }

  final int Function() _rejoinDelayMs;
  Timer? _rejoinTimer;

  /// The guest leaves the show: a request still waiting would put it back in.
  void cancelRejoin() => _rejoinTimer?.cancel();

  void _sendRejoin(String eventCode, String? pin) {
    final joinData = <String, String>{'eventCode': eventCode};
    if (pin != null) joinData['pin'] = pin;
    final payload = Uint8List.fromList(utf8.encode(jsonEncode(joinData)));
    final joinPacket = BinaryPacket(
      type: PacketType.joinRequest,
      payload: payload,
    );
    if (_netLowLatency || _lanDirect) {
      // Where the host was, and where Bonjour sees it now: a host that comes
      // back may have another address, and an iPhone cannot broadcast.
      for (final ip in {_hostUdpAddress?.address, mdnsHostFor(eventCode)}) {
        if (ip != null) _transport.send(joinPacket, InternetAddress(ip), 4444);
      }
    }
    // Broadcast fallback
    _sendBroadcast(joinPacket);
    // Also try via NAN message to previously known host peer
    if (_hostNanPeerId != null) {
      _wifiAware.sendNanMessageNoWait(_hostNanPeerId!, joinPacket.toBytes());
    }
    AppLogger.d('GroupRepo', 'Sent rejoin request for code $eventCode');
  }

  // ─── Lifecycle ────────────────────────────────────────────────────────────

  // In-flight stop(). Screens call stop() from dispose() without awaiting it, so
  // re-entering group mode quickly let the old stop() cancel the NEW session's
  // subscriptions and detach its NAN session halfway through start.
  Future<void>? _pendingStop;

  Future<void> _awaitPendingStop() async {
    final pending = _pendingStop;
    if (pending == null) return;
    // A failed teardown must not fail the next start; it only has to be over.
    try {
      await pending;
    } catch (_) {}
  }

  Future<void> stop() {
    final run = _stop();
    _pendingStop = run;
    return run.whenComplete(() {
      if (identical(_pendingStop, run)) _pendingStop = null;
    });
  }

  Future<void> _stop() async {
    _stops++;
    _restarting = null;
    _basicTimer?.cancel();
    _basicTimer = null;
    basicLink.reset();
    _basicHostAddress = null;
    _hostUdpAddress = null;
    _expectedEventCode = null;
    _pingTrust = 0;
    _rejoinTimer?.cancel();
    _ackBroadcastTimer?.cancel();
    _ackBroadcastTimer = null;
    _ackBroadcastDue = false;
    _publishedIp = null;
    _subnetBroadcastAddresses = const [];
    _udpRxCount = 0;
    _bleHotspotByRoomId.clear();
    _activeHotspotCredentials = null;
    if (!_hotspotCredentialsController.isClosed) {
      _hotspotCredentialsController.add(null);
    }
    // If we're the host, tell guests the session is truly ending BEFORE we tear
    // down the transport. This is the single authoritative "Show ended" signal:
    // leaving the visualizer back to setup sends showPhase(3) (paused) instead,
    // because the session stays alive. UDP is lossy, so send a short burst.
    if (_hostSession != null) {
      for (var i = 0; i < 3; i++) {
        sendShowPhase(2, 1);
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
    _hostHeartbeatTimer?.cancel();
    _hostHeartbeatTimer = null;
    await _packetSubscription?.cancel();
    await _udpMergeSubscription?.cancel();
    await _announceRxSubscription?.cancel();
    await _nanDataSubscription?.cancel();
    await _wifiAwareSubscription?.cancel();
    await _bleSubscription?.cancel();
    await _bleIosHostSubscription?.cancel();
    _packetSubscription = null;
    _udpMergeSubscription = null;
    _announceRxSubscription = null;
    _nanDataSubscription = null;
    _wifiAwareSubscription = null;
    _bleSubscription = null;
    _bleIosHostSubscription = null;
    _nanRoomRefreshTimer?.cancel();
    _nanRoomRefreshTimer = null;
    _approvalExpiryTimer?.cancel();
    _approvalExpiryTimer = null;
    _clientTimeoutTimer?.cancel();
    _clientTimeoutTimer = null;
    _announceTimer?.cancel();
    _announceTimer = null;
    _stopBeaconUpdates();
    _roster.reset();
    _joinLimiter.reset();
    _hostSession = null;
    _showStarted = false;
    _currentPhase = 0;
    _clientAddresses.clear();
    _nanClientIpv6List = [];
    _nanPeerIpv6 = null;
    _hostNanPeerId = null;
    _nanDataPath = false;
    _netLowLatency = false;
    _lanDirect = false;
    _mdnsRooms.clear();
    _mdnsBrowseTicks = 0;
    _nanLinkedPeerIds = {};
    _nanAvailable = false;
    _clientDiscovering = false;
    _nanWarningEmitted = false;
    _nanStarting = false;
    _nanJoinedPeerIds.clear();
    _lastNanMsgSyncMs = 0;
    _pendingApprovals.clear();
    if (!_pendingApprovalController.isClosed) {
      _pendingApprovalController.add(const []);
    }

    try {
      await _wifiAware.stop();
    } catch (_) {}
    // Stop BLE hotspot scanning on all platforms
    await _ble.stopScanning();
    if (Platform.isAndroid) {
      await _ble.stopAdvertising();
      await _ble.stopHotspot();
      await leaveHotspotNetwork();
      await _ble.stopScanningForIosHost(); // Sprint 6
    } else if (Platform.isIOS) {
      await _ble.stopHostAdvertising(); // Sprint 6
    }
    await _transport.stop();
  }

  void dispose() {
    _rejoinTimer?.cancel();
    _ackBroadcastTimer?.cancel();
    _nanRoomRefreshTimer?.cancel();
    _approvalExpiryTimer?.cancel();
    _clientTimeoutTimer?.cancel();
    _announceTimer?.cancel();
    _stopBeaconUpdates();
    _hostHeartbeatTimer?.cancel();
    _packetSubscription?.cancel();
    _udpMergeSubscription?.cancel();
    _announceRxSubscription?.cancel();
    _nanDataSubscription?.cancel();
    _wifiAwareSubscription?.cancel();
    _bleSubscription?.cancel();
    _bleIosHostSubscription?.cancel();
    _discoveryController.close();
    _mergedController.close();
    _memberCountController.close();
    _pendingApprovalController.close();
    _hotspotJoinPendingController.close();
    _hotspotCredentialsController.close();
    _networkWarningController.close();
  }
}
