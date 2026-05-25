import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/timing/beat_phase_predictor.dart';

void main() {
  group('BeatPhasePredictor', () {
    test('not anchored until anchor() called', () {
      final p = BeatPhasePredictor();
      expect(p.hasAnchor, false);
      expect(p.nextBeatAtMs(), 0);
    });

    test('first next-beat is one interval after anchor', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120); // 500 ms interval
      expect(p.nextBeatAtMs(), 500);
    });

    test('advanceIndex shifts next-beat forward by one interval', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      p.advanceIndex();
      expect(p.nextBeatAtMs(), 1000);
      p.advanceIndex();
      expect(p.nextBeatAtMs(), 1500);
    });

    test('isBeatDue triggers exactly at predicted instant', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      expect(p.isBeatDue(499), false);
      expect(p.isBeatDue(500), true);
    });

    test('phaseError finite inside window, infinite outside', () {
      final p = BeatPhasePredictor(windowFraction: 0.15);
      p.anchor(nowMs: 0, bpm: 120); // window = 75 ms

      expect(p.phaseError(530), 30);
      expect(p.phaseError(620).isFinite, false);
    });

    test('correctWithOnset pulls phase but clamps to maxCorrectionMs', () {
      final p = BeatPhasePredictor(maxCorrectionMs: 20);
      p.anchor(nowMs: 0, bpm: 120);
      final applied = p.correctWithOnset(550); // 50 ms late, clamped to 20
      expect(applied, 20);
      expect(p.nextBeatAtMs(), 520);
    });

    test('off-beat onset does NOT pull phase', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      final applied = p.correctWithOnset(700); // far outside window
      expect(applied, 0);
      expect(p.nextBeatAtMs(), 500);
    });

    test('updateBpm changes interval without breaking anchor', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      p.updateBpm(125); // 480 ms interval
      expect(p.nextBeatAtMs(), 480);
    });

    test('advancePastNow catches up after a long stall', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      // Three beats pass without any poll
      p.advancePastNow(1600);
      // Next-emit boundary should be just past 1600
      expect(p.nextBeatAtMs(), greaterThan(1600));
      expect(p.nextBeatAtMs(), lessThanOrEqualTo(2000));
    });

    test('reset clears anchor', () {
      final p = BeatPhasePredictor();
      p.anchor(nowMs: 0, bpm: 120);
      p.reset();
      expect(p.hasAnchor, false);
    });
  });
}
