import '../../core/device/device_checker.dart';

/// Gate for the camera-visible hidden brand overlay (complementary-frame
/// flicker-fusion). The effect is only safe/effective when the device can
/// actually sustain a high frame rate — at <90 Hz the +δ/−δ alternation drops
/// to ≤45 Hz per phase and becomes visible to the eye. We also require a real
/// achieved frame rate (not just panel capability) because Flutter may render
/// at 60 Hz on a 120 Hz panel; a single dropped/throttled frame breaks the
/// complementary pair and produces a visible flash.
///
/// Returns false → caller renders no overlay (silent degradation, never risks
/// visible flicker on an unsupported device).
bool canRunHiddenBrand({
  required double panelHz,
  required double measuredHz,
  required double dpr,
  required RuntimeState runtime,
}) {
  if (panelHz < 90.0) return false; // panel must support high refresh
  if (measuredHz < 85.0) return false; // must actually be achieving it
  if (dpr < 2.5) return false; // newer/denser displays only
  if (runtime.shouldReduceQuality) return false; // battery <15% / lowPower / thermal
  if (runtime.isLowPowerMode) return false;
  if (runtime.batteryLevel < 0.20) return false;
  return true;
}

/// Convert a list of recent inter-frame times (ms) into an achieved FPS using
/// the p95 frame time (slowest frames dominate perceived smoothness). Returns 0
/// when there aren't enough samples to be meaningful.
double measuredFpsFromFrameTimes(List<double> frameTimesMs) {
  if (frameTimesMs.length < 30) return 0.0;
  final sorted = List<double>.from(frameTimesMs)..sort();
  final idx = ((sorted.length - 1) * 0.95).round();
  final p95Ms = sorted[idx];
  if (p95Ms <= 0) return 0.0;
  return 1000.0 / p95Ms;
}
