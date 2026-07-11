import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/latency_calibration.dart';

void main() {
  group('LatencyCalibrationStats.fromSamples', () {
    test('clean run: tight samples accepted, median correct', () {
      final samples = [61.0, 63.0, 62.0, 60.0, 64.0, 62.5, 61.5, 63.5, 62.0, 61.0, 63.0, 62.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 12);
      expect(s.medianMs, closeTo(62.0, 0.5));
      expect(s.spreadMs, lessThan(5.0));
    });

    test('echo outlier is rejected without shifting the median', () {
      final samples = [61.0, 63.0, 62.0, 60.0, 64.0, 62.5, 61.5, 63.5, 62.0, 61.0, 63.0, 262.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 11);
      expect(s.medianMs, closeTo(62.0, 1.0));
    });

    test('too few detections fails quality gate', () {
      final s = LatencyCalibrationStats.fromSamples(
        [60.0, 61.0, 62.0, 63.0, 64.0],
        played: 12,
      );
      expect(s.ok, isFalse);
      expect(s.kept, 5);
    });

    test('wide scatter (noisy room) fails quality gate', () {
      final samples = [20.0, 80.0, 140.0, 45.0, 200.0, 95.0, 160.0, 30.0, 110.0, 70.0, 180.0, 55.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isFalse);
    });

    test('offsetMs subtracts the HAL estimate when available', () {
      final samples = List<double>.filled(10, 90.0);
      final s = LatencyCalibrationStats.fromSamples(
        samples,
        played: 12,
        halLatencyMs: 35.0,
      );
      expect(s.ok, isTrue);
      expect(s.offsetMs, closeTo(55.0, 0.1));
    });

    test('offsetMs equals the full median when HAL is unavailable', () {
      final samples = List<double>.filled(10, 90.0);
      final s = LatencyCalibrationStats.fromSamples(
        samples,
        played: 12,
        halLatencyMs: -1.0,
      );
      expect(s.offsetMs, closeTo(90.0, 0.1));
    });

    test('non-finite and out-of-range samples are dropped up front', () {
      final samples = [
        double.nan, double.infinity, -20.0, 600.0,
        61.0, 62.0, 63.0, 62.0, 61.5, 62.5,
      ];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 6);
      expect(s.medianMs, closeTo(62.0, 0.5));
    });

    test('implausibly small median (<5 ms) is rejected', () {
      final samples = List<double>.filled(10, 3.5);
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      // 3.5 ms is faster than any real speaker->mic->app path, so the
      // quality gate (median >= 5 ms) must refuse to trust the run.
      expect(s.ok, isFalse);
    });
  });
}
