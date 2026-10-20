import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/acoustic_clipping_reconstructor.dart';

void main() {
  group('AcousticClippingReconstructor', () {
    late AcousticClippingReconstructor reconstructor;

    setUp(() {
      reconstructor = AcousticClippingReconstructor();
    });

    test('default state is dark-launched (disabled)', () {
      expect(reconstructor.enabled, isFalse);
      expect(reconstructor.isClipping, isFalse);
      expect(reconstructor.clipThresh, 0.98);
      expect(reconstructor.crestMin, 1.18);
      expect(reconstructor.expansionGain, 1.8);
      expect(reconstructor.decayAlpha, 0.15);
      expect(reconstructor.sustainFrames, 3);
    });

    test('dark launch: pass-through unchanged when disabled', () {
      // Simulate extreme saturation: peak = 1.0, rms = 0.95 (crest factor ~ 1.05)
      for (int i = 0; i < 5; i++) {
        final result = reconstructor.process(
          rms: 0.95,
          peak: 1.0,
          env: 0.95,
          onset: 0.05,
          bands: [0.9, 0.8, 0.7, 0.7, 0.7, 0.7],
          nowMs: 1000.0 + i * 20.0,
        );
        expect(result.onset, 0.05, reason: 'Disabled module must not alter onset');
        expect(result.env, 0.95, reason: 'Disabled module must not alter env');
      }
    });

    test('applyRemoteConfig clamps all parameters safely', () {
      reconstructor.applyRemoteConfig({
        'acr_enabled': 1,
        'acr_clip_thresh': 0.50, // below min 0.80 -> clamps to 0.80
        'acr_crest_min': 5.0,    // above max 2.0 -> clamps to 2.0
        'acr_expansion_gain': 0.2, // below min 1.0 -> clamps to 1.0
        'acr_decay_alpha': 1.0,  // above max 0.5 -> clamps to 0.5
        'acr_sustain_frames': 50, // above max 20 -> clamps to 20
        'acr_sub_weight': -0.5,  // below min 0.0 -> clamps to 0.0
        'acr_bass_weight': 1.5,  // above max 1.0 -> clamps to 1.0
      });

      expect(reconstructor.enabled, isTrue);
      expect(reconstructor.clipThresh, 0.80);
      expect(reconstructor.crestMin, 2.0);
      expect(reconstructor.expansionGain, 1.0);
      expect(reconstructor.decayAlpha, 0.5);
      expect(reconstructor.sustainFrames, 20);
      expect(reconstructor.subBassWeight, 0.0);
      expect(reconstructor.bassWeight, 1.0);
    });

    test('clipping detection requires sustain frames', () {
      reconstructor.applyRemoteConfig({'acr_enabled': 1});

      // Frame 1: Saturation onset
      var r = reconstructor.process(
        rms: 0.92,
        peak: 1.0,
        env: 0.90,
        onset: 0.0,
        bands: [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        nowMs: 100.0,
      );
      expect(r.isClipping, isFalse, reason: '1 frame is not enough to declare clipping');

      // Frame 2
      r = reconstructor.process(
        rms: 0.92,
        peak: 1.0,
        env: 0.90,
        onset: 0.0,
        bands: [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        nowMs: 120.0,
      );
      expect(r.isClipping, isFalse);

      // Frame 3: Hits sustain threshold of 3
      r = reconstructor.process(
        rms: 0.92,
        peak: 1.0,
        env: 0.90,
        onset: 0.0,
        bands: [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        nowMs: 140.0,
      );
      expect(r.isClipping, isTrue);
    });

    test('reconstructs onset transients from sub-bass flux under clipping', () {
      reconstructor.applyRemoteConfig({
        'acr_enabled': 1,
        'acr_sustain_frames': 1,
        'acr_expansion_gain': 2.0,
        'acr_sub_weight': 0.8,
        'acr_bass_weight': 0.2,
      });

      // Establish baseline clipping
      reconstructor.process(
        rms: 0.95,
        peak: 1.0,
        env: 1.0,
        onset: 0.01, // Squashed flat raw onset
        bands: [0.2, 0.2, 0.2, 0.2, 0.2, 0.2],
        nowMs: 1000.0,
      );

      // Next frame: sudden kick drum sub-bass hit (+0.4 sub-bass, +0.1 bass)
      // Low-frequency flux = 0.4 * 0.8 + 0.1 * 0.2 = 0.32 + 0.02 = 0.34
      // Reconstructed impulse = 0.34 * 2.0 = 0.68
      final result = reconstructor.process(
        rms: 0.95,
        peak: 1.0,
        env: 1.0,
        onset: 0.02, // Squashed flat raw onset
        bands: [0.6, 0.3, 0.2, 0.2, 0.2, 0.2],
        nowMs: 1020.0,
      );

      expect(result.isClipping, isTrue);
      expect(result.reconstructedImpulse, closeTo(0.68, 0.01));
      expect(result.onset, closeTo(0.68, 0.01));
      expect(result.onset, greaterThan(0.02));
    });

    test('unclipped signal clears clipping state and retains clean dynamics', () {
      reconstructor.applyRemoteConfig({
        'acr_enabled': 1,
        'acr_sustain_frames': 1,
      });

      // Frame with clipping
      var r = reconstructor.process(
        rms: 0.95,
        peak: 1.0,
        env: 0.95,
        onset: 0.1,
        bands: [0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
        nowMs: 100.0,
      );
      expect(r.isClipping, isTrue);

      // Normal unclipped signal (crest factor = 0.7 / 0.25 = 2.8 > 1.18)
      r = reconstructor.process(
        rms: 0.25,
        peak: 0.70,
        env: 0.30,
        onset: 0.45,
        bands: [0.3, 0.3, 0.2, 0.2, 0.1, 0.1],
        nowMs: 120.0,
      );
      expect(r.isClipping, isFalse);
      expect(r.onset, 0.45);
    });

    test('reset clears internal state completely and deterministically', () {
      reconstructor.applyRemoteConfig({
        'acr_enabled': 1,
        'acr_sustain_frames': 1,
      });

      reconstructor.process(
        rms: 0.95,
        peak: 1.0,
        env: 0.95,
        onset: 0.05,
        bands: [0.8, 0.8, 0.5, 0.5, 0.5, 0.5],
        nowMs: 100.0,
      );
      expect(reconstructor.isClipping, isTrue);

      reconstructor.reset();
      expect(reconstructor.isClipping, isFalse);

      // Processing clean frame after reset
      final r = reconstructor.process(
        rms: 0.2,
        peak: 0.5,
        env: 0.2,
        onset: 0.1,
        bands: [0.1, 0.1, 0.1, 0.1, 0.1, 0.1],
        nowMs: 200.0,
      );
      expect(r.isClipping, isFalse);
      expect(r.onset, 0.1);
    });
  });
}
