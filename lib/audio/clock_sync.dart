import 'dart:collection';

/// One-way clock-offset estimator between a client and the host.
///
/// Every host→client syncTick already stamps the host's send time, so the
/// offset is recovered from that single timestamp — no ping/pong round-trip.
/// For a packet sent at host time `hostSendMs` and received at client local
/// time `localRecvMs`:  `delta = localRecvMs − hostSendMs = offset + oneWayDelay`.
/// Since `oneWayDelay ≥ 0`, the MINIMUM `delta` over recent traffic ≈ the offset
/// (the least-delayed packet). Every client uses the same host timestamps, so
/// the residual error between devices is only the difference in their minimum
/// one-way delays (~a few ms on local Wi-Fi/NAN) — ideal for simultaneity.
///
/// The minimum is taken over a sliding TIME window rather than a running min
/// with an artificial leak: an anomalously-low early packet simply expires once
/// it ages past the window, while the steady stream of genuine low-delay packets
/// keeps the floor honest. This is robust on high-jitter transports (NAN/BLE)
/// where a single queue hiccup must not pin the offset forever.
class ClockSync {
  /// Sliding window over which the minimum one-way delta is taken. Long enough
  /// to always hold many syncTicks (≥ ~100 at 25–30/s) so the floor is well
  /// sampled, short enough that a stale low outlier expires within seconds and
  /// that genuine clock drift between the two devices is tracked.
  static const double _windowMs = 4000.0;

  // (localRecvMs, delta) samples in arrival order; front is oldest.
  final Queue<_Sample> _window = Queue<_Sample>();

  bool _ready = false;
  double _offsetMs = 0.0;
  double _rttMs = 0.0;

  bool get ready => _ready;
  double get offsetMs => _offsetMs;
  double get rttMs => _rttMs;

  /// Feed one ONE-WAY sample from a host→client packet that carries the host's
  /// send time. No round-trip needed: every syncTick already stamps `hostTimeMs`
  /// and arrives reliably, so this rides the channel that already works.
  void addOneWaySample(int hostSendMs, int localRecvMs) {
    final delta = (localRecvMs - hostSendMs).toDouble();
    _window.addLast(_Sample(localRecvMs.toDouble(), delta));

    // Evict samples older than the window relative to the newest arrival.
    final cutoff = localRecvMs - _windowMs;
    while (_window.length > 1 && _window.first.recvMs < cutoff) {
      _window.removeFirst();
    }

    var minDelta = double.infinity;
    for (final s in _window) {
      if (s.delta < minDelta) minDelta = s.delta;
    }
    _offsetMs = minDelta;
    _rttMs = (delta - minDelta).clamp(0.0, 1e9); // excess one-way delay (jitter proxy)
    _ready = true;
  }

  /// Convert a local timestamp to the host's timebase.
  double hostTime(num localMs) => localMs - _offsetMs;

  void reset() {
    _window.clear();
    _ready = false;
    _offsetMs = 0.0;
    _rttMs = 0.0;
  }
}

class _Sample {
  const _Sample(this.recvMs, this.delta);
  final double recvMs;
  final double delta;
}
