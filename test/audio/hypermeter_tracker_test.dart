import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/hypermeter_tracker.dart';

void main() {
  group('HypermeterTracker (4/8/16-bar phrase alignment)', () {
    test('Locks onto recurring 4-bar and 8-bar structural boundaries with high confidence', () {
      final hmt = HypermeterTracker()..applyRemoteConfig({'hmt_enabled': 1});
      expect(hmt.enabled, isTrue);

      var t = 0.0;
      var lastRes = (
        phraseProgress: 0.0,
        beatsToBoundary: 4.0,
        phraseConfidence: 0.0,
      );

      // Simulate 16 bars (2000 ms per bar at 120 BPM) where every 4th bar (0, 4, 8, 12)
      // has a strong section change (sub-bass + harmonic flux jump).
      for (var bar = 0; bar < 16; bar++) {
        final isPhraseStart = bar % 4 == 0;
        final isEightBarStart = bar % 8 == 0;
        final sub = isPhraseStart ? (isEightBarStart ? 0.90 : 0.70) : 0.25;
        final harm = isPhraseStart ? 0.60 : 0.05;
        final bands = List<double>.filled(6, isPhraseStart ? 0.75 : 0.25);

        for (var f = 0; f < 40; f++, t += 50.0) {
          lastRes = hmt.process(
            nowMs: t,
            isDownbeatEdge: f == 0,
            beatInBar: (f ~/ 10) % 4,
            beatPhase: (f % 10) / 10.0,
            subBass: sub,
            bands: bands,
            onset: isPhraseStart ? 0.80 : 0.20,
            harmonicFlux: harm,
          );
        }
      }

      expect(hmt.barIndex, equals(16));
      expect(lastRes.phraseConfidence, greaterThan(0.35));
      expect(lastRes.beatsToBoundary, greaterThanOrEqualTo(0.0));
      expect(lastRes.beatsToBoundary, lessThanOrEqualTo(16.0));
    });
  });
}
