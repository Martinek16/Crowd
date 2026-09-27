/// `sl_stride` by TARGET GAP (2026-09-27): how many seconds between colour
/// changes the music asks for, turned into a stride at the current tempo.
///
/// The first `sl_stride` mapped a loudness level straight to a stride
/// (loud 1, normal = tempo rule, quiet 4) — so the same level gave a
/// different visible rate at 90 and at 174 BPM, and an octave flip of the
/// published tempo changed the rate. Here the music picks a GAP and the
/// tempo only decides which whole number of beats is closest to it:
///
/// * no regular beat (beat presence < 0.25): ~2 s — once a bar or two;
/// * normal: ~0.9 s;
/// * loud AND drums (intensity ≥ 0.68, presence ≥ 0.5): ~0.45 s.
///
/// Stride ∈ {1, 2, 4, 8}, never faster than 3 changes / s. Going faster (the
/// drums come back, a drop) takes one bar; going slower needs 4 bars in a
/// row AND the last step up 16 bars old — visible changes ≤ 0.5 / min in
/// steady music. An octave flip of the tempo keeps the gap, so the stride
/// doubles or halves and the screen does not change pace.
///
/// Pure Dart.
enum GapClass { low, normal, high }

class TargetGap {
  double lowMs = 2000;
  double normalMs = 900;
  double highMs = 450;
  static const double _minGapMs = 1000 / 3;

  GapClass _cls = GapClass.normal;
  GapClass? _cand;
  int _candBars = 0;
  int _sinceUp = 1 << 20;
  double _bp = -1;

  GapClass get gapClass => _cls;

  double get targetMs => switch (_cls) {
        GapClass.low => lowMs,
        GapClass.normal => normalMs,
        GapClass.high => highMs,
      };

  void reset() {
    _cls = GapClass.normal;
    _cand = null;
    _candBars = 0;
    _sinceUp = 1 << 20;
    _bp = -1;
  }

  /// One closed bar: the section intensity and the beat presence.
  /// Thresholds have hysteresis — the beat presence of real music flaps
  /// around 0.25 bar to bar (2def916a, first version: 1.8 visible rate
  /// changes / min, drum-less parts at 0.8 s instead of 2 s).
  void onBar({required double intensity, required double presence}) {
    _sinceUp++;
    // Smoothed over ~8 bars; a jump to clear drums still counts at once.
    final raw = presence;
    _bp = _bp < 0 ? raw : _bp + 0.25 * (raw - _bp);
    presence = raw >= 0.5 && _cls == GapClass.low ? raw : _bp;
    final lowNow = _cls == GapClass.low ? presence < 0.35 : presence < 0.25;
    final highNow = _cls == GapClass.high
        ? intensity >= 0.60 && presence >= 0.4
        : intensity >= 0.68 && presence >= 0.5;
    final want = lowNow
        ? GapClass.low
        : (highNow ? GapClass.high : GapClass.normal);
    if (want == _cls) {
      _cand = null;
      _candBars = 0;
      return;
    }
    if (want != _cand) {
      _cand = want;
      _candBars = 0;
    }
    _candBars++;
    final faster = want.index > _cls.index;
    // The drums clearly back: at once. A marginal rise: two bars.
    final upNow = faster && (presence >= 0.5 || _candBars >= 2);
    if (upNow || (!faster && _candBars >= 4 && _sinceUp >= 16)) {
      _cls = want;
      _cand = null;
      _candBars = 0;
      if (faster) _sinceUp = 0;
    }
  }

  /// The stride (1, 2, 4 or 8 beats) closest to the target gap at a beat of
  /// [beatMs], never under 1/3 s per change.
  int strideFor(double beatMs) {
    if (!(beatMs > 0)) return 1;
    var best = 8;
    var bestErr = double.infinity;
    for (final s in const [1, 2, 4, 8]) {
      final gap = s * beatMs;
      if (gap < _minGapMs) continue;
      final err = (gap / targetMs).abs() < 1 ? targetMs / gap : gap / targetMs;
      if (err < bestErr) {
        bestErr = err;
        best = s;
      }
    }
    return best;
  }
}
