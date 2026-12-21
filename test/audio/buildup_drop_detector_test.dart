import 'package:crowd/audio/buildup_drop_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BuildupDropDetector', () {
    test('dark launch: inactive by default even on massive buildup + drop', () {
      final d = BuildupDropDetector();
      expect(d.enabled, isFalse);
      for (int i = 0; i < 200; i++) {
        final r = d.process(
          nowMs: i * 20.0,
          rawRms: i < 100 ? 0.05 : 0.60,
          subBass: i < 100 ? 0.05 : 0.80,
          highEnergy: 0.50,
          spectralCentroid: 0.60,
        );
        expect(r.dropEdge, isFalse);
        expect(r.state, BddState.steady);
      }
    });

    test('steady verse with normal kicks produces zero false buildups or drops', () {
      final d = BuildupDropDetector()..applyRemoteConfig({'bdd_enabled': 1});
      var t = 0.0;
      for (int i = 0; i < 500; i++) {
        t += 20.0;
        final isKick = i % 24 == 0;
        final r = d.process(
          nowMs: t,
          rawRms: isKick ? 0.24 : 0.16,
          subBass: isKick ? 0.48 : 0.28,
          highEnergy: 0.22,
          spectralCentroid: 0.35,
        );
        expect(r.dropEdge, isFalse, reason: 'false drop at frame $i');
        expect(r.state, BddState.steady, reason: 'false buildup at frame $i');
      }
    });

    test('buildup -> pre-drop breath (1 s) -> zero-lag drop fires on frame 1-2', () {
      final d = BuildupDropDetector()..applyRemoteConfig({'bdd_enabled': 1});
      var t = 0.0;

      // 1. Seed 4 s of steady groove.
      for (int i = 0; i < 200; i++) {
        t += 20.0;
        d.process(
          nowMs: t,
          rawRms: 0.20,
          subBass: 0.40,
          highEnergy: 0.20,
          spectralCentroid: 0.30,
        );
      }
      expect(d.state, BddState.steady);

      // 2. 2.4 s buildup: sub-bass stripped, highs + centroid rising.
      for (int i = 0; i < 120; i++) {
        t += 20.0;
        d.process(
          nowMs: t,
          rawRms: 0.22,
          subBass: 0.08,
          highEnergy: 0.45,
          spectralCentroid: 0.65,
        );
      }
      expect(d.state, BddState.buildup);
      expect(d.isArmed, isTrue);

      // 3. 1.0 s pre-drop breath / micro-silence: MUST stay armed!
      late BddResult breathRes;
      for (int i = 0; i < 50; i++) {
        t += 20.0;
        breathRes = d.process(
          nowMs: t,
          rawRms: 0.03,
          subBass: 0.02,
          highEnergy: 0.05,
          spectralCentroid: 0.25,
        );
        expect(breathRes.dropEdge, isFalse);
      }
      expect(d.state, BddState.preDropBreath);
      expect(breathRes.isPreDropBreath, isTrue);
      expect(d.isArmed, isTrue);

      // 4. Drop hits with a realistic 2-frame (40 ms) attack ramp!
      t += 20.0;
      final r1 = d.process(
        nowMs: t,
        rawRms: 0.14,
        subBass: 0.20,
        highEnergy: 0.25,
        spectralCentroid: 0.35,
      );
      t += 20.0;
      final r2 = d.process(
        nowMs: t,
        rawRms: 0.32,
        subBass: 0.55,
        highEnergy: 0.35,
        spectralCentroid: 0.40,
      );
      expect(r1.dropEdge || r2.dropEdge, isTrue,
          reason: 'drop must fire within 2 frames (<= 40 ms) of impact');
      expect(d.state, BddState.drop);

      // 5. Refractory lockout: subsequent heavy beats do NOT re-trigger.
      for (int i = 0; i < 60; i++) {
        t += 20.0;
        final r = d.process(
          nowMs: t,
          rawRms: 0.35,
          subBass: 0.65,
          highEnergy: 0.35,
          spectralCentroid: 0.40,
        );
        expect(r.dropEdge, isFalse);
      }
    });

    test('long silence (> breathHoldMs) disarms back to steady', () {
      final d = BuildupDropDetector()
        ..applyRemoteConfig({'bdd_enabled': 1, 'bdd_breath_hold_ms': 1000});
      var t = 0.0;
      for (int i = 0; i < 100; i++) {
        t += 20.0;
        d.process(
            nowMs: t,
            rawRms: 0.20,
            subBass: 0.40,
            highEnergy: 0.20,
            spectralCentroid: 0.30);
      }
      for (int i = 0; i < 120; i++) {
        t += 20.0;
        d.process(
            nowMs: t,
            rawRms: 0.22,
            subBass: 0.06,
            highEnergy: 0.48,
            spectralCentroid: 0.68);
      }
      expect(d.state, BddState.buildup);

      // 1.4 s silence (> 1000 ms hold) -> disarms to steady.
      for (int i = 0; i < 70; i++) {
        t += 20.0;
        d.process(
            nowMs: t,
            rawRms: 0.01,
            subBass: 0.01,
            highEnergy: 0.01,
            spectralCentroid: 0.10);
      }
      expect(d.state, BddState.steady);
      expect(d.isArmed, isFalse);
    });

    test('rejects NaN/Inf inputs safely and reset() clears state', () {
      final d = BuildupDropDetector()..applyRemoteConfig({'bdd_enabled': 1});
      expect(
        d.process(
          nowMs: double.nan,
          rawRms: 0.2,
          subBass: 0.3,
          highEnergy: 0.2,
          spectralCentroid: 0.4,
        ).dropEdge,
        isFalse,
      );
      d.reset();
      expect(d.state, BddState.steady);
      expect(d.isArmed, isFalse);
    });
  });
}
