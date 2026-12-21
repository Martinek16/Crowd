import 'dart:collection';
import 'dart:typed_data';

/// Two-way (NTP-style) clock-offset estimator between a client and the host.
///
/// WHY: the existing one-way estimator ([ClockSync]) recovers
/// `offset + minOneWayDelay` — each client's offset silently absorbs its own
/// minimum network delay. On a mixed room that delay differs per transport:
/// NAN data path ~1 ms, LAN unicast ~2–5 ms, AP broadcast ~5–15 ms. Two phones
/// on different channels therefore disagree by the *difference* of those
/// minima (measured 5–15 ms cross-device spread in grid_swap telemetry), and
/// no amount of averaging removes a systematic bias. A round-trip cancels the
/// symmetric part of the path delay entirely: the residual error is only the
/// path ASYMMETRY / 2, typically ≤ 1–2 ms on local Wi-Fi.
///
/// Exchange (client-initiated):
///   t0 = clientTxMs   client sends ping carrying t0
///   t1 = hostRxMs     host stamps arrival
///   t2 = hostTxMs     host stamps pong send (echoes t0, t1, t2)
///   t3 = localRecvMs  client stamps pong arrival
///   rtt    = (t3 − t0) − (t2 − t1)          (host processing excluded)
///   offset = ((t0 − t1) + (t3 − t2)) / 2    (client − host, same sign
///                                            convention as ClockSync:
///                                            hostTime = localMs − offsetMs)
///
/// Robustness:
/// - Min-RTT selection over a sliding window: the least-delayed round trip has
///   the tightest asymmetry bound, so its offset is the target estimate.
///   Jittery/queued samples are kept but never win.
/// - Slew limiting on the EXPOSED offset: the target may snap by a few ms when
///   a better sample arrives; the exposed offset approaches it at
///   ≤ [_slewMsPerS] so the swap grid never visibly lurches. A large error
///   (> [_jumpThreshMs], e.g. OS NTP step) jumps immediately — correctness
///   over smoothness.
/// - Join burst: [burstCount] pings spaced [burstSpacingMs] give a converged
///   offset in <1 s instead of waiting for the 4 s one-way window to fill.
///
/// Dark launch: `_enabled = false` in Dart; field enables per app version via
/// `ts2_enabled`. When off (or before the first pong) callers fall back to the
/// one-way ClockSync estimate, so mixed-version rooms keep working — an old
/// host simply never answers pings (unknown packet type is ignored).
///
/// Pure Dart, deterministic: all timestamps are passed in, never read inside.
class TimeSync {
  bool _enabled = false;
  bool _skewEnabled = false;

  // Config (ts2_*), clamped in [applyRemoteConfig].
  double _windowMs = 10000.0;
  double _maxRttMs = 1500.0;
  double _slewMsPerS = 3.0;
  double _jumpThreshMs = 25.0;
  double _maxSkewPpm = 300.0;
  int _burstCount = 8;
  int _burstSpacingMs = 60;
  int _intervalMs = 1000;

  // (localRecvMs, offset, rtt) samples in arrival order; front is oldest.
  final Queue<_PongSample> _window = Queue<_PongSample>();

  bool _hasEstimate = false;
  double _offsetMs = 0.0; // exposed, slew-limited anchor at [_lastUpdateMs]
  double _targetOffsetMs = 0.0; // raw min-RTT estimate
  double _bestRttMs = double.infinity;
  double _lastUpdateMs = 0.0; // local time of last slew step
  double _skewMsPerMs = 0.0; // estimated d(offset)/d(localMs); 0 when off
  bool _hasSkew = false;

  bool get enabled => _enabled;
  bool get skewEnabled => _skewEnabled;

  /// Usable: enabled AND at least one valid round trip completed.
  bool get ready => _enabled && _hasEstimate;

  /// Client − host clock offset (ms) at [_lastUpdateMs]. Same convention as
  /// ClockSync.
  double get offsetMs => _offsetMs;

  /// Estimated client-vs-host clock drift in parts per million (ppm).
  /// Positive means the client clock runs faster than the host clock.
  double get skewPpm => _skewMsPerMs * 1e6;

  /// RTT of the current best (min-RTT) sample — honest network quality, unlike
  /// the one-way estimator's jitter proxy.
  double get rttMs => _bestRttMs.isFinite ? _bestRttMs : 0.0;

  int get burstCount => _burstCount;
  int get burstSpacingMs => _burstSpacingMs;
  int get intervalMs => _intervalMs;

