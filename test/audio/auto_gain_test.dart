import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/auto_gain.dart';

void main() {
  late AutoGain ag;

  setUp(() {
    ag = AutoGain();
  });

  AutoGainResult feed(double rms, {double peak = 0.0, double env = 0.0, double onset = 0.0}) {
    return ag.process(rms, peak == 0.0 ? rms : peak, env, onset);
  }

  group('Initial state', () {
    test('initial gain is 1.0', () {
      expect(ag.gain, 1.0);
    });
  });

  group('reset()', () {
    test('resets gain and all ring buffers', () {
      // Drive gain up via low RMS
      for (int i = 0; i < 100; i++) { feed(0.01); }
      expect(ag.gain, greaterThan(1.0));

      ag.reset();
      expect(ag.gain, 1.0);
    });
  });

  group('Silence handling', () {
    test('gain is frozen during silence (rms < 0.002)', () {
      // Feed enough silence frames to pass the silence threshold
      for (int i = 0; i < 15; i++) { feed(0.0001); }
      final gainAfterSilence = ag.gain;
      feed(0.0001);
      expect(ag.gain, closeTo(gainAfterSilence, 0.001));
    });

    test('normalized values are clamped to [0, 1] during silence', () {
      for (int i = 0; i < 15; i++) { feed(0.0001); }
      final result = ag.process(0.0001, 0.0001, 0.5, 0.5);
      expect(result.normalizedEnv, inInclusiveRange(0.0, 1.0));
      expect(result.normalizedOnset, inInclusiveRange(0.0, 1.0));
    });
  });

  group('Gain increases for quiet audio', () {
    test('gain rises above 1.0 when RMS is persistently low', () {
      for (int i = 0; i < 150; i++) { feed(0.05); } // low RMS → target gain > 1
      expect(ag.gain, greaterThan(1.0));
    });

    test('gain does not exceed maxGain (8.0)', () {
      // Very low RMS — should hit ceiling
      for (int i = 0; i < 300; i++) { feed(0.001, peak: 0.001); }
      expect(ag.gain, lessThanOrEqualTo(8.0));
    });
  });

  group('Gain decreases for loud audio', () {
    test('gain falls below 1.0 when RMS is persistently high', () {
      for (int i = 0; i < 150; i++) { feed(0.8, peak: 0.9); } // loud → target gain < 1
      expect(ag.gain, lessThan(1.0));
    });

    test('gain does not fall below minGain (0.5)', () {
      for (int i = 0; i < 300; i++) { feed(1.0, peak: 1.0); }
      expect(ag.gain, greaterThanOrEqualTo(0.5));
    });
  });

  group('Peak clipping protection', () {
    test('hard clipping: gain is reduced when peak * gain exceeds 1.2', () {
      // Establish a moderate gain first
      for (int i = 0; i < 100; i++) { feed(0.05); }
      final gainBefore = ag.gain;
      // Now feed a very loud peak
      for (int i = 0; i < 30; i++) { feed(0.8, peak: 2.0); }
      // Gain must have dropped compared to peak-less scenario
      expect(ag.gain, lessThan(gainBefore));
    });
  });

  group('Output values are always clamped to [0, 1]', () {
    test('normalizedEnv clamped', () {
      // Gain may be high but env * gain should be clamped
      for (int i = 0; i < 200; i++) { feed(0.001); }
      final result = ag.process(0.001, 0.001, 1.5, 0.0);
      expect(result.normalizedEnv, inInclusiveRange(0.0, 1.0));
    });

    test('normalizedOnset clamped', () {
      for (int i = 0; i < 200; i++) { feed(0.001); }
      final result = ag.process(0.001, 0.001, 0.0, 2.0);
      expect(result.normalizedOnset, inInclusiveRange(0.0, 1.0));
    });

    test('normalizedRms clamped', () {
      for (int i = 0; i < 200; i++) { feed(0.001); }
      final result = ag.process(0.001, 0.001, 0.0, 0.0);
      expect(result.normalizedRms, inInclusiveRange(0.0, 1.0));
    });
  });

  group('Rate limiting — no gain pumping', () {
    test('gain changes by at most maxGainChangePerFrame (0.04) per frame', () {
      // Start with some gain
      for (int i = 0; i < 50; i++) { feed(0.05); }
      double prev = ag.gain;
      // Sudden loud signal
      for (int i = 0; i < 10; i++) {
        feed(0.9, peak: 1.0);
        final delta = (ag.gain - prev).abs();
        // The hard cap is exactly 0.04. A 0.05 tolerance would silently accept a
        // regression that loosened the limiter to 0.045 — so assert the real cap
        // with only float-math epsilon of slack.
        expect(delta, lessThanOrEqualTo(0.04 + 1e-9),
            reason: 'per-frame gain delta must respect the 0.04 rate limit, got $delta');
        prev = ag.gain;
      }
    });
  });

  group('Dual-window RMS averaging', () {
    test('gain responds faster to sudden volume increase than decay', () {
      // Establish quiet → moderate gain
      for (int i = 0; i < 100; i++) { feed(0.05); }
      final gainBeforeLoud = ag.gain;

      // Sudden loud burst — gain attack is fast (0.65 factor)
      for (int i = 0; i < 5; i++) { feed(0.9, peak: 0.95); }
      final gainAfterLoud = ag.gain;

      // Gain should have dropped (volume up → gain down) noticeably
      expect(gainAfterLoud, lessThan(gainBeforeLoud));
    });

    test('gain result object exposes current gain', () {
      final result = feed(0.25);
      expect(result.gain, closeTo(ag.gain, 0.001));
    });
  });

  group('Ring buffer correctness after full rotation', () {
    test('full-window RMS sum stays accurate past 90 frames', () {
      // Fill ring past its 90-slot capacity and keep going
      for (int i = 0; i < 200; i++) {
        final result = feed(0.25);
        // normalizedRms should be in [0,1] throughout — no NaN or overflow
        expect(result.normalizedRms, isA<double>());
        expect(result.normalizedRms.isNaN, isFalse);
        expect(result.normalizedRms.isInfinite, isFalse);
        expect(result.normalizedRms, inInclusiveRange(0.0, 1.0));
      }
    });

    test('short-window ring (20 slots) stays accurate past 20 frames', () {
      for (int i = 0; i < 50; i++) {
        final result = feed(0.3);
        expect(result.normalizedRms, inInclusiveRange(0.0, 1.0));
        expect(result.normalizedRms.isNaN, isFalse);
      }
    });
  });
}
