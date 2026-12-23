/// Comfort mode's flashlight (owner 2026-12-22): Flash stays Flash, but the
/// light follows the beat far more slowly — at most one change per [minGapMs],
/// so there are never quick on/off pairs.
class CalmTorch {
  static const int minGapMs = 2000;

  bool _on = false;
  bool _lastWant = false;
  int _wantSinceMs = 0;
  int? _changedMs;

  /// [want] is what the Flash effect would do now; returns what to do. A change
  /// lands on one of the effect's own beat edges; when the effect then stays
  /// put (silence), the light settles to match it.
  bool step(bool want, int nowMs) {
    final edge = want != _lastWant;
    if (edge) {
      _lastWant = want;
      _wantSinceMs = nowMs;
    }
    final settle = want != _on && nowMs - _wantSinceMs >= minGapMs;
    final changed = _changedMs;
    // Never against the effect: its "off" edge must not light a dark torch.
    if (want != _on &&
        (edge || settle) &&
        (changed == null || nowMs - changed >= minGapMs)) {
      _on = !_on;
      _changedMs = nowMs;
    }
    return _on;
  }

  /// Heat, leaving the show: dark at once. The next "on" still waits.
  void forceOff(int nowMs) {
    if (_on) _changedMs = nowMs;
    _on = false;
  }
}
