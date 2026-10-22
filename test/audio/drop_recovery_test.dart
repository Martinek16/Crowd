import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/drop_recovery.dart';

void main() {
  group('DropRecoveryController', () {
    late DropRecoveryController controller;

    setUp(() {
      controller = DropRecoveryController();
    });

    test('default state is dark-launched (disabled)', () {
      expect(controller.enabled, isFalse);
      expect(controller.calmMsThreshold, 1200.0);
      expect(controller.subThresh, 0.45);
      expect(controller.rmsThresh, 0.35);
      expect(controller.refractoryMs, 2000.0);
      expect(controller.accumulatedCalmMs, 0.0);
    });

    test('dark launch: never triggers when disabled', () {
      // Feed 2 seconds of calm
      double time = 1000.0;
      for (int i = 0; i < 100; i++) {
        controller.process(subBass: 0.05, rms: 0.10, isCalmOrBreakdown: true, nowMs: time);
        time += 20.0;
      }

      // Massive drop surge
      final result = controller.process(subBass: 0.85, rms: 0.80, isCalmOrBreakdown: false, nowMs: time);
      expect(result.triggered, isFalse, reason: 'Disabled controller must never trigger');
    });

    test('applyRemoteConfig clamps all parameters safely', () {
      controller.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_calm_ms': 100.0, // below min 500 -> clamps to 500
        'drop_sub_thresh': 0.05, // below min 0.20 -> clamps to 0.20
        'drop_rms_thresh': 1.5,  // above max 0.80 -> clamps to 0.80
        'drop_refractory_ms': 10000.0, // above max 5000 -> clamps to 5000
      });

      expect(controller.enabled, isTrue);
      expect(controller.calmMsThreshold, 500.0);
      expect(controller.subThresh, 0.20);
      expect(controller.rmsThresh, 0.80);
      expect(controller.refractoryMs, 5000.0);
    });

    test('triggers snap on drop after calm duration', () {
      controller.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_calm_ms': 1000.0,
        'drop_sub_thresh': 0.45,
        'drop_rms_thresh': 0.35,
      });

      double time = 1000.0;
      // 1.2s of calm breakdown
      for (int i = 0; i < 60; i++) {
        final res = controller.process(
          subBass: 0.05,
          rms: 0.10,
          isCalmOrBreakdown: true,
          nowMs: time,
        );
        expect(res.triggered, isFalse);
        time += 20.0;
      }

      expect(controller.accumulatedCalmMs, greaterThanOrEqualTo(1000.0));

      // Drop hits: subBass jumps from 0.05 to 0.80 (+0.75), rms jumps from 0.10 to 0.70 (+0.60)
      final dropRes = controller.process(
        subBass: 0.80,
        rms: 0.70,
        isCalmOrBreakdown: false,
        nowMs: time,
      );

      expect(dropRes.triggered, isTrue, reason: 'Must trigger on massive drop surge after calm');
      expect(dropRes.snapTimestampMs, time);
      expect(dropRes.subBassDelta, closeTo(0.75, 1e-4));
      expect(dropRes.rmsDelta, closeTo(0.60, 1e-4));
    });

    test('does not trigger on continuous kicks without calm history', () {
      controller.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_calm_ms': 1200.0,
      });

      double time = 1000.0;
      // Continuous 128 BPM kicks (beat every ~468 ms)
      for (int beat = 0; beat < 5; beat++) {
        // Kick hit
        final res = controller.process(subBass: 0.8, rms: 0.7, isCalmOrBreakdown: false, nowMs: time);
        expect(res.triggered, isFalse, reason: 'No trigger without preceding calm duration');
        time += 100.0;

        // Kick tail
        controller.process(subBass: 0.2, rms: 0.3, isCalmOrBreakdown: false, nowMs: time);
        time += 368.0;
      }
    });

    test('refractory period locks out multi-triggers', () {
      controller.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_calm_ms': 500.0,
        'drop_refractory_ms': 2000.0,
      });

      double time = 1000.0;
      // Calm
      for (int i = 0; i < 35; i++) {
        controller.process(subBass: 0.05, rms: 0.10, isCalmOrBreakdown: true, nowMs: time);
        time += 20.0;
      }

      // First drop hit: triggers
      var res = controller.process(subBass: 0.80, rms: 0.70, isCalmOrBreakdown: false, nowMs: time);
      expect(res.triggered, isTrue);

      // Immediately simulate another huge spike 300ms later
      time += 300.0;
      res = controller.process(subBass: 0.05, rms: 0.10, isCalmOrBreakdown: false, nowMs: time);
      time += 20.0;
      res = controller.process(subBass: 0.85, rms: 0.75, isCalmOrBreakdown: false, nowMs: time);
      expect(res.triggered, isFalse, reason: 'Refractory period (2000ms) must block trigger at +320ms');

      // Now advance time past refractory (2100ms later) and rebuild calm
      time += 2100.0;
      for (int i = 0; i < 35; i++) {
        controller.process(subBass: 0.05, rms: 0.10, isCalmOrBreakdown: true, nowMs: time);
        time += 20.0;
      }

      res = controller.process(subBass: 0.80, rms: 0.70, isCalmOrBreakdown: false, nowMs: time);
      expect(res.triggered, isTrue, reason: 'Must trigger after refractory period expires');
    });

    test('reset clears accumulated calm and state deterministically', () {
      controller.applyRemoteConfig({'drop_rec_enabled': 1});

      double time = 1000.0;
      for (int i = 0; i < 30; i++) {
        controller.process(subBass: 0.05, rms: 0.10, isCalmOrBreakdown: true, nowMs: time);
        time += 20.0;
      }
      expect(controller.accumulatedCalmMs, greaterThan(0.0));

      controller.reset();
      expect(controller.accumulatedCalmMs, 0.0);
    });

    test('AudioAnalyzer drop recovery snaps effectivePhase to 0.0 and fires effectiveIsBeat', () {
      final analyzer = AudioAnalyzer();
      analyzer.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_calm_ms': 1000.0,
        'drop_sub_thresh': 0.45,
        'drop_rms_thresh': 0.35,
      });

      // Feed 1200ms of quiet breakdown
      int t = 1000;
      for (int i = 0; i < 60; i++) {
        analyzer.analyze(AudioFeatures(
          rms: 0.05,
          peak: 0.10,
          env: 0.05,
          onset: 0.01,
          bands: [0.02, 0.02, 0.01, 0.01, 0.01, 0.01],
          timestamp: t,
        ));
        t += 20;
      }

      // Drop frame hits
      final dropFrame = analyzer.analyze(AudioFeatures(
        rms: 0.70,
        peak: 0.90,
        env: 0.75,
        onset: 0.85,
        bands: [0.80, 0.50, 0.30, 0.20, 0.10, 0.10],
        timestamp: t,
      ));

      expect(dropFrame.beatPhase, 0.0, reason: 'Drop hit must snap beatPhase to 0.0');
      expect(dropFrame.isBeat, isTrue, reason: 'Drop hit must trigger isBeat on impact frame');
      expect(dropFrame.isDropEdge, isTrue, reason: 'Drop hit must set isDropEdge = true');
    });

    test('drop_band_combo allows drop detection when band[0] is attenuated (mobile phone microphone)', () {
      final analyzer = AudioAnalyzer();
      analyzer.applyRemoteConfig({
        'drop_rec_enabled': 1,
        'drop_band_combo': 1,
        'drop_calm_ms': 800.0,
        'drop_sub_thresh': 0.45,
        'drop_rms_thresh': 0.35,
      });

      int t = 1000;
      // 1.2s calm breakdown with attenuated sub-bass (typical phone mic)
      for (int i = 0; i < 60; i++) {
        analyzer.analyze(AudioFeatures(
          rms: 0.04,
          peak: 0.08,
          env: 0.04,
          onset: 0.01,
          bands: [0.01, 0.03, 0.01, 0.01, 0.01, 0.01],
          timestamp: t,
        ));
        t += 20;
      }

      // Massive drop hits with low band 0 (0.05) but high band 1 kick (0.80)
      final dropFrame = analyzer.analyze(AudioFeatures(
        rms: 0.70,
        peak: 0.90,
        env: 0.75,
        onset: 0.85,
        bands: [0.05, 0.80, 0.30, 0.20, 0.10, 0.10],
        timestamp: t,
      ));

      expect(dropFrame.isDropEdge, isTrue,
          reason: 'drop_band_combo must catch mobile drop from kick in band 1');
      expect(dropFrame.beatPhase, 0.0);
    });
  });
}
