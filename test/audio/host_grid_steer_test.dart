import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/host_grid_steer.dart';

void main() {
  group('HostGridSteer', () {
    test('default OFF: calculates anchor without lead subtraction', () {
      final steer = HostGridSteer();
      expect(steer.enabled, isFalse);

      final reseed = steer.update(
        nowMs: 1000,
        bpm: 120.0,
        msToNextBeat: 250.0,
        stride: 1,
        locked: true,
        beatInBar: 0,
        beatsPerBar: 4,
        sectionStride: false,
      );

      expect(reseed, isTrue);
      expect(steer.anchorMs, equals(1250));
    });

    test('hgs_fire_lead_ms subtracts anticipation lead from anchorMs', () {
      final steer = HostGridSteer()
        ..applyRemoteConfig({
          'hgs_enabled': 1,
          'hgs_fire_lead_ms': 60.0,
        });

      expect(steer.enabled, isTrue);

      final reseed = steer.update(
        nowMs: 1000,
        bpm: 120.0,
        msToNextBeat: 250.0,
        stride: 1,
        locked: true,
        beatInBar: 0,
        beatsPerBar: 4,
        sectionStride: false,
      );

      expect(reseed, isTrue);
      // anchor should be nowMs + (msToNextBeat - fireLeadMs) = 1000 + (250 - 60) = 1190
      expect(steer.anchorMs, equals(1190));
    });

    test('reset clears state and unsets anchor', () {
      final steer = HostGridSteer();
      steer.update(
        nowMs: 1000,
        bpm: 120.0,
        msToNextBeat: 250.0,
        stride: 1,
        locked: true,
        beatInBar: 0,
        beatsPerBar: 4,
        sectionStride: false,
      );
      expect(steer.anchorMs, greaterThan(0));

      steer.reset();
      expect(steer.anchorMs, equals(0));
    });
  });
}
