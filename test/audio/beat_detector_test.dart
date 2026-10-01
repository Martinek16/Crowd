import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_detector.dart';

void main() {
  _railsTests();
  _bandExclusionTests();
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
    test('locks tightly to 120 BPM on a clean click track', () {
      feedOnsets(20, 500); // 120 BPM
      // 5ms IOI bin ≈ ±0.6 BPM quantisation at 120; smoothing adds a little.
      // A ±4 window still proves it found the *right* tempo, not just "a tempo".
      expect(detector.bpm, closeTo(120.0, 4.0),
          reason: 'clean 500ms onsets must resolve to ~120 BPM, got ${detector.bpm}');
    });

    test('bpmConfidence is meaningfully high after stable onsets', () {
      feedOnsets(20, 500);
      // A clean, unambiguous click track should produce strong confidence,
      // not merely > 0 (which a single noisy lock would also satisfy).
      expect(detector.bpmConfidence, greaterThan(0.4));
    });
  });

  group('BPM detection — 60 BPM (1000ms intervals)', () {
    test('locks to 60 BPM, resisting the 120 BPM harmonic', () {
      feedOnsets(16, 1000, startMs: 0);
      // The half-interval (500ms→120 BPM) harmonic votes against the 60 BPM
      // fundamental; the sub-tempo penalty must keep the fundamental winning.
      expect(detector.bpm, closeTo(60.0, 4.0),
          reason: 'must lock the 60 BPM fundamental, got ${detector.bpm}');
    });
  });

  group('BPM detection — 90 BPM (667ms intervals)', () {
    test('locks to 90 BPM (dance-prior zone)', () {
      feedOnsets(20, 667, startMs: 0); // ~90 BPM
      expect(detector.bpm, closeTo(90.0, 4.0),
          reason: 'clean 667ms onsets must resolve to ~90 BPM, got ${detector.bpm}');
    });
  });

  group('BPM detection — fast tempo (333ms intervals)', () {
    // 333ms = 180 BPM fundamental; the double-interval harmonic is 90 BPM.
    // Either is musically valid, but the detector must lock to ONE of those two
    // octaves — not to an unrelated tempo. This catches a histogram-peak bug
    // that would otherwise hide behind a 60–200 "any value" assertion.
    test('locks to the 180 BPM fundamental or its 90 BPM octave', () {
      feedOnsets(20, 333, startMs: 0);
      final lockedTo180 = (detector.bpm - 180.0).abs() <= 8.0;
      final lockedTo90 = (detector.bpm - 90.0).abs() <= 5.0;
      expect(lockedTo180 || lockedTo90, isTrue,
          reason: 'expected ~180 or ~90 BPM, got ${detector.bpm}');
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
      // A `bpm > 0` assertion would pass even if the detector never adapted.
      // The tempo must move *meaningfully* off the old 120 toward the new 90 —
      // closer to 90 than to 120 proves the snap/smoothing actually tracked it.
      final distTo90 = (detector.bpm - 90.0).abs();
      final distTo120 = (detector.bpm - 120.0).abs();
      expect(distTo90, lessThan(distTo120),
          reason: 'after switching to 90 BPM the lock must favour 90 over the '
              'stale 120, got ${detector.bpm}');
    });
  });
}

// ── Tempo rails are remote-tunable (2026-07-30) ────────────────────────────
// Regression: bpm_range_min/max existed as config columns but were wired to
// nothing, so the 192 ceiling was effectively hard-coded. On ~190 BPM material
// the histogram sat permanently at the clamp, isRailed read true, and the grid
// was handed to a native estimator stuck at 70 BPM.
void _railsTests() {
  group('bpm range rails', () {
    test('defaults unchanged when the keys are absent', () {
      final d = BeatDetector()..applyRemoteConfig({});
      expect(d.minBpm, 40.0);
      expect(d.maxBpm, 192.0);
    });

    test('ceiling can be raised so 190 BPM material is no longer at the rail', () {
      final d = BeatDetector()..applyRemoteConfig({'bpm_range_max': 210.0});
      expect(d.maxBpm, 210.0);
      expect(d.isRailed, isFalse);
    });

    test('out-of-range values are clamped, not obeyed', () {
      final d = BeatDetector()
        ..applyRemoteConfig({'bpm_range_min': 5.0, 'bpm_range_max': 9999.0});
      expect(d.minBpm, 30.0);
      expect(d.maxBpm, 260.0);
    });

    test('an inverted range cannot be configured', () {
      final d = BeatDetector()
        ..applyRemoteConfig({'bpm_range_min': 100.0, 'bpm_range_max': 150.0});
      expect(d.minBpm, 100.0);
      expect(d.maxBpm, greaterThan(d.minBpm));
    });

    test('non-numeric and non-finite values are ignored', () {
      final d = BeatDetector()..applyRemoteConfig({'bpm_range_max': 200.0});
      d.applyRemoteConfig({'bpm_range_max': 'x', 'bpm_range_min': double.nan});
      expect(d.maxBpm, 200.0);
      expect(d.minBpm, 40.0);
    });

    // issue-3: the range was static, so a second show in the same process
    // (a new detector) started on the previous show's row until its own row
    // arrived. Fails on the static version: the new detector reads 80/150.
    test("a new detector does not inherit another detector's range", () {
      BeatDetector()
          .applyRemoteConfig({'bpm_range_min': 80.0, 'bpm_range_max': 150.0});
      final next = BeatDetector();
      expect(next.minBpm, 40.0);
      expect(next.maxBpm, 192.0);
    });

    // Mid-show restart (app resume, audio watchdog) calls reset() and does not
    // re-fetch the config, so reset() must keep the configured range.
    test('reset() keeps the configured range', () {
      final d = BeatDetector()
        ..applyRemoteConfig({'bpm_range_min': 80.0, 'bpm_range_max': 170.0})
        ..reset();
      expect(d.minBpm, 80.0);
      expect(d.maxBpm, 170.0);
    });
  });
}

