/// `sl_stride` (2026-09-27, night): two states only.
///
/// * WITH BEAT (default): the stride is BarCadence's own tempo rule (1 or 2).
/// * NO BEAT: the beat presence, smoothed over ~8 bars, is below 0.25 AND the
///   section intensity is below the median of the last ~60 s, for 4 bars in
///   a row → the stride that gives a ~2 s gap (at most 8 beats).
///
/// Entering needs the intensity 0.05 UNDER its median; leaving is immediate on
/// the smoothed presence back at 0.35 or the intensity 0.2 over its median (a
/// drop). A plain "below the median" is true half the time by definition:
/// 2def916a DYWC sat in NO BEAT 44 % of its bars with it.
///
/// The first target-gap version had three gap classes and switched on the
/// per-bar presence: 1.3–1.6 visible rate changes / min on the field traces
/// (target ≤ 0.5). The intensity condition keeps loud vocal house (DYWC,
/// whose OSF presence reads ~0.06) in WITH BEAT.
///
/// Pure Dart.
enum GapClass { beat, noBeat }

class TargetGap {
  double noBeatGapMs = 2000;
  static const double _minGapMs = 1000 / 3;

  GapClass _cls = GapClass.beat;
  double _bp = -1;
  int _quietBars = 0;
  final List<double> _recent = <double>[];

  GapClass get gapClass => _cls;

  void reset() {
    _cls = GapClass.beat;
    _bp = -1;
    _quietBars = 0;
    _recent.clear();
  }

  /// One closed bar: the section intensity, the beat presence, and the bars
  /// that make ~60 s at the current tempo.
  void onBar({
    required double intensity,
    required double presence,
    int barsPerMinute = 32,
  }) {
    _bp = _bp < 0 ? presence : _bp + 0.25 * (presence - _bp);
    final n = barsPerMinute.clamp(8, 64);
    double median = intensity;
    if (_recent.length >= 8) {
      final s = List<double>.of(_recent)..sort();
      median = s[s.length ~/ 2];
    }
    _recent.add(intensity);
    while (_recent.length > n) {
      _recent.removeAt(0);
    }

    if (_cls == GapClass.noBeat) {
      if (_bp >= 0.35 || intensity >= median + 0.2) {
        _cls = GapClass.beat;
        _quietBars = 0;
      }
      return;
    }
    final quiet = _bp < 0.25 && intensity < median - 0.05;
    _quietBars = quiet ? _quietBars + 1 : 0;
    if (_quietBars >= 4) _cls = GapClass.noBeat;
  }

  /// NO BEAT: the stride (2, 4 or 8 beats) closest to [noBeatGapMs] at a beat
  /// of [beatMs]. WITH BEAT: null — BarCadence's tempo rule decides.
  int? strideFor(double beatMs) {
    if (_cls == GapClass.beat || !(beatMs > 0)) return null;
    var best = 8;
    var bestErr = double.infinity;
    for (final s in const [2, 4, 8]) {
      final gap = s * beatMs;
      if (gap < _minGapMs) continue;
      final err = gap < noBeatGapMs ? noBeatGapMs / gap : gap / noBeatGapMs;
      if (err < bestErr) {
        bestErr = err;
        best = s;
      }
    }
    return best;
  }
}
