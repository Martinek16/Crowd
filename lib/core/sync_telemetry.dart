import '../audio/grid_descriptor.dart';
import '../audio/swap_scheduler.dart';
import 'binary_protocol.dart';

/// Group sync quality, step M0 (work/crowd-sync-kakovost-spec.md, issue-23):
/// what each phone reports so the click test (`tools/sync_clicks.py`) can be
/// checked against it, plus the beat detection that drives the click.
///
/// Pure: wall-clock ms come in as arguments, nothing here reads a clock.
///
/// Flags (numeric, on at >= 0.5, both default OFF):
///   sync_tel_enabled   — per-beat host times, unsynced time by reason,
///                        sync channel counts, join-to-sync time, clock
///                        source/error in grid_diag, per-channel receive
///                        statistics of the host's sync ticks.
///   sync_click_enabled — every grid beat plays a short tone (debug only:
///                        audible). Only on the devices listed in
///                        `sync_click_devices` (device ids, list or comma
///                        string; an entry of 8+ characters matches as a
///                        prefix). No list, no click.
///
/// A "beat" is a beat boundary of the SHARED grid (the same SwapScheduler the
/// colour swap reads), crossed on the render ticker — so it carries the same
/// frame quantisation as the displayed swap. Host time is this phone's
/// estimate (localMs − clock offset); the host's own is exact by definition.
/// Its error is what the click test measures.
class SyncTelemetry {
  bool telemetryEnabled = false;
  bool _clickFlag = false;
  Set<String> _clickDevices = const {};
  String? _deviceId;

  /// This phone plays the click: flag on AND its id is in the list.
  bool get clickEnabled => _clickFlag && _listed(_deviceId);

  bool get active => telemetryEnabled || clickEnabled;

  /// The click flag is on but this device is not in the list — say so in the
  /// log, with the id to add.
  bool get clickFlagButUnlisted => _clickFlag && !_listed(_deviceId);

  /// Set once the device id has loaded (async); [clickEnabled] follows.
  set deviceId(String? id) => _deviceId = id;

  /// Every phone plays its click this long after the beat crossing. The same
  /// constant on every phone, so it cancels in phone-to-phone differences; it
  /// only has to exceed the audio output buffer so no click is late.
  static const int clickDelayMs = 300;

  /// Click tones, Hz. `tools/sync_clicks.py` holds the same table. 250 Hz
  /// apart, 2900-5400, so a distorting speaker's 2nd/3rd harmonic (>= 5800)
  /// clears every tone and its guard bands.
  static const List<int> toneTableHz = [
    2900, 3150, 3400, 3650, 3900, 4150, //
    4400, 4650, 4900, 5150, 5400,
  ];

  /// ~33 min at 120 BPM. Later beats are counted, not stored.
  static const int maxBeats = 4000;

  /// Tone for a phone from its avatar seed (six hex characters, shown on
  /// screen). Two phones on the same tone: give one a different avatar.
  static int toneHzFor(String avatarSeed) {
    final v = int.tryParse(avatarSeed, radix: 16) ?? avatarSeed.hashCode;
    return toneTableHz[v.abs() % toneTableHz.length];
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    bool on(String k) {
      final v = cfg[k];
      return v is num && v >= 0.5;
    }

    telemetryEnabled = on('sync_tel_enabled');
    _clickFlag = on('sync_click_enabled');
    _clickDevices = parseDeviceList(cfg['sync_click_devices']);
  }

  /// `sync_click_devices`: a JSON list or a comma-separated string of ids.
  /// Anything else (number, map, null) is an empty list.
  static Set<String> parseDeviceList(Object? v) {
    final Iterable<Object?> raw = v is List
        ? v
        : v is String
        ? v.split(',')
        : const [];
    return {
      for (final e in raw)
        if (e is String && e.trim().isNotEmpty) e.trim().toLowerCase(),
    };
  }

  bool _listed(String? id) {
    if (id == null || id.isEmpty) return false;
    final me = id.toLowerCase();
    return _clickDevices.any(
      (d) => d == me || (d.length >= 8 && me.startsWith(d)),
    );
  }

  // ── beat crossing ─────────────────────────────────────────────────────────
  int _epoch = -1;
  int _seed = 0;

  // ── evidence ──────────────────────────────────────────────────────────────
  final List<int> _beatHostMs = [];
  int _beats = 0;
  final Map<String, int> _unsyncMs = {};
  int _showMs = 0;
  int _lastFrameMs = 0;
  final Map<String, int> _ticksByChannel = {};
  final Map<String, SyncRxStats> _rx = {};
  String? _ageClock;
  int? _joinToSyncMs;
  bool _synced = false;
  int _clicks = 0;
  int _clicksLate = 0;
  bool _clickDead = false;

  int get beats => _beats;
  int? get joinToSyncMs => _joinToSyncMs;