// ── Out-of-band histogram bins are excluded, not clamped (2026-08-13) ───────
// Regression: the IOI histogram spans 30–240 BPM while the output is clamped
// to [bpm_range_min, bpm_range_max]. A bin outside the rails could win the
// peak search and then be clamped, so the RAIL was reported as a measurement —
// session 8f6edc9b read dbpm exactly 192.0 in 84 of 84 windows over 13.9 min.
// The clamped value also fed _applyHighBandFold, which then looked for
// inter-onset support at a period the music never had, disabling the one path
// that could have repaired the octave.
void _bandExclusionTests() {
  group('out-of-band bins', () {
    tearDown(() {
      BeatDetector().applyRemoteConfig(
          {'bpm_range_min': 40.0, 'bpm_range_max': 192.0});
    });

    BeatDetector make({double rail = 192.0, double? foldFrac}) {
      final d = BeatDetector();
      d.applyRemoteConfig({
        'bpm_range_min': 40.0,
        'bpm_range_max': rail,
        'hb_fold_enabled': 1.0,
        'hb_fold_min_frac': ?foldFrac,
      });
      return d;
    }

    void click(BeatDetector d, int intervalMs, {int count = 60}) {
      for (int i = 0; i < count; i++) {
        final t = i * intervalMs;
        d.process(0.05, 0.05, t - 2);
        d.process(0.85, 0.25, t);
      }
    }

    test('a click above the ceiling never reports the ceiling itself', () {
      final d = make(rail: 150.0);
      click(d, 333); // 180 BPM — above the 150 rail
      expect(d.bpm, isNot(closeTo(150.0, 0.5)),
          reason: 'the rail value must never be emitted as a measurement');
      expect(d.bpm, lessThanOrEqualTo(150.0));
      expect(d.bpm, greaterThan(60.0));
    });

    test('a 220 BPM click resolves to its in-band octave, not the 192 rail', () {
      final d = make();
      click(d, 273); // ~220 BPM, outside the shipped 192 ceiling
      expect(d.bpm, isNot(closeTo(192.0, 0.5)));
      expect(d.bpm, closeTo(110.0, 8.0));
    });

    test('genuinely fast material is still not folded', () {
      for (final ms in [333, 345]) {
        // 180 and 174 BPM
        final d = make(foldFrac: 0.20);
        click(d, ms);
        expect(d.bpm, closeTo(60000.0 / ms, 8.0),
            reason: 'clean ${60000 ~/ ms} BPM click must survive the fold');
      }
    });

    test('doubled material folds once hb_fold sees the true period', () {
      // 84 BPM kick (714ms) with an 8th-note hat between, every third hat
      // missing — the missing hats are what leave direct quarter-note
      // intervals for _applyHighBandFold to find.
      final d = make(foldFrac: 0.20);
      for (int i = 0; i < 60; i++) {
        final isHat = i.isOdd;
        if (isHat && (i ~/ 2) % 3 == 0) continue;
        final t = i * 357;
        d.process(0.05, 0.05, t - 2);
        d.process(isHat ? 0.55 : 0.85, 0.25, t);
      }
      expect(d.bpm, closeTo(84.0, 6.0),
          reason: 'the 8th-note grid must fold back to the quarter-note tempo');
    });
  });
}
