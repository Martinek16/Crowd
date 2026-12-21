import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/harmonic_change_gate.dart';

void main() {
  group('HarmonicChangeGate (HCDF + Chroma Entropy)', () {
    test('Fires on clear chord change and enforces hysteresis + beat-adaptive hold', () {
      final gate = HarmonicChangeGate();
      expect(gate.enabled, isTrue);

      // Warm up 12 s baseline with steady chord (low flux = 0.08, low entropy = 0.35).
      var t = 0.0;
      for (var i = 0; i < 40; i++, t += 100.0) {
        final fired = gate.process(
          nowMs: t,
          harmonicFlux: 0.08,
          chromaEntropy: 0.35,
          pulseConfidence: 0.20,
          beatPeriodSec: 0.6,
        );
        expect(fired, isFalse);
      }

      // Chord change spike (xi = 0.55 > max(0.28, mu + 1.8*sigma)) -> MUST fire.
      final chordFire = gate.process(
        nowMs: t,
        harmonicFlux: 0.55,
        chromaEntropy: 0.40,
        pulseConfidence: 0.20,
        beatPeriodSec: 0.6,
      );
      expect(chordFire, isTrue);
      expect(gate.armed, isFalse);

      // Still high next frame -> must NOT double-fire.
      expect(
        gate.process(
          nowMs: t + 100.0,
          harmonicFlux: 0.50,
          chromaEntropy: 0.40,
          pulseConfidence: 0.20,
          beatPeriodSec: 0.6,
        ),
        isFalse,
      );

      // Drop below re-arm threshold -> re-arms, but blocked during 2.2 s beatless hold.
      expect(
        gate.process(
          nowMs: t + 500.0,
          harmonicFlux: 0.05,
          chromaEntropy: 0.35,
          pulseConfidence: 0.20,
          beatPeriodSec: 0.6,
        ),
        isFalse,
      );
      expect(gate.armed, isTrue);
      expect(
        gate.process(
          nowMs: t + 1000.0,
          harmonicFlux: 0.60,
          chromaEntropy: 0.35,
          pulseConfidence: 0.20,
          beatPeriodSec: 0.6,
        ),
        isFalse,
      );

      // After 2.3 s (> 2.2 s hold), next chord change fires cleanly.
      expect(
        gate.process(
          nowMs: t + 2300.0,
          harmonicFlux: 0.60,
          chromaEntropy: 0.35,
          pulseConfidence: 0.20,
          beatPeriodSec: 0.6,
        ),
        isTrue,
      );
    });

    test('Speech / applause entropy gate (H_chroma > 0.88) strictly locks trigger', () {
      final gate = HarmonicChangeGate();
      var t = 0.0;
      for (var i = 0; i < 30; i++, t += 100.0) {
        gate.process(
          nowMs: t,
          harmonicFlux: 0.05,
          chromaEntropy: 0.40,
          pulseConfidence: 0.10,
          beatPeriodSec: 0.5,
        );
      }

      // Huge flux during applause/speech (chromaEntropy = 0.94 > 0.88) -> BLOCKED!
      final blocked = gate.process(
        nowMs: t + 100.0,
        harmonicFlux: 1.20,
        chromaEntropy: 0.94,
        pulseConfidence: 0.10,
        beatPeriodSec: 0.5,
      );
      expect(blocked, isFalse);
    });
  });
}