  void reset() {
    _epoch = -1;
    _seed = 0;
    _beatHostMs.clear();
    _beats = 0;
    _unsyncMs.clear();
    _showMs = 0;
    _lastFrameMs = 0;
    _ticksByChannel.clear();
    _rx.clear();
    _ageClock = null;
    _joinToSyncMs = null;
    _synced = false;
    _clicks = 0;
    _clicksLate = 0;
    _clickDead = false;
  }

  /// Per frame while the grid is ready. True when this frame is the first one
  /// past a new beat boundary. A new [epoch] (host re-anchor) only re-seeds:
  /// its first crossing counts from the next boundary. Same jitter rule as the
  /// colour swap ([SwapScheduler.shouldAct]): a one-step drop holds, a drop of
  /// two or more adopts the new timeline without counting a beat.
  bool beatAt({
    required int hostMs,
    required int beatIndex,
    required int epoch,
  }) {
    if (epoch != _epoch) {
      _epoch = epoch;
      _seed = beatIndex;
      return false;
    }
    if (!SwapScheduler.shouldAct(beatIndex, _seed)) return false;
    final forward = beatIndex > _seed;
    _seed = beatIndex;
    if (!forward) return false;
    _beats++;
    if (telemetryEnabled && _beatHostMs.length < maxBeats) {
      _beatHostMs.add(hostMs);
    }
    return true;
  }

  /// Per frame for the whole show. [unsyncReason] null = the display follows
  /// a fresh shared grid; otherwise why it does not (see the visualizer).
  void frame(int nowMs, String? unsyncReason) {
    final dt = _lastFrameMs == 0 ? 0 : (nowMs - _lastFrameMs).clamp(0, 200);
    _lastFrameMs = nowMs;
    _showMs += dt;
    if (unsyncReason != null) {
      _unsyncMs[unsyncReason] = (_unsyncMs[unsyncReason] ?? 0) + dt;
    }
  }

  /// Channel a first-copy sync tick came over: 'nm' NAN message, 'nd' NAN
  /// data path, 'udp'.
  void noteTick(String channel) {
    _ticksByChannel[channel] = (_ticksByChannel[channel] ?? 0) + 1;
  }

  /// EVERY copy of a host sync tick as it arrives, before the cross-channel
  /// dedupe: [recvMs] local wall clock, [seq] the packet sequence number,
  /// [ageMs] = host-clock estimate at receipt − the host's send time from the
  /// packet (null while the clock is not ready), taken on [ageClock] ('ts2' or
  /// 'ow'). The summary's `age_clock` is 'mixed' when the clock changed.
  void noteRx(
    String channel, {
    required int recvMs,
    required int seq,
    int? ageMs,
    String? ageClock,
  }) {
    (_rx[channel] ??= SyncRxStats()).add(recvMs: recvMs, seq: seq, ageMs: ageMs);
    if (ageMs != null && ageClock != null && _ageClock != ageClock) {
      _ageClock = _ageClock == null ? ageClock : 'mixed';
    }
  }

  /// A guest received [packet], a host syncTick (any copy, any channel). The
  /// age is on [hostClock] (null while the clock is not ready): on the one-way
  /// clock that is the delay ABOVE the window's fastest packet, on ts2 the
  /// real one-way delay.
  void noteSyncTick(
    BinaryPacket packet, {
    required int recvMs,
    double Function(num localMs)? hostClock,
    String? ageClock,
  }) {
    final hostSendMs = GridDescriptor.hostTimeInSyncTick(packet.payload);
    noteRx(
      channelOf(
        sourceAddress: packet.sourceAddress,
        nanPeerId: packet.nanPeerId,
      ),
      recvMs: recvMs,
      seq: packet.sequence,
      ageMs: hostClock != null && hostSendMs != null
          ? (hostClock(recvMs) - hostSendMs).round()
          : null,
      ageClock: ageClock,
    );
  }

  static String channelOf({String? sourceAddress, String? nanPeerId}) {
    if (sourceAddress != null && sourceAddress.contains(':')) return 'nd';
    if (nanPeerId != null) return 'nm';
    return 'udp';
  }

  /// The first beat shown off a fresh grid. [joinRequestedAtMs] is the first
  /// join request of this attempt; ignored when missing or older than 2 min
  /// (a rejoin long after the tap is not a join time).
  void firstSynced(int nowMs, int? joinRequestedAtMs) {
    if (_synced) return;
    _synced = true;
    if (joinRequestedAtMs == null) return;
    final ms = nowMs - joinRequestedAtMs;
    if (ms >= 0 && ms <= 120000) _joinToSyncMs = ms;
  }

  /// Adds one player run (the player stops on every pause).
  void clicksPlayed({
    required int played,
    required int late,
    bool dead = false,
  }) {
    _clicks += played;
    _clicksLate += late;
    _clickDead |= dead;
  }

