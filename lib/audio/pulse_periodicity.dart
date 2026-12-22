import 'dart:typed_data';

/// Pulse periodicity of the continuous native OSF (2026-09-29): the shared
/// measure behind `bl_density_heard` (how clear the pulse is) and the
/// `tc_period` tempo voter (at what period).
///
/// The OSF is resampled to 10 ms into a ring of [capacity] samples; a stall
/// longer than 200 ms (the rms gate drops frames) is written as silence, not
/// a ramp. [measure] takes the newest n samples, removes their mean, and
/// scores every lag from 300 ms to [maxLag] by its autocorrelation peak (±1 lag)
/// minus the mean at 0.6/0.7/0.8/1.2/1.3/1.4 × the lag. The best lag wins:
/// a steady pulse at ANY tempo is a peak above its own neighbourhood, a piano,
/// a voice or noise is flat. No edges, no thresholds, no grid.
///
/// Pure Dart, injected time.
class PulsePeriodicity {
  PulsePeriodicity(this.capacity, {this.maxLag = 100})
    : _buf = Float64List(capacity);

  /// Ring length in 10 ms samples.
  final int capacity;

  /// Longest lag scored, in samples: 100 = 1 s.
  final int maxLag;

  static const double stepMs = 10;
  static const int _minLag = 30; // 300 ms
  static const List<double> _sides = [0.6, 0.7, 0.8, 1.2, 1.3, 1.4];

  final Float64List _buf;
  int _head = 0; // next write index
  int _filled = 0;
  double _lastT = -1; // time of the last written sample
  double _lastV = 0;

  /// Samples written so far, up to [capacity].
  int get filled => _filled;

  /// Feed every frame.
  void onFrame({required double nowMs, required double osf}) {
    final v = osf.isFinite ? osf : 0.0;
    if (_lastT < 0) {
      _write(v);
      _lastT = nowMs;
      _lastV = v;
      return;
    }
    final dt = nowMs - _lastT;
    if (dt < stepMs) return;
    final n = (dt / stepMs).floor();
    final gap = dt > 200;
    final todo = n > capacity ? capacity : n;
    for (var k = n - todo + 1; k <= n; k++) {
      _write(
        gap ? (k == n ? v : 0.0) : _lastV + (v - _lastV) * (k * stepMs / dt),
      );
    }
    _lastT += n * stepMs;
    _lastV = v;
  }

  void _write(double v) {
    _buf[_head] = v;
    _head = (_head + 1) % capacity;
    if (_filled < capacity) _filled++;
  }

  /// Clarity and best lag (ms) of the newest [n] samples (n ≤ [capacity]).
  /// (0, 0) for a flat window.
  (double, double) measure(int n) {
    final x = Float64List(n);
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      x[i] = _buf[(_head - n + i + capacity) % capacity];
      mean += x[i];
    }
    mean /= n;
    var e = 0.0;
    for (var i = 0; i < n; i++) {
      x[i] -= mean;
      e += x[i] * x[i];
    }
    if (e <= 1e-12) return (0.0, 0.0);
    final hi = (maxLag * _sides.last).round() + 1;
    final ac = Float64List(hi + 1);
    for (var l = (_minLag * _sides.first).round(); l <= hi && l < n; l++) {
      var s = 0.0;
      for (var i = 0; i + l < n; i++) {
        s += x[i] * x[i + l];
      }
      ac[l] = s / e;
    }
    var best = double.negativeInfinity;
    var bestL = 0;
    for (var l = _minLag; l <= maxLag; l++) {
      var peak = ac[l];
      if (ac[l - 1] > peak) peak = ac[l - 1];
      if (ac[l + 1] > peak) peak = ac[l + 1];
      var side = 0.0;
      for (final f in _sides) {
        side += ac[(l * f).round()];
      }
      final c = peak - side / _sides.length;
      if (c > best) {
        best = c;
        bestL = l;
      }
    }
    return (best, bestL * stepMs);
  }

  /// A beat period folded into [90, 180) BPM; 0 for no lag.
  static double foldedBpm(double lagMs) {
    if (!(lagMs > 0)) return 0;
    var bpm = 60000.0 / lagMs;
    while (bpm < 90) {
      bpm *= 2;
    }
    while (bpm >= 180) {
      bpm /= 2;
    }
    return bpm;
  }

  void reset() {
    _buf.fillRange(0, capacity, 0);
    _head = 0;
    _filled = 0;
    _lastT = -1;
    _lastV = 0;
  }
}
