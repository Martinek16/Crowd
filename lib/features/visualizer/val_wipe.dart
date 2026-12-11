/// "Val" — the replacement look for the Flow effect (issue-104, dark
/// `val_enabled`).
///
/// Motivation (owner, 2026-12-11): Flow's colour tide wobbles the two colours
/// up and down and reads as "strange" both up close and in a crowd. Val keeps
/// Flow's role as the flowing alternative to Basic, without the wobble: the
/// next colour slides across the screen from the bottom with a hard edge, like
/// a curtain. Two colours only, no blend.
///
/// Which colour shows is a pure function of the shared bar grid: colour A in
/// the first half of the bar, colour B in the second half. Phones that share
/// the grid therefore show the same colour without any per-phone counter, and
/// the change lands every 2 beats in 4/4 (0.7 s at 170 BPM, 1.5 s at 80 BPM).
/// A drop flips the colour on every beat for one bar; no pulse holds the
/// colour (never a swap without a heard pulse, SPEC R1/R6).
///
/// Safety: two wipe starts are at least [minWipeGapMs] apart (<= 2.5 changes
/// per second, under WCAG 2.3.1's 3), and a wipe sweeps the screen rather than
/// switching it at once.
///
/// Pure Dart, injected time, deterministic.
class ValWipe {
  static const int minWipeGapMs = 400;

  bool _enabled = false;
  bool _showingB = false;
  bool _fromB = false;
  double _wipeAgeMs = 0;
  double _wipeMs = 0; // 0 = no wipe running
  int _lastWipeStartMs = -100000;
  int _dropBeatsLeft = 0;
  bool _dropTargetB = false;

  bool get enabled => _enabled;

  /// Colour now settled (or being wiped in): false = A, true = B.
  bool get showingB => _showingB;

  /// Colour under the curtain while a wipe runs.
  bool get fromB => _fromB;

  /// 0..1 share of the screen height the new colour covers; 1 when idle.
  double get coverage {
    if (_wipeMs <= 0) return 1.0;
    final p = (_wipeAgeMs / _wipeMs).clamp(0.0, 1.0);
    // Ease-out: fast start, soft landing.
    return 1.0 - (1.0 - p) * (1.0 - p);
  }

  /// Key `val_enabled` (>= 0.5 on).
  void applyRemoteConfig(Map<String, dynamic> cfg) {
    final en = (cfg['val_enabled'] as num?)?.toDouble();
    if (en != null) _enabled = en >= 0.5;
  }

  /// Wipe length: half a beat, 200–600 ms.
  static double wipeMsFor(double bpm) {
    if (bpm <= 0) return 400;
    return (30000 / bpm).clamp(200.0, 600.0);
  }

  /// One audio frame. [confidentPulse] false = hold the colour.
  void onFrame({
    required int nowMs,
    required bool confidentPulse,
    required double bpm,
    required double barPhase,
    required bool beatEdge,
    required bool dropEdge,
  }) {
    if (!confidentPulse || bpm <= 0) {
      _dropBeatsLeft = 0;
      return;
    }
    bool target;
    if (dropEdge) {
      _dropBeatsLeft = 4;
      _dropTargetB = !_showingB;
    } else if (beatEdge && _dropBeatsLeft > 0) {
      _dropTargetB = !_dropTargetB;
    }
    if (_dropBeatsLeft > 0) {
      if (beatEdge || dropEdge) _dropBeatsLeft--;
      target = _dropTargetB;
    } else {
      target = (barPhase % 1.0) >= 0.5;
    }
    if (target == _showingB) return;
    if (nowMs - _lastWipeStartMs < minWipeGapMs) return;
    _lastWipeStartMs = nowMs;
    _fromB = _showingB;
    _showingB = target;
    _wipeAgeMs = 0;
    _wipeMs = wipeMsFor(bpm);
  }

  /// Advance the running wipe by one paint step.
  void advance(double deltaMs) {
    if (_wipeMs <= 0) return;
    _wipeAgeMs += deltaMs.clamp(0.0, 100.0);
    if (_wipeAgeMs >= _wipeMs) {
      _wipeMs = 0;
      _fromB = _showingB;
    }
  }

  void reset() {
    _showingB = false;
    _fromB = false;
    _wipeAgeMs = 0;
    _wipeMs = 0;
    _lastWipeStartMs = -100000;
    _dropBeatsLeft = 0;
    _dropTargetB = false;
  }
}
