import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/structure_classifier.dart';

void main() {
  group('StructureClassifier (5 Outro vs PreDropBreath scenarios)', () {
    test('1. EDM buildup (snare roll + riser + sub-vacuum) produces high tensionRaw', () {
      final sc = StructureClassifier()..applyRemoteConfig({'stc_enabled': 1});
      var t = 0.0;
      StructureFeatures res = StructureFeatures.neutral;

      // 3 s steady groove baseline
      for (var i = 0; i < 150; i++, t += 20.0) {
        res = sc.process(
          nowMs: t,
          rawRms: 0.35,
          subBass: 0.50,
          midBandEnergy: (i % 25 == 0) ? 0.40 : 0.10,
          highEnergy: 0.20,
          spectralCentroid: 0.30,
          bpm: 128.0,
          tensionMemory: 0.10,
          beatsToBoundary: 4.0,
          phraseConfidence: 0.8,
          breathElapsedSec: 0.0,
        );
      }

      // 2.5 s rising centroid + stripped sub-bass + 4x faster snare roll
      for (var i = 0; i < 125; i++, t += 20.0) {
        final prog = i / 125.0;
        res = sc.process(
          nowMs: t,
          rawRms: 0.38,
          subBass: 0.05,
          midBandEnergy: (i % 5 == 0) ? 0.55 : 0.10,
          highEnergy: 0.70,
          spectralCentroid: 0.30 + 0.55 * prog,
          bpm: 128.0,
          tensionMemory: 0.85,
          beatsToBoundary: 1.0,
          phraseConfidence: 0.85,
          breathElapsedSec: 0.0,
        );
      }

      expect(res.snareRollRatio, greaterThanOrEqualTo(1.5));
      expect(res.tensionRaw, greaterThan(0.60));
    });

    test('2. Pre-drop breath (1.0 s sub-cut after high T_mem) yields S_predrop > 0.55 > S_outro', () {
      final sc = StructureClassifier()..applyRemoteConfig({'stc_enabled': 1});
      var t = 0.0;
      StructureFeatures res = StructureFeatures.neutral;

      // Seed strong sub-bass + riser centroid
      for (var i = 0; i < 100; i++, t += 20.0) {
        res = sc.process(
          nowMs: t,
          rawRms: 0.40,
          subBass: 0.55,
          midBandEnergy: 0.20,
          highEnergy: 0.50,
          spectralCentroid: 0.40 + 0.35 * (i / 100.0),
          bpm: 128.0,
          tensionMemory: 0.90,
          beatsToBoundary: 0.8,
          phraseConfidence: 0.90,
          breathElapsedSec: 0.0,
        );
      }

      // Sharp sub-bass cut for 0.6 s at phrase boundary
      for (var i = 0; i < 30; i++, t += 20.0) {
        res = sc.process(
          nowMs: t,
          rawRms: 0.12,
          subBass: 0.02,
          midBandEnergy: 0.10,
          highEnergy: 0.30,
          spectralCentroid: 0.78,
          bpm: 128.0,
          tensionMemory: 0.90,
          beatsToBoundary: 0.5,
          phraseConfidence: 0.90,
          breathElapsedSec: i * 0.02,
        );
      }

      expect(res.preDropScore, greaterThan(0.55));
      expect(res.preDropScore, greaterThan(res.outroScore));
    });

    test('3. Extended silence breath (> 6 s) decays S_predrop cleanly', () {
      final sc = StructureClassifier()..applyRemoteConfig({'stc_enabled': 1});
      final res = sc.process(
        nowMs: 10000.0,
        rawRms: 0.05,
        subBass: 0.01,
        midBandEnergy: 0.05,
        highEnergy: 0.05,
        spectralCentroid: 0.50,
        bpm: 128.0,
        tensionMemory: 0.85,
        beatsToBoundary: 1.0,
        phraseConfidence: 0.80,
        breathElapsedSec: 7.0,
      );
      expect(res.preDropScore, lessThan(0.25));
    });

    test('4. Song outro / fade-out + ritardando yields S_outro > 0.62 and S_predrop < 0.30', () {
      final sc = StructureClassifier()..applyRemoteConfig({'stc_enabled': 1});
      var t = 0.0;
      StructureFeatures res = StructureFeatures.neutral;

      // 4 s gradual fade-out: falling RMS, falling centroid, slowing BPM (120 -> 108), low T_mem
      for (var i = 0; i < 200; i++, t += 20.0) {
        final p = i / 200.0;
        res = sc.process(
          nowMs: t,
          rawRms: 0.45 * (1.0 - 0.88 * p),
          subBass: 0.20 * (1.0 - 0.50 * p),
          midBandEnergy: 0.15,
          highEnergy: 0.10,
          spectralCentroid: 0.65 - 0.35 * p,
          bpm: 120.0 - 12.0 * p,
          tensionMemory: 0.05,
          beatsToBoundary: 3.5,
          phraseConfidence: 0.10,
          breathElapsedSec: 0.0,
        );
      }

      expect(res.outroScore, greaterThan(0.62));
      expect(res.preDropScore, lessThan(0.30));
    });

    test('5. Steady groove triggers neither PreDropBreath nor Outro', () {
      final sc = StructureClassifier()..applyRemoteConfig({'stc_enabled': 1});
      var t = 0.0;
      StructureFeatures res = StructureFeatures.neutral;

      for (var i = 0; i < 150; i++, t += 20.0) {
        res = sc.process(
          nowMs: t,
          rawRms: 0.35,
          subBass: 0.45,
          midBandEnergy: 0.25,
          highEnergy: 0.25,
          spectralCentroid: 0.45,
          bpm: 124.0,
          tensionMemory: 0.15,
          beatsToBoundary: 3.0,
          phraseConfidence: 0.50,
          breathElapsedSec: 0.0,
        );
      }

      expect(res.preDropScore, lessThan(0.40));
      expect(res.outroScore, lessThan(0.45));
    });
  });
}