  /// Remote-config fan-in. Keys use the `ts2_` prefix; every value is clamped
  /// to a safe range. Enable flag is numeric: >= 0.5 ⇒ on.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? d(String key) {
      final v = cfg[key];
      if (v is! num) return null;
      final x = v.toDouble();
      return x.isFinite ? x : null;
    }

    final en = d('ts2_enabled');
    if (en != null) _enabled = en >= 0.5;
    final skewEn = d('ts2_skew_enabled');
    if (skewEn != null) {
      _skewEnabled = skewEn >= 0.5;
      if (!_skewEnabled) {
        _skewMsPerMs = 0.0;
        _hasSkew = false;
      }
    }
    final maxSkew = d('ts2_max_skew_ppm');
    if (maxSkew != null) {
      _maxSkewPpm = maxSkew.clamp(10.0, 1000.0);
      final cap = _maxSkewPpm * 1e-6;
      _skewMsPerMs = _skewMsPerMs.clamp(-cap, cap);
    }
    final win = d('ts2_window_ms');
    if (win != null) _windowMs = win.clamp(2000.0, 60000.0);
    final maxRtt = d('ts2_max_rtt_ms');
    if (maxRtt != null) _maxRttMs = maxRtt.clamp(100.0, 5000.0);
    final slew = d('ts2_slew_ms_per_s');
    if (slew != null) _slewMsPerS = slew.clamp(0.5, 50.0);
    final jump = d('ts2_jump_ms');
    if (jump != null) _jumpThreshMs = jump.clamp(5.0, 200.0);
    final bc = d('ts2_burst_count');
    if (bc != null) _burstCount = bc.round().clamp(1, 20);
    final bs = d('ts2_burst_spacing_ms');
    if (bs != null) _burstSpacingMs = bs.round().clamp(20, 500);
    final iv = d('ts2_interval_ms');
    if (iv != null) _intervalMs = iv.round().clamp(250, 10000);
  }

  /// Feed one completed round trip. Returns true when the sample was accepted.
  bool addPongSample({
    required int clientTxMs,
    required int hostRxMs,
    required int hostTxMs,
    required int localRecvMs,
  }) {
    if (!_enabled) return false;
    final t0 = clientTxMs.toDouble();
    final t1 = hostRxMs.toDouble();
    final t2 = hostTxMs.toDouble();
    final t3 = localRecvMs.toDouble();
    final rtt = (t3 - t0) - (t2 - t1);
    // Guards: negative rtt = corrupt/reordered stamps; huge rtt = queued
    // straggler whose asymmetry bound is useless; t2 < t1 = corrupt host stamps.
    if (rtt < 0 || rtt > _maxRttMs || t3 < t0 || t2 < t1) return false;
    final offset = ((t0 - t1) + (t3 - t2)) / 2.0;

    _window.addLast(_PongSample(t3, offset, rtt));
    final cutoff = t3 - _windowMs;
    while (_window.length > 1 && _window.first.recvMs < cutoff) {
      _window.removeFirst();
    }

    var best = _window.first;
    for (final s in _window) {
      if (_skewEnabled ? s.rttMs <= best.rttMs : s.rttMs < best.rttMs) {
        best = s;
      }
    }
    _targetOffsetMs = best.offsetMs;
    _bestRttMs = best.rttMs;

    if (!_hasEstimate) {
      // First estimate: adopt immediately — nothing is rendering off us yet.
      _offsetMs = _targetOffsetMs;
      _hasEstimate = true;
      _lastUpdateMs = t3;
      return true;
    }

    // Slew-limited approach: per-step clamp so the grid never lurches.
    final rawDtMs = t3 - _lastUpdateMs;
    final dtS = (rawDtMs / 1000.0).clamp(0.0, 5.0);
    if (_skewEnabled && rawDtMs > 0) {
      // Advance anchor along the estimated drift before computing residual
      // error, so the slew limiter tracks noise instead of fighting crystal
      // skew. Horizon matches hostTime() (300 s) to avoid a step on recovery.
      _offsetMs += _skewMsPerMs * rawDtMs.clamp(0.0, 300000.0);
    }
    _lastUpdateMs = t3;

    // When skew estimation is on, compare against the target projected to t3
    // (best may be an older low-RTT sample in the window). Also detect an OS
    // clock step immediately on the first clean post-step pong: network
    // asymmetry cannot exceed rtt / 2, so a clean pong (rtt <= jumpThresh)
    // whose offset jumps by > jumpThresh proves a real step even when older
    // pre-step samples in the window share the same minimum RTT.
    final cleanStep = _skewEnabled &&
        rtt <= _jumpThreshMs &&
        (offset - _offsetMs).abs() > _jumpThreshMs;
    final targetAtNow = _skewEnabled
        ? _targetOffsetMs + _skewMsPerMs * (t3 - best.recvMs)
        : _targetOffsetMs;
    final err = targetAtNow - _offsetMs;
    if (cleanStep || err.abs() > _jumpThreshMs) {
      // Clock step (OS NTP) — snap, drop pre-step history and reset skew so
      // pre-step offsets cannot corrupt the slope. Only adopt the incoming
      // sample when it itself proved a cleanStep; otherwise snap to `best` so
      // a congested high-RTT straggler cannot hijack the anchor.
      _offsetMs = _targetOffsetMs;
      if (_skewEnabled) {
        final anchor = cleanStep ? _PongSample(t3, offset, rtt) : best;
        _window.clear();
        _window.addLast(anchor);
        _targetOffsetMs = anchor.offsetMs;
        _bestRttMs = anchor.rttMs;
        _offsetMs = anchor.offsetMs;
        _skewMsPerMs = 0.0;
        _hasSkew = false;
      }
    } else {
      final maxStep = _slewMsPerS * dtS;
      _offsetMs += err.clamp(-maxStep, maxStep);
      if (_skewEnabled) {
        _updateSkew();
      }
    }
    return true;
  }

  /// Linear regression (OLS) skew estimator over low-RTT samples in [_window]
  /// (Ableton Link style). Filtering to low-RTT samples rejects asymmetric
  /// queue spikes, while OLS stays unbiased under 1 ms integer timestamp
  /// quantization. Requires ≥ 4 clean samples spanning ≥ 2 s.
  void _updateSkew() {
    if (_window.length < 4 || !_bestRttMs.isFinite) return;
    final rttCap = _bestRttMs + (_bestRttMs * 0.5 < 4.0 ? 4.0 : _bestRttMs * 0.5);
    var n = 0;
    var firstT = 0.0;
    var lastT = 0.0;
    var sumT = 0.0;
    var sumY = 0.0;
    for (final s in _window) {
      if (s.rttMs <= rttCap) {
        if (n == 0) firstT = s.recvMs;
        lastT = s.recvMs;
        sumT += s.recvMs;
        sumY += s.offsetMs;
        n++;
      }
    }
    if (n < 4 || (lastT - firstT) < 2000.0) return;

    final meanT = sumT / n;
    final meanY = sumY / n;
    var num = 0.0;
    var den = 0.0;
    for (final s in _window) {
      if (s.rttMs <= rttCap) {
        final dt = s.recvMs - meanT;
        num += dt * (s.offsetMs - meanY);
        den += dt * dt;
      }
    }
    if (den <= 0.0) return;

    final maxSkew = _maxSkewPpm * 1e-6;
    final clamped = (num / den).clamp(-maxSkew, maxSkew);
    if (!_hasSkew) {
      _skewMsPerMs = clamped;
      _hasSkew = true;
    } else {
      _skewMsPerMs = 0.75 * _skewMsPerMs + 0.25 * clamped;
    }
  }

  /// Convert a local timestamp to the host's timebase.
  double hostTime(num localMs) {
    if (!_skewEnabled || !_hasEstimate) {
      return localMs - _offsetMs;
    }
    final dt = (localMs.toDouble() - _lastUpdateMs).clamp(-60000.0, 300000.0);
    return localMs - (_offsetMs + _skewMsPerMs * dt);
  }

  /// Clears all evidence. Called when the host identity changes (rejoin to a
  /// different host) — stale samples would poison the min-RTT window.
  void reset() {
    _window.clear();
    _hasEstimate = false;
    _offsetMs = 0.0;
    _targetOffsetMs = 0.0;
    _bestRttMs = double.infinity;
    _lastUpdateMs = 0.0;
    _skewMsPerMs = 0.0;
    _hasSkew = false;
  }

  // ─── Wire format (u64 LE, mirrors GridDescriptor's hostTimeMs field) ──────

  static const int pingLength = 8; // [clientTxMs:u64]
  static const int pongLength = 24; // [clientTxMs:u64][hostRxMs:u64][hostTxMs:u64]

  static Uint8List buildPing(int clientTxMs) {
    final b = ByteData(pingLength);
    b.setUint64(0, clientTxMs, Endian.little);
    return b.buffer.asUint8List();
  }

  /// Returns clientTxMs, or null when the payload is malformed.
  static int? parsePing(Uint8List payload) {
    if (payload.length < pingLength) return null;
    return ByteData.sublistView(payload).getUint64(0, Endian.little);
  }

  static Uint8List buildPong({
    required int clientTxMs,
    required int hostRxMs,
    required int hostTxMs,
  }) {
    final b = ByteData(pongLength);
    b.setUint64(0, clientTxMs, Endian.little);
    b.setUint64(8, hostRxMs, Endian.little);
    b.setUint64(16, hostTxMs, Endian.little);
    return b.buffer.asUint8List();
  }

  static ({int clientTxMs, int hostRxMs, int hostTxMs})? parsePong(
      Uint8List payload) {
    if (payload.length < pongLength) return null;
    final v = ByteData.sublistView(payload);
    return (
      clientTxMs: v.getUint64(0, Endian.little),
      hostRxMs: v.getUint64(8, Endian.little),
      hostTxMs: v.getUint64(16, Endian.little),
    );
  }
}

class _PongSample {
  const _PongSample(this.recvMs, this.offsetMs, this.rttMs);
  final double recvMs;
  final double offsetMs;
  final double rttMs;
}
