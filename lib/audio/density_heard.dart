import 'dart:typed_data';

/// Swap DENSITY from how much pulse is heard right now (`bl_density_heard`,
/// 2026-09-29). Dark: off.
///
/// Owner: "swap density must follow how much rhythm is actually heard right
/// now, not the tempo." Before this, once the tempo was held BarCadence swapped
/// at full density until silence, and the stride came from the BPM alone —
/// test day run 1 (2026-09-28): Adele, piano only, 0.6–1.05 swaps per beat;
/// a TEDx speech 0.4–0.6.
///
/// WHY NOT "SHARE OF BEATS WITH AN ONSET NEAR THEM". Measured first on run 1
/// and the goldens: an OSF / native isBeat edge within ±60 ms of each
/// BarCadence beat, over 12–32 beats, chance-corrected. It reads chance on
/// piano and speech, but ALSO for 20–35 % of the beats of drum tracks
/// recorded through the phone (Modjo at a correct 126 BPM: 0.4–2 edges per
/// beat in random phase, vector strength 0.05–0.4), pink noise read 0.53, and
/// a grid that comes back from a break 0.4 beat off (t4/t5/d3) reads as "no
/// rhythm". A threshold on edges throws away what a compressed room mix
/// still has.
///
/// WHAT IS MEASURED. Pulse clarity: the autocorrelation of the CONTINUOUS
/// native OSF over the last [windowMs] (10 ms resampling), at the best lag in
/// 300–1000 ms, minus the mean at 0.6/0.7/0.8/1.2/1.3/1.4 × that lag. No
/// edges, no threshold, no grid, no tempo: a steady pulse at ANY tempo is a
/// peak above its own neighbourhood; a piano, a voice or noise is flat. Run 1,
/// 8 s windows: Adele, speech, pink noise, vocal, the Wake Me Up verse 0.04–
/// 0.29; Modjo 0.45–0.71 (0.08–0.16 in its quieter part). Its best lag also
/// found 125 BPM where the grid held 112 — kept as telemetry only.
///
/// THRESHOLDS, from 8 s windows every 0.5 s on test-day runs 1 + 2, the
/// goldens and field_2def / 63f / c32 (drums = labelled every-beat tracks, or
/// BeatPresence ≥ 0.5 on the field sets; calm = Adele, speech, the Wake Me Up
/// verse, pink noise, a vocal):
///
///   hold 0.20 / 0.25 / 0.30 — drums held 18 / 25 / 32 % (field 2 / 4 / 6 %,
///   Highway to Hell 43 / 59 / 70 %); calm NOT held 6 / 4 / 2 %.
///   beat 0.40 / 0.45 / 0.50 — drums at every beat 47 / 37 / 27 % (field
///   81 / 67 / 52 %); calm at every beat 1 / 1 / 0 %.
///
/// Rock through a phone microphone (Highway to Hell, drums in) sits at
/// 0.19–0.24: sustained guitars flatten the OSF pulse. The lowest band
/// (`bands[0]`) lifts it to 0.28–0.36 but also lifts an acoustic verse to
/// 0.29–0.31 — measured, not used.
///
/// RULE. Clarity → stride, with hysteresis ±[hyst] around each boundary:
/// under [holdBelow] the colour holds (brightness keeps following the
/// energy), up to the midpoint every bar (4), up to [beatAbove] every 2nd,
/// above it every beat. [stride] is null (the tempo rule) until the first
/// full window. BarCadence applies it: tempo decides WHEN, this decides HOW
/// OFTEN; changes land where a bar opens, except the rise to every beat.
///
/// Pure Dart, injected time.
class DensityHeard {
  /// `bl_density_heard`.
  bool enabled = false;

  /// `bl_dh_hold`: under this clarity the colour holds.
  double holdBelow = 0.20;

  /// `bl_dh_beat`: above this, every beat.
  double beatAbove = 0.40;

  /// `bl_dh_hyst`: how far past a boundary clarity must go to cross it.
  double hyst = 0.03;

  /// `bl_dh_window_ms`: the analysis window.
  double windowMs = 8000;

  static const double _stepMs = 10;
  static const double _hopMs = 500;
  static const int _minLag = 30; // 300 ms
  static const int _maxLag = 100; // 1000 ms
  static const List<double> _sides = [0.6, 0.7, 0.8, 1.2, 1.3, 1.4];

  Float64List _buf = Float64List(800);
  int _head = 0; // next write index
  int _filled = 0;
  double _lastT = -1; // time of the last written sample
  double _lastV = 0;
  double _nextEvalMs = -1;

