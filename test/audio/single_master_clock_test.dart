import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/single_master_clock.dart';

void main() {
  group('SingleMasterClock', () {
    test('OOSM Kalman fusion converges quickly on 240 ms delayed BeatML measurements', () {
      final clk = SingleMasterClock();
      clk.applyRemoteConfig({'smc_enabled': 1});
      expect(clk.enabled, isTrue);

      // True ground-truth tempo: 128 BPM (beat period = 468.75 ms).
      const trueBpm = 128.0;
      const periodMs = 60000.0 / trueBpm;
      const bmlDelayMs = 240.0;

      // Simulate 16 ms frames for 6 seconds, injecting BeatML every 240 ms.
      var lastBmlMs = -1000.0;
      for (var t = 0.0; t <= 6000.0; t += 16.0) {
        clk.stepTo(t);
        if (t - lastBmlMs >= 240.0) {
          lastBmlMs = t;
          // Most recent beat before (t - bmlDelayMs)
          final obsTime = t - bmlDelayMs;
          if (obsTime >= 0) {
            final lastBeat = (obsTime / periodMs).floor() * periodMs;
            final ageMs = t - lastBeat;
            clk.fuseBmlMeasurement(
              bpm: trueBpm,
              beatAgeMs: ageMs,
              confidence: 0.92,
              nowMs: t,
              frameDelaySec: 0.020,
            );
          }
        }
      }

      expect(clk.initialized, isTrue);
      expect(clk.bpm, closeTo(trueBpm, 0.8));
      expect(clk.isLocked(6000.0), isTrue);
      expect(clk.phaseVariance, lessThan(0.02));
    });

    test('Adaptive covariance inflation recovers from sudden DJ tempo jump (120 -> 144 BPM)', () {
      final clk = SingleMasterClock();
      clk.applyRemoteConfig({'smc_enabled': 1});

      // Lock solidly at 120 BPM for 4 seconds.
      for (var t = 0.0; t <= 4000.0; t += 20.0) {
        clk.stepTo(t);
        if (t % 240.0 == 0) {
          clk.fuseBmlMeasurement(
            bpm: 120.0,
            beatAgeMs: t % 500.0,
            confidence: 0.95,
            nowMs: t,
            frameDelaySec: 0.0,
          );
        }
      }
      expect(clk.bpm, closeTo(120.0, 1.0));
      final inflBefore = clk.inflationCount;

      // Sudden jump to 144 BPM (416.67 ms period).
      const newPeriod = 60000.0 / 144.0;
      for (var t = 4020.0; t <= 6500.0; t += 20.0) {
        clk.stepTo(t);
        if (t % 240.0 == 0) {
          clk.fuseBmlMeasurement(
            bpm: 144.0,
            beatAgeMs: (t - 4000.0) % newPeriod,
            confidence: 0.92,
            nowMs: t,
            frameDelaySec: 0.0,
          );
        }
      }

      expect(clk.inflationCount, greaterThan(inflBefore));
      expect(clk.bpm, closeTo(144.0, 2.0));
    });

    test('Gated DSP kick fusion accepts on-beat kicks and rejects off-beat syncopation', () {
      final clk = SingleMasterClock();
      clk.applyRemoteConfig({'smc_enabled': 1});
      clk.fuseBmlMeasurement(
        bpm: 120.0,
        beatAgeMs: 0.0,
        confidence: 0.9,
        nowMs: 1000.0,
        frameDelaySec: 0.0,
      );

      // Advance by 0.30 beats (off-beat syncopation) -> MUST reject.
      clk.predict(0.15, nowMs: 1150.0);
      final rejected = clk.fuseDspKickOnset(kickStrength: 0.9, nowMs: 1150.0);
      expect(rejected, isFalse);

      // Advance to 0.92 beats (within ±0.18 beats) in two realistic steps -> MUST accept.
      clk.predict(0.155, nowMs: 1305.0);
      clk.predict(0.155, nowMs: 1460.0);
      final accepted = clk.fuseDspKickOnset(kickStrength: 0.85, nowMs: 1460.0);
      expect(accepted, isTrue);

      // Weak kick (< 0.45) -> MUST reject.
      final weak = clk.fuseDspKickOnset(kickStrength: 0.30, nowMs: 1465.0);
      expect(weak, isFalse);
    });

    test('Torch phase leads screen phase by torchHalLatencySec and Huber-EMA stays bounded', () {
      final clk = SingleMasterClock();
      clk.applyRemoteConfig({'smc_enabled': 1});
      clk.fuseBmlMeasurement(
        bpm: 120.0,
        beatAgeMs: 0.0,
        confidence: 0.9,
        nowMs: 0.0,
        frameDelaySec: 0.0,
      );

      // Feed 20 Android HAL latency samples at 110 ms.
      for (var i = 0; i < 20; i++) {
        clk.updateTorchLatency(110.0);
      }
      expect(clk.torchHalLatencySec, greaterThan(0.08));
      expect(clk.torchHalLatencySec, lessThanOrEqualTo(0.18));

      // Verify torchPhase is ahead of screenPhase by omega * torchHalLatencySec.
      expect(
        clk.torchPhase - clk.screenPhase,
        closeTo(clk.omega * clk.torchHalLatencySec, 1e-6),
      );

      // Extreme outlier (+500 ms) must be clipped by Huber-EMA & clamped <= 110 ms.
      for (var i = 0; i < 40; i++) {
        clk.updateScreenLatency(500.0);
      }
      expect(clk.screenLeadSec, closeTo(0.110, 1e-6));

      // Half-time stride recommended above 168 BPM.
      clk.reset();
      clk.fuseBmlMeasurement(
        bpm: 175.0,
        beatAgeMs: 0.0,
        confidence: 0.9,
        nowMs: 100.0,
      );
      expect(clk.recommendedStride, equals(2));
    });
  });
}
