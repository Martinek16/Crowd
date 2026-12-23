import 'dart:math' as math;

/// The colour that waits for the first beat breathes (issue-175, only with
/// `smc_enabled`): a slow dim and back while the master clock listens, and an
/// even glide to full once it has the beat.
///
/// One dim takes [periodMs], a tenth of the flash limit (WCAG 2.2 SC 2.3.1).
/// Pure Dart, time comes in as frame steps.
class StartBreath {
  static const double periodMs = 3200;
  static const double depth = 0.30;
  static const double _releaseTauMs = 500;

  double _ms = 0;
  double _gain = 1.0;

  /// Share of the painted light, 1 = untouched.
  double get gain => _gain;

  /// The screen has to be painted every frame.
  bool get active => _gain < 1.0;

  double step({required bool holding, required double dtMs}) {
    final dt = dtMs.isFinite ? dtMs.clamp(0.0, 100.0) : 0.0;
    if (holding) {
      _ms += dt;
      final wave = 0.5 - 0.5 * math.cos(2 * math.pi * _ms / periodMs);
      _gain = 1.0 - depth * wave;
      return _gain;
    }
    _ms = 0;
    if (_gain < 1.0) {
      _gain = 1.0 - (1.0 - _gain) * math.exp(-dt / _releaseTauMs);
      if (_gain > 0.995) _gain = 1.0;
    }
    return _gain;
  }

  void reset() {
    _ms = 0;
    _gain = 1.0;
  }
}
