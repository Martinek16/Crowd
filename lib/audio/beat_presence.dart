/// How strongly a REGULAR beat is present, per bar (2026-09-27, telemetry
/// and a `brt_env` input).
///
/// Owner on 63f72239: "the app does not understand when the drums stop".
/// Nothing measured it: the clock stays locked through a vocal breakdown
/// (coast, flywheel, a 3:2 tempo) and every level input is post-AutoGain.
///
/// Tempo-free and grid-free — both may be wrong (2def916a: 3:2 in One More
/// Time / DYWC, 93 held into Watercolour). Onsets are rising edges of the
/// native OSF through 0.55. Their period is the most common gap (300–1000
/// ms, 20 ms bins) between the last 24 onsets and their next four. An onset
/// is REGULAR when it lies 1 or 2 periods (±8 %) after the last regular one
/// AND the one before was regular too — random edges (speech, pink noise)
/// rarely chain twice. Per bar (4 periods): regular beats / 4, clamped 0..1,
/// smoothed with the previous bar (0.5).
///
/// Measured on the phone recordings, not only on the goldens: the bands 0+1
/// rise does not show the kick through a phone microphone (2def916a, Levels
/// read 0.14 with it; a bass veto made it 0.08); the OSF does. 2def916a per
/// song: Levels 0.78, D.R.E. 0.86, Watercolour 0.50, Animals 0.41, the pause
/// 0.04, Bohemian 0.05 — but One More Time 0.06 and DYWC 0.08 read low.
/// Controls: speech 0.12, pink noise 0.20, silence 0.
///
/// Pure Dart, injected time.
class BeatPresence {
  static const double _thr = 0.55;
  static const double _tol = 0.08;

  double _prevOsf = 0;
  double _lastOnsetMs = -1;
  final List<double> _onsets = <double>[];
  double _period = 0;
  double _anchorMs = -1;
  int _streak = 0;
  int _regular = 0;
  double _barStartMs = -1;
  double _presence = 0;
  int _bars = 0;

  /// 0 = no regular beat, 1 = a regular onset on every beat.
  double get presence => _presence;
  int get bars => _bars;

  /// True on the frame a REGULAR onset was just counted — the chain of two,
  /// the part of this module that actually tells drums from a vocal (measured
  /// on 2def916a: 0.58–0.66 per bar with drums, 0.06–0.16 without, while the
  /// raw OSF edge rate barely moves: 81–224 per minute either way). The
  /// evidence gate keys its per-beat confirmation on this, not on a raw edge.
  bool get regularEdge => _regularEdge;
  bool _regularEdge = false;

  /// True on the frame ANY onset was counted (the raw gated edge, before the
  /// regularity chain). The evidence gate needs it for the way out of a break:
  /// [regularEdge] cannot appear until this module has six onsets and a period
  /// again, which after a silence is ~8 s — longer than the owner will wait.
  bool get onsetEdge => _onsetEdge;
  bool _onsetEdge = false;

  /// The beat period it found (ms), 0 before it has one.
  double get periodMs => _period;

  /// Regular onsets counted over the bar that just closed, raw and unsmoothed.
  /// [presence] is smoothed with the previous bar, so it cannot answer "did
  /// this bar have anything to measure" — which is what `bph_v2` asks before it
  /// is allowed to call a held tempo wrong.
  int get regularInBar => _regularInBar;
  int _regularInBar = 0;

  void reset() {
    _prevOsf = 0;
    _lastOnsetMs = -1;
    _onsets.clear();
    _period = 0;
    _anchorMs = -1;
    _streak = 0;
    _regular = 0;
    _barStartMs = -1;
    _presence = 0;
    _bars = 0;
    _regularEdge = false;
    _onsetEdge = false;
    _regularInBar = 0;
  }

  /// One frame of the native OSF. Returns true when a bar closed.
  bool onFrame({
    required double nowMs,
    required double osf,
    required bool silent,
  }) {
    _regularEdge = false;
    _onsetEdge = false;
    if (!osf.isFinite) return false;
    final edge = !silent && osf >= _thr && _prevOsf < _thr;
    _prevOsf = osf;
    if (_barStartMs < 0) _barStartMs = nowMs;

    if (edge && (_lastOnsetMs < 0 || nowMs - _lastOnsetMs >= 120)) {
      if (_lastOnsetMs >= 0) {
        _onsets.add(nowMs);
        if (_onsets.length > 24) _onsets.removeAt(0);
      }
      _lastOnsetMs = nowMs;
      _onsetEdge = true;
      if (_onsets.length >= 6) _period = _modePeriod();
      if (_period > 0) {
        if (_anchorMs < 0) {
          _anchorMs = nowMs;
        } else {
          final g = (nowMs - _anchorMs) / _period;
          final k = g.round();
          if (k >= 1 && k <= 2 && (g - k).abs() <= _tol) {
            _streak++;
            _anchorMs = nowMs;
            if (_streak >= 2) {
              _regular++;
              _regularEdge = true;
            }
          } else if (g > 2.5) {
            _anchorMs = nowMs;
            _streak = 0;
          }
        }
      }
    }

    final barMs = 4 * (_period > 0 ? _period : 500);
    if (nowMs - _barStartMs < barMs) return false;
    final raw = (_regular / 4).clamp(0.0, 1.0);
    _presence = _bars == 0 ? raw : 0.5 * _presence + 0.5 * raw;
    _regularInBar = _regular;
    _regular = 0;
    _barStartMs = nowMs;
    _bars++;
    return true;
  }

  /// The most common gap, neighbouring 20 ms bins summed (a 469 ms beat on
  /// 20 ms frames splits between 460 and 480); among gaps within 80 % of
  /// the best, the SHORTEST — a beat, not two of them.
  double _modePeriod() {
    final counts = <int, int>{};
    for (var i = 0; i < _onsets.length; i++) {
      for (var j = i + 1; j < _onsets.length && j <= i + 4; j++) {
        final g = _onsets[j] - _onsets[i];
        if (g < 300 || g > 1000) continue;
        final bin = (g / 20).round();
        counts[bin] = (counts[bin] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return _period;
    int score(int b) =>
        (counts[b - 1] ?? 0) + (counts[b] ?? 0) + (counts[b + 1] ?? 0);
    var best = 0;
    for (final b in counts.keys) {
      if (score(b) > best) best = score(b);
    }
    final keys = counts.keys.toList()..sort();
    for (final b in keys) {
      if (score(b) >= 0.8 * best) {
        // Centre of mass of the three bins.
        final w = score(b);
        final c =
            ((b - 1) * (counts[b - 1] ?? 0) +
                b * (counts[b] ?? 0) +
                (b + 1) * (counts[b + 1] ?? 0)) /
            w;
        return c * 20.0;
      }
    }
    return _period;
  }
}
