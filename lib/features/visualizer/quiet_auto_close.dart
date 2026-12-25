/// Ends a show nobody plays music to: two minutes of quiet.
///
/// A knock or a cough is not music. Before this, one frame over the limit
/// started the two minutes again: on two shows of 2026-12-24 a noise of 0.1 s
/// kept the lights on for 90 and 162 s more (work/issue-177.md). Now the count
/// starts again only once [soundMs] of sound have come together; quiet takes a
/// tenth of its own length off that sum. A hole in the frames (the app was in
/// the background) starts everything again.
///
/// Pure Dart, injected time.
class QuietAutoClose {
  static const int closeMs = 120 * 1000;
  static const double soundMs = 1000;
  static const double _forget = 0.1;
  static const int _holeMs = 2000;

  int? _quietSinceMs;
  int _lastMs = 0;
  double _soundMs = 0;

  /// One audio frame; true = the show may end now.
  bool update(int nowMs, {required bool quiet}) {
    final since = _quietSinceMs;
    final gap = nowMs - _lastMs;
    final dt = gap.clamp(0, 250);
    _lastMs = nowMs;
    if (since == null || gap > _holeMs) {
      _quietSinceMs = null;
      if (quiet) {
        _quietSinceMs = nowMs;
        _soundMs = 0;
      }
      return false;
    }
    if (quiet) {
      _soundMs = (_soundMs - _forget * dt).clamp(0, soundMs);
      return nowMs - since >= closeMs;
    }
    _soundMs += dt;
    if (_soundMs >= soundMs) _quietSinceMs = null;
    return false;
  }
}
