import 'dart:typed_data';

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
  double? lastFrameMs,
}) {
  if (panelHz < 90.0) return false; // panel must support high refresh
  if (measuredHz < 85.0) return false; // must actually be achieving it
  if (dpr < 2.5) return false; // newer/denser displays only
  if (runtime.shouldReduceQuality) return false; // battery <15% / lowPower / thermal
  if (runtime.isLowPowerMode) return false;
  if (runtime.batteryLevel < 0.20) return false;
  if (lastFrameMs != null && lastFrameMs > 16.7) return false; // frame-drop safety guard
  return true;
}

/// Sort buffer, grown on demand and reused, so the p95 costs no copy.
Float64List _fpsScratch = Float64List(0);

/// Memo of the last answer, keyed on (list identity, length).
///
/// The caller's buffer is APPEND-ONLY and stops growing at its cap, so the same
/// instance at the same length holds the same samples and therefore the same
/// p95. Once the buffer is full the answer never changes again and this
/// function stops sorting altogether. A caller that mutates elements in place
/// without changing the length would read a stale value — nothing does, and
/// nothing may.
List<double>? _fpsMemoFor;
int _fpsMemoLength = -1;
double _fpsMemoValue = 0.0;

/// Convert a list of recent inter-frame times (ms) into an achieved FPS using
/// the p95 frame time (slowest frames dominate perceived smoothness). Returns 0
/// when there aren't enough samples to be meaningful.
double measuredFpsFromFrameTimes(List<double> frameTimesMs) {
  final n = frameTimesMs.length;
  if (n < 30) return 0.0;
  if (identical(_fpsMemoFor, frameTimesMs) && _fpsMemoLength == n) {
    return _fpsMemoValue;
  }

  if (_fpsScratch.length < n) _fpsScratch = Float64List(n);
  final sorted = _fpsScratch.length == n
      ? _fpsScratch
      : Float64List.sublistView(_fpsScratch, 0, n);
  sorted.setRange(0, n, frameTimesMs);
  sorted.sort();
  final idx = ((n - 1) * 0.95).round();
  final p95Ms = sorted[idx];
  final value = p95Ms <= 0 ? 0.0 : 1000.0 / p95Ms;

  _fpsMemoFor = frameTimesMs;
  _fpsMemoLength = n;
  _fpsMemoValue = value;
  return value;
}
