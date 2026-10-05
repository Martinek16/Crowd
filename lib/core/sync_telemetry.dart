import '../audio/swap_scheduler.dart';

/// Group sync quality, step M0 (work/crowd-sync-kakovost-spec.md, issue-23):
/// what each phone reports so the click test (`tools/sync_clicks.py`) can be
/// checked against it, plus the beat detection that drives the click.
///
/// Pure: wall-clock ms come in as arguments, nothing here reads a clock.
///
/// Flags (numeric, on at >= 0.5, both default OFF):
///   sync_tel_enabled   — per-beat host times, unsynced time by reason,
///                        sync channel counts, join-to-sync time, clock
///                        source/error in grid_diag.
///   sync_click_enabled — every grid beat plays a short tone (debug only:
///                        audible, never on a real show).
///
/// A "beat" is a beat boundary of the SHARED grid (the same SwapScheduler the
/// colour swap reads), crossed on the render ticker — so it carries the same
/// frame quantisation as the displayed swap. Host time is this phone's
/// estimate (localMs − clock offset); the host's own is exact by definition.
/// Its error is what the click test measures.
class SyncTelemetry {
  bool telemetryEnabled = false;
  bool clickEnabled = false;

  bool get active => telemetryEnabled || clickEnabled;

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
    clickEnabled = on('sync_click_enabled');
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
  Map<String, dynamic> summary({int? toneHz}) {
    final deltas = <int>[];
    for (var i = 1; i < _beatHostMs.length; i++) {
      deltas.add(_beatHostMs[i] - _beatHostMs[i - 1]);
    }
    return {
      'e': 'sync_sum',
      'v': 1,
      'show_ms': _showMs,
      'unsync': Map<String, int>.from(_unsyncMs),
      'ch': Map<String, int>.from(_ticksByChannel),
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
