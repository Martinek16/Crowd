import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/vocal_scream_gate.dart';

void main() {
  group('VocalScreamGate', () {
    late VocalScreamGate gate;

    setUp(() {
      gate = VocalScreamGate();
    });

    test('default state is dark-launched (disabled)', () {
      expect(gate.enabled, isFalse);
      expect(gate.isScream, isFalse);
      expect(gate.midRatioThresh, 0.65);
      expect(gate.subBassMax, 0.12);
      expect(gate.suppressionFactor, 0.15);
      expect(gate.sustainFrames, 2);
    });

    test('dark launch: pass-through unchanged when disabled', () {
      // High mid-ratio vocal burst
      final screamBands = [0.02, 0.05, 0.40, 0.45, 0.05, 0.03];
      for (int i = 0; i < 5; i++) {
        final result = gate.process(
          bands: screamBands,
          onset: 0.85,
          nowMs: 1000.0 + i * 20.0,
        );
        expect(result.suppressedOnset, 0.85, reason: 'Disabled gate must not alter onset');
        expect(result.suppressionFactor, 1.0);
      }
    });

    test('applyRemoteConfig clamps all parameters safely', () {
      gate.applyRemoteConfig({
        'vsg_enabled': 1,
        'vsg_mid_ratio_thresh': 0.10, // below min 0.40 -> clamps to 0.40
        'vsg_sub_bass_max': 0.80,     // above max 0.30 -> clamps to 0.30
        'vsg_suppression_factor': 0.90, // above max 0.50 -> clamps to 0.50
        'vsg_sustain_frames': 50,     // above max 20 -> clamps to 20
      });

      expect(gate.enabled, isTrue);
      expect(gate.midRatioThresh, 0.40);
      expect(gate.subBassMax, 0.30);
      expect(gate.suppressionFactor, 0.50);
      expect(gate.sustainFrames, 20);
    });

    test('suppresses scream transients after sustain frames', () {
      gate.applyRemoteConfig({
        'vsg_enabled': 1,
        'vsg_sustain_frames': 2,
        'vsg_suppression_factor': 0.15,
      });

      // Vocal cheer/scream: high mid, virtually zero sub-bass
      final screamBands = [0.01, 0.04, 0.42, 0.43, 0.06, 0.04];

      // Frame 1
      var res = gate.process(bands: screamBands, onset: 0.80, nowMs: 1000.0);
      expect(res.isScream, isFalse, reason: 'Frame 1 must not trigger before sustain count');
      expect(res.suppressedOnset, 0.80);

      // Frame 2 (sustained)
      res = gate.process(bands: screamBands, onset: 0.80, nowMs: 1020.0);
      expect(res.isScream, isTrue, reason: 'Frame 2 meets sustain frames and triggers gate');
      expect(res.suppressedOnset, closeTo(0.80 * 0.15, 1e-4));
      expect(res.suppressionFactor, 0.15);
    });

    test('allows musical kicks with heavy sub-bass even with high mids', () {
      gate.applyRemoteConfig({
        'vsg_enabled': 1,
        'vsg_sub_bass_max': 0.12,
      });

      // Loud musical drop with synth chord: high mids but strong sub-bass kick
      final kickBands = [0.60, 0.30, 0.50, 0.50, 0.10, 0.10];

      for (int i = 0; i < 5; i++) {
        final res = gate.process(bands: kickBands, onset: 0.90, nowMs: 1000.0 + i * 20.0);
        expect(res.isScream, isFalse, reason: 'Presence of sub-bass (> 0.12) proves musical kick, not scream');
        expect(res.suppressedOnset, 0.90);
      }
    });

    test('recovery hysteresis when crowd stops screaming', () {
      gate.applyRemoteConfig({
        'vsg_enabled': 1,
        'vsg_sustain_frames': 2,
      });

      final screamBands = [0.01, 0.02, 0.50, 0.45, 0.01, 0.01];
      final musicBands = [0.40, 0.30, 0.20, 0.10, 0.05, 0.05];

      // Enter scream state
      gate.process(bands: screamBands, onset: 0.8, nowMs: 1000.0);
      var res = gate.process(bands: screamBands, onset: 0.8, nowMs: 1020.0);
      expect(res.isScream, isTrue);

      // Music resumes
      res = gate.process(bands: musicBands, onset: 0.7, nowMs: 1040.0);
      // Hysteresis step
      res = gate.process(bands: musicBands, onset: 0.7, nowMs: 1060.0);
      expect(res.isScream, isFalse);
      expect(res.suppressedOnset, 0.7);
    });

    test('reset clears internal state deterministically', () {
      gate.applyRemoteConfig({'vsg_enabled': 1, 'vsg_sustain_frames': 1});
      final screamBands = [0.01, 0.01, 0.50, 0.45, 0.01, 0.01];

      gate.process(bands: screamBands, onset: 0.9, nowMs: 1000.0);
      expect(gate.isScream, isTrue);

      gate.reset();
      expect(gate.isScream, isFalse);

      final res = gate.process(bands: [0.3, 0.3, 0.2, 0.2, 0.1, 0.1], onset: 0.5, nowMs: 1020.0);
      expect(res.isScream, isFalse);
      expect(res.suppressedOnset, 0.5);
    });

    test('handles empty bands safely', () {
      final res = gate.process(bands: [], onset: 0.42, nowMs: 1000.0);
      expect(res.isScream, isFalse);
      expect(res.suppressedOnset, 0.42);
    });
  });
}