  /// Session-end summary event. Beat host times are delta-coded from `b0`.
  /// [txTicks]: the host's sent sync ticks per channel (host sessions only).
  Map<String, dynamic> summary({int? toneHz, Map<String, int>? txTicks}) {
    final deltas = <int>[];
    for (var i = 1; i < _beatHostMs.length; i++) {
      deltas.add(_beatHostMs[i] - _beatHostMs[i - 1]);
    }
    return {
      'e': 'sync_sum',
      'v': 2,
      'show_ms': _showMs,
      'unsync': Map<String, int>.from(_unsyncMs),
      'ch': Map<String, int>.from(_ticksByChannel),
      if (_rx.isNotEmpty)
        'rx': {for (final e in _rx.entries) e.key: e.value.summary()},
      'age_clock': ?_ageClock,
      if (txTicks != null && txTicks.isNotEmpty)
        'tx': Map<String, int>.from(txTicks),
      'beats_n': _beats,
      if (_beatHostMs.isNotEmpty) 'b0': _beatHostMs.first,
      if (deltas.isNotEmpty) 'bd': deltas,
      if (_joinToSyncMs != null) 'join_sync_ms': _joinToSyncMs,
      if (clickEnabled)
        'click': {
          'n': _clicks,
          'late': _clicksLate,
          if (_clickDead) 'dead': 1,
          'hz': ?toneHz,
        },
    };
  }
}

/// Receive statistics of one channel's sync ticks (issue-23 M1): spacing
/// between arrivals, age at arrival, and loss by sequence number.
///
/// Bursts show twice: in `gap` (p50 near 0 while p95/max sit at the burst
/// period) and in `gap_hist`, whose buckets are wide enough to read a
/// ~500 ms burst cycle at a glance: `burst` is the share of gaps < 10 ms.
/// `loss` counts sequence numbers missing between the first and the highest
/// seen; on 'nm' the host sends only every ~6th tick (5 Hz), so its loss is
/// read against the host's `tx.nm`, not from this field.
class SyncRxStats {
  /// Upper bounds (ms) of [gap_hist] buckets; the last bucket is open.
  static const List<int> gapBucketsMs = [10, 50, 150, 300, 450, 600];

  /// ~30 min at 30 Hz; later arrivals are counted, not stored.
  static const int maxSamples = 60000;

  int n = 0;
  int dup = 0;
  int? _lastRecvMs;

  /// Last 128 sequence numbers seen, by `seq & 127`: a second copy of a
  /// recent tick on the same channel (UDP unicast AND broadcast, the
  /// broadcast held back to the DTIM beacon) is a dup, not a sample.
  final List<int> _seen = List<int>.filled(128, -1);
  final List<int> _gaps = [];
  final List<int> _ages = [];
  final List<int> _hist = List.filled(gapBucketsMs.length + 1, 0);

  // Sequence accounting, per segment (a host restart starts a new one).
  int _segFirst = -1;
  int _segMax = -1;
  int _expectedClosed = 0;
  int _received = 0;

  void add({required int recvMs, required int seq, int? ageMs}) {
    // A host restart (sequence far back) opens a new segment and forgets
    // the old window, so its first ticks are not taken for dups.
    final newSegment = _segMax < 0 || seq < _segMax - 64;
    if (newSegment) {
      _seen.fillRange(0, _seen.length, -1);
    } else if (_seen[seq & 127] == seq) {
      dup++;
      return;
    }
    _seen[seq & 127] = seq;
    n++;
    final last = _lastRecvMs;
    if (last != null) {
      final gap = (recvMs - last).clamp(0, 1 << 30);
      if (_gaps.length < maxSamples) _gaps.add(gap);
      var b = 0;
      while (b < gapBucketsMs.length && gap >= gapBucketsMs[b]) {
        b++;
      }
      _hist[b]++;
    }
    _lastRecvMs = recvMs;
    if (ageMs != null && _ages.length < maxSamples) _ages.add(ageMs);
    if (newSegment) {
      if (_segMax >= 0) _expectedClosed += _segMax - _segFirst + 1;
      _segFirst = seq;
      _segMax = seq;
    } else if (seq > _segMax) {
      _segMax = seq;
    }
    _received++;
  }

  int get expected =>
      _expectedClosed + (_segMax >= 0 ? _segMax - _segFirst + 1 : 0);

  Map<String, dynamic> summary() {
    final exp = expected;
    return {
      'n': n,
      if (dup > 0) 'dup': dup,
      'gap': _pcts(_gaps),
      'gap_hist': List<int>.from(_hist),
      if (_gaps.isNotEmpty)
        'burst': _round3(_gaps.where((g) => g < 10).length / _gaps.length),
      if (_ages.isNotEmpty) 'age': _pcts(_ages),
      if (exp > 0) 'loss': _round3(((exp - _received) / exp).clamp(0.0, 1.0)),
    };
  }

  static double _round3(num v) => (v * 1000).round() / 1000;

  /// Nearest-rank p50/p95 and max; empty input → empty map.
  static Map<String, int> _pcts(List<int> v) {
    if (v.isEmpty) return const {};
    final s = List<int>.from(v)..sort();
    int rank(double q) => s[((q * s.length).ceil() - 1).clamp(0, s.length - 1)];
    return {'p50': rank(0.50), 'p95': rank(0.95), 'max': s.last};
  }
}
