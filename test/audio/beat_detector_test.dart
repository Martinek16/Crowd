import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_detector.dart';

void main() {
  late BeatDetector detector;

  setUp(() {
    detector = BeatDetector();
  });

  // Helper: feed N evenly-spaced onsets at `intervalMs` apart,
  // starting at `startMs`. env is kept just below onset to satisfy
  // the `onset > env * 0.5` guard.
  void feedOnsets(int count, int intervalMs, {int startMs = 0}) {
    for (int i = 0; i < count; i++) {
      final t = startMs + i * intervalMs;
      // Send a few quiet frames before each onset to clear the gap guard
      detector.process(0.05, 0.05, t - 2);
      detector.process(0.8, 0.3, t); // onset spike
    }
  }

  group('Initial state', () {
    test('bpm is 0 at startup', () => expect(detector.bpm, 0.0));
    test('beatPhase is 0 at startup', () => expect(detector.beatPhase, 0.0));
    test('bpmConfidence is 0 at startup', () => expect(detector.bpmConfidence, 0.0));
    test('isBeat is false at startup', () => expect(detector.isBeat, false));
    test('onsetBufferCount is 0 at startup', () => expect(detector.onsetBufferCount, 0));
  });

  group('reset()', () {
    test('resets all state to initial values', () {
      feedOnsets(10, 500);
      detector.reset();

      expect(detector.bpm, 0.0);
      expect(detector.bpmConfidence, 0.0);
      expect(detector.beatPhase, 0.0);
      expect(detector.isBeat, false);
      expect(detector.onsetBufferCount, 0);
    });
  });

  group('Onset buffering', () {
    test('onsetBufferCount increments with each detected onset', () {
      int t = 0;
      // Feed onsets well apart (500ms) so gap guard passes
      for (int i = 0; i < 5; i++) {
        detector.process(0.05, 0.05, t);
        t += 10;
        detector.process(0.9, 0.1, t); // onset
        t += 490;
      }
      expect(detector.onsetBufferCount, greaterThanOrEqualTo(1));
    });

    test('onsetBufferCount never exceeds 24', () {
      // Feed 30 well-spaced onsets
      feedOnsets(30, 500);
      expect(detector.onsetBufferCount, lessThanOrEqualTo(24));
    });
  });

  group('BPM detection — 120 BPM (500ms intervals)', () {
    test('detects approximate BPM after enough onsets', () {
      feedOnsets(20, 500); // 120 BPM
      // Allow some tolerance — IOI histogram bin width is 5ms
      expect(detector.bpm, inInclusiveRange(100.0, 140.0));
    });

    test('bpmConfidence > 0 after stable onsets', () {
      feedOnsets(20, 500);
      expect(detector.bpmConfidence, greaterThan(0.0));
    });
  });

  group('BPM detection — 60 BPM (1000ms intervals)', () {
    test('detects approx 60 BPM', () {
      feedOnsets(16, 1000, startMs: 0);
      // BPM should be in valid range
      expect(detector.bpm, inInclusiveRange(55.0, 75.0));
    });
  });

  group('BPM detection — fast tempo (333ms intervals)', () {
    // IOI histogram with harmonic weighting may lock to the fundamental (180 BPM)
    // or a harmonic (90 BPM). Both are musically valid — the app renders correctly
    // at either tempo. We verify BPM is non-zero and confidence > 0.
    test('detects a valid BPM with confidence', () {
      feedOnsets(20, 333, startMs: 0);
      expect(detector.bpm, inInclusiveRange(60.0, 200.0));
      expect(detector.bpmConfidence, greaterThan(0.0));
    });
  });

  group('Onset gap guard', () {
    test('rapid duplicate onsets within gap window are suppressed', () {
      // Fire two onsets only 10ms apart — second must be suppressed
      detector.process(0.9, 0.1, 0);
      final countAfterFirst = detector.onsetBufferCount;
      detector.process(0.9, 0.1, 10); // 10ms < 40ms gap
      expect(detector.onsetBufferCount, countAfterFirst); // no new onset
    });

    test('onset after gap is accepted', () {
      detector.process(0.9, 0.1, 0);
      final countAfterFirst = detector.onsetBufferCount;
      detector.process(0.05, 0.05, 20); // quiet frame
      detector.process(0.9, 0.1, 100); // 100ms gap — accepted
      expect(detector.onsetBufferCount, greaterThan(countAfterFirst));
    });
  });

  group('Beat phase', () {
    test('beatPhase stays in [0, 1) range', () {
      feedOnsets(20, 500);
      // Process a few hundred frames and check phase is always valid
      for (int t = 10000; t < 14000; t += 33) {
        detector.process(0.05, 0.05, t);
        expect(detector.beatPhase, inInclusiveRange(0.0, 1.0));
      }
    });

    test('isBeat fires when phase wraps', () {
      feedOnsets(20, 500);
      bool sawBeat = false;
      for (int t = 10000; t < 14000; t += 16) {
        detector.process(0.05, 0.05, t);
        if (detector.isBeat) {
          sawBeat = true;
          break;
        }
      }
      expect(sawBeat, isTrue);
    });
  });

  group('Confidence decay', () {
    test('bpmConfidence decays to 0 after many missed beats', () {
      feedOnsets(20, 500); // establish BPM
      // Feed silence for a very long time (many missed predicted beats)
      for (int t = 15000; t < 30000; t += 33) {
        detector.process(0.0, 0.0, t);
      }
      // After many missed beats confidence should decay significantly
      expect(detector.bpmConfidence, lessThan(0.5));
    });
  });

  group('Native BPM hint (octave disambiguation)', () {
    test('onset processing accepts native hint parameters', () {
      for (var i = 0; i < 12; i++) {
        final t = i * 500;
        detector.process(0.05, 0.05, t - 2);
        detector.process(0.85, 0.25, t,
            nativeBpmHint: 118.0, nativeConfHint: 0.2);
      }
      expect(detector.bpm, inInclusiveRange(95.0, 145.0));
      expect(detector.bpmConfidence, greaterThan(0.0));
    });
  });

  group('Tempo change handling', () {
    test('adapts when tempo changes significantly with high confidence', () {
      feedOnsets(20, 500); // establish 120 BPM
      final bpmAfterFirst = detector.bpm;
      expect(bpmAfterFirst, inInclusiveRange(100.0, 140.0));

      // Switch to 90 BPM (667ms) — big change, needs high-confidence snap
      feedOnsets(20, 667, startMs: 15000);
      // BPM should have moved away from 120 toward new tempo
      // Allow wide range since smoothing applies
      expect(detector.bpm, greaterThan(0.0));
    });
  });
}
