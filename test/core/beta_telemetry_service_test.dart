import 'package:crowd/core/beta_telemetry_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BetaTelemetryService.decideTier anomaly triggers', () {
    test('cadence_drop triggers tier 1 even when reportScore >= 50', () {
      BetaTelemetryService.startSession(
        'test-session-cadence',
        optIn: false,
        role: 'solo',
      );
      final d = BetaTelemetryService.decideTier(
        reportScore: 82,
        droppedBeatsPct: 0.30,
      );
      expect(d.tier, 1);
      expect(d.reasons, contains('cadence_drop'));
    });

    test('bpm_jumps >= 5 triggers tier 1', () {
      BetaTelemetryService.startSession(
        'test-session-jumps',
        optIn: false,
        role: 'solo',
      );
      final d = BetaTelemetryService.decideTier(
        reportScore: 80,
        bpmJumpCount: 5,
      );
      expect(d.tier, 1);
      expect(d.reasons, contains('bpm_jumps'));
    });

    test('syncDegraded triggers tier 1', () {
      BetaTelemetryService.startSession(
        'test-session-sync',
        optIn: false,
        role: 'client',
      );
      final d = BetaTelemetryService.decideTier(
        reportScore: 85,
        syncDegraded: true,
      );
      expect(d.tier, 1);
      expect(d.reasons, contains('sync_degraded'));
    });
  });
}
