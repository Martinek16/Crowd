// issue-128: TorchTelemetry pure-Dart p50/p95, calls/min, and stuck summary.
import 'package:crowd/platform/torch_telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TorchTelemetry', () {
    test('percentile handles empty, invalid, and unsorted samples', () {
      expect(TorchTelemetry.percentile([], 0.5), isNull);
      expect(TorchTelemetry.percentile([double.nan, -5.0], 0.5), isNull);
      expect(TorchTelemetry.percentile([18.0], 0.5), 18.0);
      final samples = [40.0, 10.0, 20.0, 100.0, 30.0];
      expect(TorchTelemetry.percentile(samples, 0.50), 30.0);
      expect(TorchTelemetry.percentile(samples, 0.95), 100.0);
    });

    test('buildSummary returns empty map when torch was never used', () {
      final m = TorchTelemetry.buildSummary(
        calls: 0,
        sessionDurationMs: 60000,
        latenciesMs: const [],
        nativeStuck: 0,
        dartErrors: 0,
        levelSteps: 5,
      );
      expect(m, isEmpty);
    });

    test('buildSummary computes calls/min, p50/p95, and combined stuck count',
        () {
      final m = TorchTelemetry.buildSummary(
        calls: 120,
        sessionDurationMs: 120000, // 2 min -> 60.0 cpm
        latenciesMs: [12.4, 15.2, 18.9, 22.1, 45.6],
        nativeStuck: 1,
        dartErrors: 2,
        levelSteps: 5,
      );
      expect(m['t_calls'], 120);
      expect(m['t_cpm'], 60.0);
      expect(m['t_stuck'], 3);
      expect(m['t_steps'], 5);
      expect(m['t_lat_n'], 5);
      expect(m['t_lat_p50'], 18.9);
      expect(m['t_lat_p95'], 45.6);
    });
  });
}
