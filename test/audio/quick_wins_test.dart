import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

/// Build an ambient feature frame. nativeIsBeat true with near-silent energy
/// simulates the native PLL ticking through a beat-less passage; the gate
/// should suppress it (HOLD) so the effect does not change with no beat.
AudioFeatures _ambientFrame({
  required int t,
  required bool nativeIsBeat,
}) {
  return AudioFeatures(
    // Genuinely near-silent: rms below the 0.015 ambient noise floor so the
    // analyzer's noise gate (gatingMask) stays shut and clarity never rises.
    env: 0.008,
    onset: 0.0,
    bands: const [0.004, 0.004, 0.004, 0.004, 0.004, 0.004],
    rms: 0.008,
    peak: 0.010,
    timestamp: t,
    spectralCentroid: 0.3,
    spectralFlux: 0.004,
    nativeTempoBpm: 120.0,
    nativeTempoConf: 0.10, // ambient: weak tempo, well below any floor
    nativeIsBeat: nativeIsBeat,
  );
}

void main() {
  group('native PLL gate (Phase 2)', () {
    test('suppresses native beat in ambient when gate on', () {
      final analyzer = AudioAnalyzer();
      analyzer.applyRemoteConfig(<String, dynamic>{
        'aa_native_gate_enabled': 1.0,
        'aa_native_gate_conf': 0.50,
        'aa_native_gate_clarity': 0.50,
      });
      var sawBeat = false;
      for (var i = 0; i < 30; i++) {
        final r = analyzer.analyze(
          _ambientFrame(t: i * 22, nativeIsBeat: i % 4 == 0),
        );
        if (r.isBeat) sawBeat = true;
      }
      expect(sawBeat, isFalse,
          reason: 'low-confidence native ticks must be held when gate is on');
    });

    test('passes native beat through when gate disabled (legacy)', () {
      final analyzer = AudioAnalyzer();
      analyzer.applyRemoteConfig(<String, dynamic>{
        'aa_native_gate_enabled': 0.0,
      });
      var sawBeat = false;
      for (var i = 0; i < 30; i++) {
        final r = analyzer.analyze(
          _ambientFrame(t: i * 22, nativeIsBeat: i % 4 == 0),
        );
        if (r.isBeat) sawBeat = true;
      }
      expect(sawBeat, isTrue,
          reason: 'with gate off, native ticks pass through unchanged');
    });
  });

  group('perceptual min-gap (Phase 3)', () {
    test('allows a swap when enough time has elapsed', () {
      expect(
        minGapAllowsSwap(nowMs: 1000.0, lastSwapMs: 600.0, minGapMs: 330.0),
        isTrue, // 400ms >= 330ms
      );
    });
    test('suppresses a swap that would land too soon', () {
      expect(
        minGapAllowsSwap(nowMs: 1000.0, lastSwapMs: 800.0, minGapMs: 330.0),
        isFalse, // 200ms < 330ms
      );
    });
    test('always allows the first swap (no prior)', () {
      expect(
        minGapAllowsSwap(nowMs: 1000.0, lastSwapMs: -1.0, minGapMs: 330.0),
        isTrue,
      );
    });
  });

  // Cadence fix 2026-06-22: the LGDP stride gate derives the gap from the beat
  // interval and quantises to whole beats. Octave-high tempos fold to half-time
  // (instead of dropping beats at random — the SM-G780G "skips several then hits
  // the main one" at detected 177 BPM); the 0.40-beat margin absorbs jitter so
  // every legit beat passes. Mirrors visualizer_effects effMinGap.
  group('grid-quantised min-gap (cadence fix)', () {
    double effGap(double bpm,
        {double minMs = 380.0, double margin = 0.40, double absFloor = 250.0}) {
      final beatMs = 60000.0 / bpm;
      final n = (minMs / beatMs).ceil().clamp(1, 1 << 30);
      final gap = beatMs * (n - margin);
      return gap > absFloor ? gap : absFloor;
    }

    test('140 BPM → one swap per beat (gap below the beat interval)', () {
      // beat = 428.6ms; n=ceil(380/428.6)=1; gap=(1-0.4)*428.6=257.1ms.
      final gap = effGap(140.0);
      expect(gap, closeTo(257.1, 0.5));
      // The real next beat at 428.6ms always passes.
      expect(minGapAllowsSwap(nowMs: 1429.0, lastSwapMs: 1000.0, minGapMs: gap),
          isTrue);
    });

    test('140 BPM absorbs an early-jitter beat (no random skip)', () {
      // A beat landing 30% early (300ms) must still pass — the bug was that the
      // flat 330ms gap dropped these.
      final gap = effGap(140.0); // 257.1ms
      expect(minGapAllowsSwap(nowMs: 1300.0, lastSwapMs: 1000.0, minGapMs: gap),
          isTrue);
    });

    test('177 BPM (octave-high) folds to half-time', () {
      // beat = 339.0ms; n=ceil(380/339)=2; gap=(2-0.4)*339=542.4ms.
      final gap = effGap(177.0);
      expect(gap, closeTo(542.4, 1.0));
      // The sub-beat at one beat (339ms) is reliably HELD.
      expect(minGapAllowsSwap(nowMs: 1339.0, lastSwapMs: 1000.0, minGapMs: gap),
          isFalse);
      // The main beat at two beats (678ms) passes.
      expect(minGapAllowsSwap(nowMs: 1678.0, lastSwapMs: 1000.0, minGapMs: gap),
          isTrue);
    });

    test('100 BPM → every beat (gap well under the 600ms interval)', () {
      // beat = 600ms; n=ceil(380/600)=1; gap=(0.6)*600=360ms < 600 → every beat.
      final gap = effGap(100.0);
      expect(gap, closeTo(360.0, 0.5));
      expect(minGapAllowsSwap(nowMs: 1600.0, lastSwapMs: 1000.0, minGapMs: gap),
          isTrue);
    });

    test('gap never drops below the anti-strobe floor', () {
      // 200 BPM: beat=300ms; n=ceil(380/300)=2; gap=(1.6)*300=480ms — but verify
      // the clamp holds for a degenerate fast case.
      expect(effGap(240.0), greaterThanOrEqualTo(250.0));
    });
  });

  // Never-freeze 2026-06-22: when BeatClock is locked but the native PLL is
  // sparse and the flywheel cover is phase-veto'd, a free-running coast emitter
  // keeps the cadence on the predicted grid so the visual never stalls until the
  // late freeze-escape. These cover the pure scheduling helpers.
  group('free-run coast scheduler (never-freeze)', () {
    test('not due before the predicted beat (minus tolerance)', () {
      // next at 1000ms, tol 12ms → due window opens at 988ms.
      expect(
        freeRunDue(nowMs: 980.0, nextMs: 1000.0, toleranceMs: 12.0),
        isFalse,
      );
    });

    test('fires up to one frame early (within tolerance)', () {
      // 988ms is exactly nextMs - tolerance → due, so a 30Hz frame boundary
      // can't skip the window.
      expect(
        freeRunDue(nowMs: 988.0, nextMs: 1000.0, toleranceMs: 12.0),
        isTrue,
      );
    });

    test('due once the predicted beat has passed', () {
      expect(
        freeRunDue(nowMs: 1005.0, nextMs: 1000.0, toleranceMs: 12.0),
        isTrue,
      );
    });

    test('advance steps the schedule to the next future beat', () {
      // beat 1000ms; now 1005ms just past it → next coast target is 2000ms.
      final next = freeRunAdvance(
        nowMs: 1005.0,
        nextMs: 1000.0,
        stepMs: 1000.0,
        maxCoastSteps: 8.0,
      );
      expect(next, closeTo(2000.0, 0.001));
    });

    test('advance skips multiple missed beats in one call', () {
      // Schedule fell 2.5 beats behind (next=1000, now=3500, step=1000) but
      // still within the coast budget → catch up to 4000ms, not loop forever.
      final next = freeRunAdvance(
        nowMs: 3500.0,
        nextMs: 1000.0,
        stepMs: 1000.0,
        maxCoastSteps: 8.0,
      );
      expect(next, closeTo(4000.0, 0.001));
    });

    test('advance resyncs after a long background gap', () {
      // 20 beats behind with an 8-beat budget → resync to one step ahead of now
      // instead of walking 20 increments (app was backgrounded).
      final next = freeRunAdvance(
        nowMs: 20000.0,
        nextMs: 0.0,
        stepMs: 1000.0,
        maxCoastSteps: 8.0,
      );
      expect(next, closeTo(21000.0, 0.001));
    });

    test('advance tolerates a degenerate non-positive step', () {
      final next = freeRunAdvance(
        nowMs: 1000.0,
        nextMs: 500.0,
        stepMs: 0.0,
        maxCoastSteps: 8.0,
      );
      expect(next, closeTo(1001.0, 0.001));
    });
  });
}
