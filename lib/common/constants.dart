/// Application-wide constants
class AppConstants {
  AppConstants._();

  // UI constants
  static const double doubleTapExitDelay = 300.0;

  // Visualizer Parameters
  static const int cooldownSwapMs = 400;
  static const int flashDurationMs = 120;
  static const int flashCooldownMs = 450;
  static const int pulseDurationMs = 700;
  static const double barsSmoothingAlpha = 0.18;

  // Default thresholds (at sensitivity 0.5)
  static const double onsetThreshold = 0.45;
  static const double envThreshold = 0.50;

  /// Compute onset threshold from sensitivity (0.0–1.0).
  /// Low sensitivity → high threshold (harder to trigger).
  static double onsetForSensitivity(double s) => _lerp(0.70, 0.20, s);

  /// Compute envelope threshold from sensitivity (0.0–1.0).
  static double envForSensitivity(double s) => _lerp(0.75, 0.25, s);

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}
