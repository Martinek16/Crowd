import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/muffled_mic_compensator.dart';

void main() {
  group('MuffledMicCompensator', () {
    late MuffledMicCompensator compensator;

    setUp(() {
      compensator = MuffledMicCompensator();
    });

    test('default state is dark-launched (disabled)', () {
      expect(compensator.enabled, isFalse);
      expect(compensator.isMuffled, isFalse);
      expect(compensator.centroidThresh, 0.22);
      expect(compensator.tiltThresh, 0.08);
      expect(compensator.subBoost, 2.2);
      expect(compensator.sustainFrames, 3);
      expect(compensator.minBassEnergy, 0.05);
    });

    test('dark launch: returns default multiplier 1.0 when disabled', () {
      // Muffled acoustic conditions (phone in pocket)
      for (int i = 0; i < 5; i++) {
        final result = compensator.process(
          bands: [0.7, 0.6, 0.1, 0.05, 0.01, 0.0],
          spectralCentroid: 0.12,
          rms: 0.4,
          nowMs: 1000.0 + i * 20.0,
        );
        expect(result.isMuffled, isFalse, reason: 'Disabled module must not declare muffled state');
        expect(result.subBassBoostMultiplier, 1.0, reason: 'Multiplier must remain 1.0 when disabled');
      }
    });

    test('applyRemoteConfig clamps all parameters safely', () {
      compensator.applyRemoteConfig({
        'mmc_enabled': 1,
        'mmc_centroid_thresh': 0.01, // below min 0.05 -> clamps to 0.05
        'mmc_tilt_thresh': 0.50,     // above max 0.30 -> clamps to 0.30
        'mmc_sub_boost': 0.5,        // below min 1.0 -> clamps to 1.0
        'mmc_sustain_frames': 50,    // above max 30 -> clamps to 30
        'mmc_min_bass': 0.001,       // below min 0.01 -> clamps to 0.01
      });

      expect(compensator.enabled, isTrue);
      expect(compensator.centroidThresh, 0.05);
      expect(compensator.tiltThresh, 0.30);
      expect(compensator.subBoost, 1.0);
      expect(compensator.sustainFrames, 30);
      expect(compensator.minBassEnergy, 0.01);
    });

    test('detects muffled acoustic profile after sustain frames', () {
      compensator.applyRemoteConfig({'mmc_enabled': 1, 'mmc_sustain_frames': 3});

      // Frame 1: Pocket muffled sound
      var r = compensator.process(
        bands: [0.6, 0.5, 0.08, 0.02, 0.01, 0.0],
        spectralCentroid: 0.15,
        rms: 0.35,
        nowMs: 100.0,
      );
      expect(r.isMuffled, isFalse, reason: '1 frame is not enough to declare muffled');
      expect(r.subBassBoostMultiplier, 1.0);

      // Frame 2
      r = compensator.process(
        bands: [0.6, 0.5, 0.08, 0.02, 0.01, 0.0],
        spectralCentroid: 0.15,
        rms: 0.35,
        nowMs: 120.0,
      );
      expect(r.isMuffled, isFalse);

      // Frame 3: Hits sustain threshold of 3
      r = compensator.process(
        bands: [0.6, 0.5, 0.08, 0.02, 0.01, 0.0],
        spectralCentroid: 0.15,
        rms: 0.35,
        nowMs: 140.0,
      );
      expect(r.isMuffled, isTrue);
      expect(r.subBassBoostMultiplier, 2.2);
    });

    test('bright/open acoustic sound clears muffled state', () {
      compensator.applyRemoteConfig({
        'mmc_enabled': 1,
        'mmc_sustain_frames': 1,
      });

      // Initially muffled
      var r = compensator.process(
        bands: [0.6, 0.5, 0.05, 0.02, 0.01, 0.0],
        spectralCentroid: 0.14,
        rms: 0.3,
        nowMs: 100.0,
      );
      expect(r.isMuffled, isTrue);

      // Transition to open bright sound: high-mid and treble active
      r = compensator.process(
        bands: [0.4, 0.4, 0.3, 0.4, 0.5, 0.6],
        spectralCentroid: 0.65,
        rms: 0.4,
        nowMs: 120.0,
      );
      expect(r.isMuffled, isFalse);
      expect(r.subBassBoostMultiplier, 1.0);
    });

    test('pure silence does not falsely trigger muffled state', () {
      compensator.applyRemoteConfig({
        'mmc_enabled': 1,
        'mmc_sustain_frames': 1,
        'mmc_min_bass': 0.05,
      });

      // Silent room with low centroid estimate
      final r = compensator.process(
        bands: [0.01, 0.01, 0.0, 0.0, 0.0, 0.0],
        spectralCentroid: 0.10,
        rms: 0.005,
        nowMs: 100.0,
      );
      expect(r.isMuffled, isFalse, reason: 'Low energy must not trigger muffled compensation');
      expect(r.subBassBoostMultiplier, 1.0);
    });

    test('reset clears internal state deterministically', () {
      compensator.applyRemoteConfig({
        'mmc_enabled': 1,
        'mmc_sustain_frames': 1,
      });

      compensator.process(
        bands: [0.8, 0.6, 0.05, 0.02, 0.01, 0.0],
        spectralCentroid: 0.12,
        rms: 0.4,
        nowMs: 100.0,
      );
      expect(compensator.isMuffled, isTrue);

      compensator.reset();
      expect(compensator.isMuffled, isFalse);

      // Next frame with sustain = 2 requires multiple frames
      compensator.applyRemoteConfig({'mmc_sustain_frames': 2});
      final r = compensator.process(
        bands: [0.8, 0.6, 0.05, 0.02, 0.01, 0.0],
        spectralCentroid: 0.12,
        rms: 0.4,
        nowMs: 200.0,
      );
      expect(r.isMuffled, isFalse);
    });
  });
}
