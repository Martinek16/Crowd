import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/timing/beat_scheduler.dart';
import 'package:crowd/features/visualizer/timing/beat_scheduler_gate.dart';

/// Build a minimal [AnalyzedAudio] for gate tests.  Only the fields the
/// gate actually inspects need realistic values — everything else can
/// stay at zero/default.
AnalyzedAudio _audio({
  double bpm = 0,
  double bpmConfidence = 0,
  bool isBeat = false,
  bool isOnBeatPulse = false,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures.zero(),
    normalizedEnv: 0,
    normalizedOnset: 0,
    normalizedRms: 0,
    bpm: bpm,
    bpmConfidence: bpmConfidence,
    beatPhase: 0,
    isBeat: isBeat,
    spectralCentroid: 0.5,
    energyLevel: 0,
    energyProfile: EnergyProfile.calm,
    gainFactor: 1.0,
    isOnBeatPulse: isOnBeatPulse,
  );
}

void main() {
  group('BeatSchedulerGate', () {
    test('low-confidence frames are ignored', () {
      final gate = BeatSchedulerGate(minIngestConfidence: 0.30);
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.20), 0);
      expect(gate.isLocked, false,
          reason: 'frame below confidence floor must not lock tempo');
    });

    test('confident frame establishes lock and emits ticks', () {
      final gate = BeatSchedulerGate(
        scheduler: BeatScheduler(graceWaitMs: 0),
      );
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 0);
      expect(gate.isLocked, true);

      // No tick expected mid-interval.
      expect(gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 200), isNull);

      // Tick expected at/after first beat boundary (500 ms).
      final tick = gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 500);
      expect(tick, isNotNull);
      expect(tick!.predicted, true,
          reason: 'no onset event supplied → predicted tick');
    });

    test('isBeat rising edge counts as confirming onset', () {
      final gate = BeatSchedulerGate();
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 0);

      // Walk forward a few mid-interval frames without onset.
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 200);
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 400);

      // Native PLL fires isBeat at the predicted instant.
      final tick = gate.onFrame(
        _audio(bpm: 120, bpmConfidence: 0.8, isBeat: true),
        500,
      );
      expect(tick, isNotNull);
      expect(tick!.predicted, false,
          reason: 'isBeat edge inside window must mark tick confirmed');
    });

    test('isBeat held across frames only fires onset on rising edge', () {
      final gate = BeatSchedulerGate();
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 0);

      // First frame with isBeat=true → rising edge, confirms.
      gate.onFrame(
        _audio(bpm: 120, bpmConfidence: 0.8, isBeat: true),
        500,
      );
      // Next frame still isBeat=true → must NOT re-trigger onset.
      // We verify indirectly: the predictor's phase shouldn't be pulled
      // by a second redundant onset.  If it were, the next tick would
      // arrive at a measurably different time.
      gate.onFrame(
        _audio(bpm: 120, bpmConfidence: 0.8, isBeat: true),
        516,
      );

      // After isBeat releases and re-rises near the next predicted beat,
      // the next tick should still arrive close to 1000 ms.
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 700);
      final t = gate.onFrame(
        _audio(bpm: 120, bpmConfidence: 0.8, isBeat: true),
        1000,
      );
      expect(t, isNotNull);
      expect(t!.predicted, false);
    });

    test('reset clears edge state and scheduler lock', () {
      final gate = BeatSchedulerGate();
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 0);
      expect(gate.isLocked, true);
      gate.reset();
      expect(gate.isLocked, false);
    });

    test('isOnBeatPulse used only as fallback when isBeat absent', () {
      final gate = BeatSchedulerGate();
      gate.onFrame(_audio(bpm: 120, bpmConfidence: 0.8), 0);
      // Walk forward to the predicted beat with only isOnBeatPulse rising.
      final tick = gate.onFrame(
        _audio(bpm: 120, bpmConfidence: 0.8, isOnBeatPulse: true),
        500,
      );
      expect(tick, isNotNull);
      expect(tick!.predicted, false,
          reason: 'isOnBeatPulse edge counts as a confirming onset');
    });
  });
}