  double _clarity = 0;
  double _bestLagMs = 0;
  int _level = -1; // -1 = no full window yet; 0 hold, 1 bar, 2 2nd, 3 beat

  /// Last measured clarity (0 before the first full window).
  double get clarity => _clarity;

  /// The lag the clarity peak sat at (ms), 0 before the first window.
  double get bestLagMs => _bestLagMs;

  /// Beats between swaps the heard pulse asks for: 1, 2, 4, or 0 = hold.
  /// Null before the first full window (and always while off).
  int? get stride => !enabled || _level < 0 ? null : const [0, 4, 2, 1][_level];

  /// The same answer, computed whether or not the flag is on (telemetry).
  int? get shadowStride => _level < 0 ? null : const [0, 4, 2, 1][_level];

  /// The colour must stand still (flag on, clarity under the hold boundary).
  bool get holds => stride == 0;

  /// Feed every frame with the native OSF. True when a new clarity was
  /// measured on this frame.
  bool onFrame({required double nowMs, required double osf}) {
    final v = osf.isFinite ? osf : 0.0;
    if (_lastT < 0) {
      _write(v);
      _lastT = nowMs;
      _lastV = v;
      _nextEvalMs = nowMs + _hopMs;
      return false;
    }
    final dt = nowMs - _lastT;
    if (dt >= _stepMs) {
      // Linear fill between frames; a stall longer than 200 ms is silence to
      // the pulse (the rms gate drops frames), not a ramp.
      final n = (dt / _stepMs).floor();
      final gap = dt > 200;
      final todo = n > _buf.length ? _buf.length : n;
      for (var k = n - todo + 1; k <= n; k++) {
        _write(gap
            ? (k == n ? v : 0.0)
            : _lastV + (v - _lastV) * (k * _stepMs / dt));
      }
      _lastT += n * _stepMs;
      _lastV = v;
    }
    if (nowMs < _nextEvalMs) return false;
    _nextEvalMs = nowMs + _hopMs;
    if (_filled < _buf.length) return false;
    _measure();
    _updateLevel();
    return true;
  }

  void _write(double v) {
    _buf[_head] = v;
    _head = (_head + 1) % _buf.length;
    if (_filled < _buf.length) _filled++;
  }

  void _measure() {
    final n = _buf.length;
    final x = Float64List(n);
    var mean = 0.0;
    for (var i = 0; i < n; i++) {
      x[i] = _buf[(_head + i) % n];
      mean += x[i];
    }
    mean /= n;
    var e = 0.0;
    for (var i = 0; i < n; i++) {
      x[i] -= mean;
      e += x[i] * x[i];
    }
    if (e <= 1e-12) {
      _clarity = 0;
      _bestLagMs = 0;
      return;
    }
    final hi = (_maxLag * _sides.last).round() + 1;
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
    for (var l = _minLag; l <= _maxLag; l++) {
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
    _clarity = best;
    _bestLagMs = bestL * _stepMs;
  }

  void _updateLevel() {
    final mid = (holdBelow + beatAbove) / 2;
    final b = [holdBelow, mid, beatAbove];
    final c = _clarity;
    if (_level < 0) {
      _level = c < b[0] ? 0 : (c < b[1] ? 1 : (c < b[2] ? 2 : 3));
      return;
    }
    while (_level < 3 && c >= b[_level] + hyst) {
      _level++;
    }
    while (_level > 0 && c < b[_level - 1] - hyst) {
      _level--;
    }
  }

  /// Clear all evidence (session reset).
  void reset() {
    _buf = Float64List((windowMs / _stepMs).round());
    _head = 0;
    _filled = 0;
    _lastT = -1;
    _lastV = 0;
    _nextEvalMs = -1;
    _clarity = 0;
    _bestLagMs = 0;
    _level = -1;
  }

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = (cfg['bl_density_heard'] as num?)?.toDouble();
    if (on != null) enabled = on >= 0.5;
    final h = (cfg['bl_dh_hold'] as num?)?.toDouble();
    if (h != null) holdBelow = h.clamp(0.0, 0.8);
    final bt = (cfg['bl_dh_beat'] as num?)?.toDouble();
    if (bt != null) beatAbove = bt.clamp(0.05, 1.0);
    if (beatAbove < holdBelow) beatAbove = holdBelow;
    final hy = (cfg['bl_dh_hyst'] as num?)?.toDouble();
    if (hy != null) hyst = hy.clamp(0.0, 0.15);
    final w = (cfg['bl_dh_window_ms'] as num?)?.toDouble();
    if (w != null) {
      final nw = w.clamp(4000.0, 12000.0);
      if (nw != windowMs) {
        windowMs = nw;
        reset();
      }
    }
  }
}
