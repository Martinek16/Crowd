/// `fe_gap_keep_tempo` (issue-172, dark): keep the tempo across a hole in the
/// audio stream.
///
/// 188, 2026-12-23: twice the microphone gave no frames for 4.9 s and was
/// restarted. The restart empties the on-device model, the older trackers start
/// from nothing and named 194, 107, 150, 87 BPM for 48 s. The music had not
/// changed, so the tempo from before the hole holds until the model has
/// answered again.
///
/// Not cleared by AudioAnalyzer.reset(), which the watchdog restart calls; so a new show
/// within 30 s of the last one can carry the old tempo for up to 5 s.
///
/// Pure Dart, injected time.
class GapTempoHold {
  bool _enabled = false;

  static const double _gapMs = 1500; // same as the screen's "stalled"
  static const double _maxGapMs = 30000; // longer: assume other music
  static const double _keptAgeMs = 3000;
  static const double _backMs = 1000; // model agrees with the kept tempo
  static const double _otherMs = 5000; // model steady on another one
  static const double _capMs = 30000;
  static const double _sureConf = 0.5;
  static const double _tol = 0.06;

  double _lastMs = -1;
  double _kept = 0, _keptMs = -1;
  double _sinceMs = -1; // holding since
  double _runFromMs = -1, _runBpm = 0;

  bool get holding => _sinceMs >= 0;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfg['fe_gap_keep_tempo'];
    if (on is num && on.isFinite) _enabled = on >= 0.5;
    if (!_enabled) reset();
  }

  void reset() {
    _lastMs = -1;
    _kept = 0;
    _keptMs = -1;
    _sinceMs = -1;
    _runFromMs = -1;
  }

  /// One frame. [bpm] is the tempo about to be published, [sure] whether it
  /// is good enough to keep. Returns the tempo to publish instead, or null.
  double? onFrame({
    required double nowMs,
    required double bpm,
    required bool sure,
    double? modelBpm,
    double? modelConf,
  }) {
    if (!_enabled || !nowMs.isFinite) return null;
    final gap = _lastMs < 0 ? 0.0 : nowMs - _lastMs;
    _lastMs = nowMs;
    if (gap < 0 || gap > _maxGapMs) {
      _kept = 0;
      _sinceMs = -1;
    } else if (gap > _gapMs && _kept > 0 && nowMs - gap - _keptMs <= _keptAgeMs) {
      _sinceMs = nowMs;
      _runFromMs = -1;
    }
    if (_sinceMs < 0) {
      if (sure && bpm > 0 && bpm.isFinite) {
        _kept = bpm;
        _keptMs = nowMs;
      }
      return null;
    }
    final m = modelBpm ?? 0;
    if (m > 0 && (modelConf ?? 0) >= _sureConf) {
      if (_runFromMs < 0 || (m / _runBpm - 1).abs() > _tol) {
        _runFromMs = nowMs;
        _runBpm = m;
      }
      final need = (m / _kept - 1).abs() <= _tol ? _backMs : _otherMs;
      if (nowMs - _runFromMs >= need) return _release();
    }
    if (nowMs - _sinceMs >= _capMs) return _release();
    return _kept;
  }

  double? _release() {
    _sinceMs = -1;
    _keptMs = -1;
    return null;
  }
}
