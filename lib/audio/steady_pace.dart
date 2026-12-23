/// `fe_steady_pace` (issue-147, dark): one pace for every effect.
///
/// Owner, 2026-12-22: "we must follow the tempo, but not go slower, faster,
/// slower in a short time". Steps are whole beats, never three; a new pace
/// needs a reason that lasts, starts on a bar (the beat grid applies it there)
/// and then stays for at least [_holdBeats] beats. An unsure tempo never makes
/// the pace faster.
library;

class SteadyPace {
  bool _enabled = false;
  double _holdBeats = 32;
  static const double _reasonMs = 4000;
  static const double _minConf = 0.6;

  int _stride = 2;
  double _changedMs = -1, _wantSinceMs = -1;

  bool get enabled => _enabled;

  /// Beats per change now.
  int get stride => _stride;

  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final on = cfg['fe_steady_pace'];
    if (on is num && on.isFinite) _enabled = on >= 0.5;
    final bars = cfg['fe_steady_hold_bars'];
    if (bars is num && bars.isFinite) {
      _holdBeats = 4 * bars.toDouble().clamp(2.0, 32.0);
    }
    if (!_enabled) reset();
  }

  void reset() {
    _stride = 2;
    _changedMs = -1;
    _wantSinceMs = -1;
  }

  /// One frame; [wanted] is the pace the music asks for right now.
  int update({
    required double nowMs,
    required int wanted,
    required double bpm,
    required double confidence,
  }) {
    if (!_enabled || !nowMs.isFinite) return _stride;
    // Going faster needs a sure tempo; going back to the calmer pace does not.
    if (wanted == _stride ||
        (wanted < _stride && confidence < _minConf) ||
        bpm <= 0) {
      _wantSinceMs = -1;
      return _stride;
    }
    if (_wantSinceMs < 0) _wantSinceMs = nowMs;
    final held = _changedMs < 0 ||
        nowMs - _changedMs >= _holdBeats * 60000.0 / bpm;
    if (held && nowMs - _wantSinceMs >= _reasonMs) {
      _stride = wanted;
      _changedMs = nowMs;
      _wantSinceMs = -1;
    }
    return _stride;
  }
}
