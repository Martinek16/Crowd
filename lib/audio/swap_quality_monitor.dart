/// Per-session quality monitor for effect swaps (the "basic" SwapEffect colour
/// flips). Answers two product questions telemetry could not cleanly answer
/// before:
///
///   1. TIMING — when a swap fires, is it early / on-time / late relative to the
///      musical beat, and by how many milliseconds? The existing `sphase`
///      histogram bins the beat-grid PHASE, but phase is unitless; this module
///      converts phase → signed milliseconds (via the live bpm) so the answer is
///      perceptual: "+40 ms = 40 ms late". Sign matches `goff`: positive = the
///      swap landed AFTER the beat (late), negative = BEFORE it (early).
///
///   2. COVERAGE ("is it on every beat?") — the swap cadence is adaptive
///      (2/4/8/16 beats per swap), so there is no fixed target. Instead we
///      measure the gap between consecutive counted swaps IN BEATS
///      (`round(gapMs / beatMs)`) and report the distribution. A single dominant
///      gap ⇒ regular cadence; a fat tail at 2× the mode ⇒ "skips every other
///      one"; mass at fractional/1-beat ⇒ over-firing.
///
/// Only swaps taken while the beat clock is LOCKED and confidence ≥
/// [_minConf] are counted — phase is meaningless otherwise, and an unlocked
/// stretch has no grid to be "on time" against. Consequently a gap that spans an
/// unlocked passage is simply not measured (the two endpoints straddle the
/// gap), which is the correct behaviour: coverage is only defined where a grid
/// exists.
///
/// Dark launch: `_enabled = false` in Dart; the field turns it on per app
/// version via `swq_enabled`. When off, [recordSwap] is a no-op and
/// [toTelemetry] returns null, so nothing is emitted and no existing behaviour
/// changes. Pure Dart, deterministic — `nowMs` is always injected.
class SwapQualityMonitor {
  bool _enabled = false;

  // Config (swq_*), clamped in [applyRemoteConfig].
  double _tolMs = 25.0; // |offset| ≤ tol ⇒ "on time"
  double _minConf = 0.5; // ignore swaps below this bpm confidence

  // Timing accumulators (counted swaps only).
  int _counted = 0;
  int _early = 0;
  int _onTime = 0;
  int _late = 0;
  double _offSumMs = 0.0;

  // Signed-offset histogram, fixed perceptual ms edges [-60,-30,-15,15,30,60]:
  //   0:<-60  1:-60..-30  2:-30..-15  3:-15..+15  4:+15..+30  5:+30..+60  6:>+60
  final List<int> _offHist = List<int>.filled(7, 0);

  // Coverage: gap-in-beats histogram between consecutive counted swaps.
  final Map<int, int> _gapHist = <int, int>{};
  int _lastSwapMs = 0;
  bool _hasLastSwap = false; // distinguishes "no prior swap" from a swap at nowMs=0

  bool get enabled => _enabled;

  /// Remote-config fan-in. Keys use the `swq_` prefix; values are clamped.
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    double? d(String key) {
      final v = cfg[key];
      return v is num ? v.toDouble() : null;
    }

    final en = d('swq_enabled');
    if (en != null) _enabled = en >= 0.5;
    final tol = d('swq_tol_ms');
    if (tol != null) _tolMs = tol.clamp(5.0, 100.0);
    final mc = d('swq_min_conf');
    if (mc != null) _minConf = mc.clamp(0.0, 1.0);
  }

  /// Record one committed swap. [phase] is the beat-grid phase (0 = on beat),
  /// [bpm] the live tempo, [conf] the bpm confidence, [locked] the beat-clock
  /// lock state, [nowMs] the commit time (injected). Uncounted swaps (disabled,
  /// unlocked, low confidence, no tempo) leave all state untouched — including
  /// [_lastSwapMs], so coverage gaps are measured only between counted swaps.
  void recordSwap({
    required double phase,
    required double bpm,
    required double conf,
    required bool locked,
    required int nowMs,
  }) {
    if (!_enabled) return;
    if (!locked || bpm <= 0 || conf < _minConf) return;

    final beatMs = 60000.0 / bpm;

    // Fold phase into the nearest beat: (-0.5, 0.5], where + = after the beat.
    var p = phase % 1.0;
    if (p < 0) p += 1.0;
    final signedFrac = p <= 0.5 ? p : p - 1.0;
    final offMs = signedFrac * beatMs;

    _counted++;
    _offSumMs += offMs;
    if (offMs.abs() <= _tolMs) {
      _onTime++;
    } else if (offMs < 0) {
      _early++;
    } else {
      _late++;
    }
    _offHist[_offBucket(offMs)]++;

    // Coverage gap in whole beats (skip the first counted swap of the session).
    if (_hasLastSwap) {
      final gapBeats = (nowMs - _lastSwapMs) / beatMs;
      var key = gapBeats.round();
      if (key < 1) key = 1; // sub-beat over-fire folds into the 1-beat bucket
      if (key > 16) key = 16; // long silences fold into the 16+ tail bucket
      _gapHist[key] = (_gapHist[key] ?? 0) + 1;
    }
    _lastSwapMs = nowMs;
    _hasLastSwap = true;
  }

  int _offBucket(double ms) {
    if (ms < -60) return 0;
    if (ms < -30) return 1;
    if (ms < -15) return 2;
    if (ms <= 15) return 3;
    if (ms <= 30) return 4;
    if (ms <= 60) return 5;
    return 6;
  }

  /// Aggregated session blob, or null when nothing was counted (so callers emit
  /// only meaningful data). Shape mirrors the compact `beat_sample` style.
  Map<String, dynamic>? toTelemetry() {
    if (_counted == 0) return null;

    var totalGaps = 0;
    var domGap = 0;
    var domCount = 0;
    _gapHist.forEach((k, v) {
      totalGaps += v;
      if (v > domCount) {
        domCount = v;
        domGap = k;
      }
    });

    return <String, dynamic>{
      'e': 'swap_quality',
      'n': _counted,
      'early': _early,
      'ontime': _onTime,
      'late': _late,
      'off_mean': double.parse((_offSumMs / _counted).toStringAsFixed(1)),
      'hist': List<int>.from(_offHist),
      if (totalGaps > 0) 'cov_mode': domGap,
      if (totalGaps > 0)
        'cov_reg': double.parse((domCount / totalGaps).toStringAsFixed(2)),
      if (totalGaps > 0)
        'gaps': {for (final e in _gapHist.entries) '${e.key}': e.value},
    };
  }

  /// Clears all evidence. Called when the effect is torn down / re-created so a
  /// stale monitor never leaks counts into the next SwapEffect instance.
  void reset() {
    _counted = 0;
    _early = 0;
    _onTime = 0;
    _late = 0;
    _offSumMs = 0.0;
    for (var i = 0; i < _offHist.length; i++) {
      _offHist[i] = 0;
    }
    _gapHist.clear();
    _lastSwapMs = 0;
    _hasLastSwap = false;
  }
}
