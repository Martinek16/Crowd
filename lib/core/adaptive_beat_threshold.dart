/// Session-scoped adaptive onset threshold adjustment.
///
/// Tracks the ratio of "bad" beats (OSF below current threshold) to total beats
/// in rolling windows of [_windowBeats]. If the bad-beat rate exceeds
/// [_maxBadRatio], nudges the threshold up (stricter). If below [_minBadRatio],
/// nudges it back down toward [baseThreshold].
///
/// Bounds: [_minThreshold]..[_maxThreshold]. Resets to [baseThreshold] each session.
class AdaptiveBeatThreshold {
  final double baseThreshold;

  static const double _nudgeStep    = 0.03;
  static const double _minThreshold = 0.30;
  // Ceiling matches BeatDetector internal limit — TC53E telemetry showed
  // runaway to 0.75 caused real beats to be missed (same root cause fixed
  // there in 1.0.1; aligning this layer prevents the same failure here).
  static const double _maxThreshold = 0.55;
  static const double _maxBadRatio  = 0.45; // >45% bad → tighten (was 0.35)
  static const double _minBadRatio  = 0.08; // <8% bad → relax toward base
  static const int    _windowBeats  = 20;   // evaluate every N beats

  double _current;
  int _windowGood = 0;
  int _windowBad  = 0;
  int _totalBeats = 0;

  /// Called when threshold changes. Receives new value and 'up' or 'down'.
  void Function(double newThresh, String direction)? onThresholdChanged;

  AdaptiveBeatThreshold({required this.baseThreshold})
      : _current = baseThreshold;

  double get current => _current;
  int    get totalBeats => _totalBeats;

  // ── Config constants exposed for telemetry ────────────────────────────────
  static double get kNudgeStep    => _nudgeStep;
  static double get kMinThreshold => _minThreshold;
  static double get kMaxThreshold => _maxThreshold;
  static double get kMaxBadRatio  => _maxBadRatio;
  static double get kMinBadRatio  => _minBadRatio;
  static int    get kWindowBeats  => _windowBeats;

  /// Record a beat with its OSF. Returns updated threshold.
  ///
  /// [freezeUpward] — when true, suppresses upward adaptation. Pass true
  /// when BeatClock is in searching state: beats detected then are often
  /// noise/guesses with low OSF, so letting them drive the threshold up
  /// creates a runaway loop that persists into the next stable passage.
  double recordBeat({required double osf, bool freezeUpward = false}) {
    _totalBeats++;
    if (osf >= _current) {
      _windowGood++;
    } else {
      _windowBad++;
    }
    if ((_windowGood + _windowBad) >= _windowBeats) {
      _evaluate(freezeUpward: freezeUpward);
      _windowGood = 0;
      _windowBad  = 0;
    }
    return _current;
  }

  void _evaluate({bool freezeUpward = false}) {
    final total = _windowGood + _windowBad;
    if (total == 0) return;
    final badRatio = _windowBad / total;
    if (!freezeUpward && badRatio > _maxBadRatio && _current < _maxThreshold) {
      _current = (_current + _nudgeStep).clamp(_minThreshold, _maxThreshold);
      onThresholdChanged?.call(_current, 'up');
    } else if (badRatio < _minBadRatio && _current > baseThreshold) {
      _current = (_current - _nudgeStep).clamp(baseThreshold, _maxThreshold);
      onThresholdChanged?.call(_current, 'down');
    }
  }

  /// Reset to base — call at session start.
  void reset() {
    _current    = baseThreshold;
    _windowGood = 0;
    _windowBad  = 0;
    _totalBeats = 0;
  }
}
