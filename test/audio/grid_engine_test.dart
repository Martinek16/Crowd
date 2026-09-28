import 'dart:math';

import 'package:crowd/audio/grid_engine.dart';
import 'package:flutter/painting.dart' show Color;
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/flash_limiter.dart';
import 'package:flutter_test/flutter_test.dart';

/// The 28 acceptance tests from spec v3.5 §14, written BEFORE the
/// implementation. All of them are red until `grid_engine.dart` has a body.
///
/// House rule from §14: **an acceptance test asserts about what the viewer
/// sees** — swaps, intervals, colours. Internal signals (attacks, flux,
/// detector state) belong in separate diagnostic tests that are not acceptance
/// criteria. Test 13 is the example: a held tone may produce a noisy attack
/// stream, and the contract is only that no SWAP comes out of it.
///
/// Tests 29 and 30 are golden-trace tests and are not here: they need a feature
/// trace captured from the real Kotlin pipeline (§14.1), and the capture tool
/// does not exist yet.
///
/// Every test injects time. Nothing here reads a clock, opens a device or
/// touches audio.

// ── Helpers ─────────────────────────────────────────────────────────────────

const int _us = 1000; // microseconds per millisecond

/// WCAG 2.3.1: at most three general flashes per second, so 334 ms between
/// colour changes.
///
/// Written out here rather than read from `GridEngine.kAbsMinIntervalUs`. A
/// test that takes its threshold from the constant it is checking asserts
/// `x >= x`: lowering the floor to 1 ms moved the assertion with it and the
/// property test stayed green. The number belongs to WCAG, not to the code, so
/// the test carries its own copy and [_floorMatchesWcag] checks the code
/// against it in one place.
const int _wcagFloorUs = 334000;

/// §6.2: no correction may land inside this window before a tick.
const int _correctionBlackoutUs = 100000;

/// Feeds the grid a steady beat at [bpm] for [seconds], one frame every 10 ms
/// (the pipeline's hop), and returns the engine.
GridEngine _runSteady({
  required double bpm,
  required int seconds,
  double confidence = 0.85,
  int startUs = 0,
  Meter meter = Meter.unknown,
  GridEngine? into,
}) {
  final g = into ?? GridEngine();
  final beatUs = (60000000 / bpm).round();
  var nextBeatUs = startUs;
  for (var t = startUs; t < startUs + seconds * 1000000; t += 10 * _us) {
    final isBeat = t >= nextBeatUs;
    if (isBeat) nextBeatUs += beatUs;
    _feed(g, GridInput(
      nowUs: t,
      bpm: bpm,
      bpmConfidence: confidence,
      snrNorm: 0.8,
      energy: 0.6,
      beatDetected: isBeat,
      meter: meter,
    ));
  }
  return g;
}

/// Steady beat with per-beat strength and an optional bar position, for the
/// alignment tests (§6.2.1).
GridEngine _runWithAccents({
  required double bpm,
  required int seconds,
  required double Function(int beatIndex) strength,
  int startUs = 0,
  int beatsPerBar = 4,
  Meter meter = Meter.unknown,
  bool withBar = false,
  GridEngine? into,
  int firstBeatIndex = 0,
}) {
  final g = into ?? GridEngine();
  final beatUs = (60000000 / bpm).round();
  var nextBeatUs = startUs;
  var beatIndex = firstBeatIndex;
  for (var tt = startUs; tt < startUs + seconds * 1000000; tt += 10 * _us) {
    final isBeat = tt >= nextBeatUs;
    if (isBeat) nextBeatUs += beatUs;
    _feed(g, GridInput(
      nowUs: tt,
      bpm: bpm,
      bpmConfidence: 0.85,
      snrNorm: 0.8,
      energy: 0.6,
      beatDetected: isBeat,
      beatStrength: isBeat ? strength(beatIndex) : 0,
      beatInBar: withBar ? (beatIndex % beatsPerBar) : null,
      meter: meter,
    ));
    if (isBeat) beatIndex++;
  }
  return g;
}

/// Every colour change the VIEWER saw, recorded frame by frame as it happened.
///
/// Colour, not swap index: the index is numbered within an epoch, so a new
/// epoch renumbers it and an index-based helper reports a swap the viewer never
/// saw. §14: an acceptance test asserts about what the viewer sees.
///
/// **Recorded live, never replayed.** The engine keeps no history, so asking it
/// after the run what colour was showing at some past moment is answered by
/// extending the CURRENT epoch backwards — which draws a perfectly even grid
/// whatever actually happened. Every handover, every shortened interval and
/// every dropped swap vanishes, and an assertion about intervals passes
/// vacuously. The first version of these helpers replayed, and test 9b was the
/// one assertion strict enough to notice.
final Map<GridEngine, List<int>> _swapLog = <GridEngine, List<int>>{};
final Map<GridEngine, bool> _lastSeen = <GridEngine, bool>{};
final Map<GridEngine, int> _lastFrame = <GridEngine, int>{};

/// One frame: feed the engine, then look at the screen.
void _feed(GridEngine g, GridInput input) {
  final prevFrame = _lastFrame[g];
  g.ingest(input);
  final log = _swapLog.putIfAbsent(g, () => <int>[]);
  final now = g.isColorBAt(input.nowUs);
  final was = _lastSeen[g];
  if (prevFrame != null && was != null && now != was) {
    // At most one tick can fall inside a frame — the absolute floor is 334 ms
    // and a frame is 10 ms — so bisect for the instant instead of scanning.
    var lo = prevFrame;
    var hi = input.nowUs;
    while (hi - lo > 1) {
      final mid = lo + (hi - lo) ~/ 2;
      if (g.isColorBAt(mid) == was) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    log.add(hi);
  }
  _lastSeen[g] = now;
  _lastFrame[g] = input.nowUs;
}

/// Drop an engine's recording. Only needed where a test builds thousands.
void _forget(GridEngine g) {
  _swapLog.remove(g);
  _lastSeen.remove(g);
  _lastFrame.remove(g);
}

List<int> _swapTimes(GridEngine g, int fromUs, int toUs) =>
    (_swapLog[g] ?? const <int>[])
        .where((t) => t >= fromUs && t <= toUs)
        .toList();

List<int> _intervals(List<int> swapsUs) => <int>[
      for (var i = 1; i < swapsUs.length; i++) swapsUs[i] - swapsUs[i - 1],
    ];

double _cv(List<int> xs) {
  if (xs.isEmpty) return 0;
  final mean = xs.reduce((a, b) => a + b) / xs.length;
  if (mean <= 0) return 0;
  var sq = 0.0;
  for (final x in xs) {
    sq += (x - mean) * (x - mean);
  }
  return sqrt(sq / xs.length) / mean;
}

void main() {
  // ── Invariants. These two come first by owner decision: they test the model
  // rather than the behaviour, and a failure here means reworking the epoch
  // model, which is something to learn on day one and not on day five.

  group('invariants', () {
    test('2. floorDiv at t < anchor: correct index, no doubled interval', () {
      // `~/` truncates toward zero in Dart, so (t - anchor) ~/ interval gives 0
      // for both -0.5 and +0.5 intervals and the boundary interval comes out
      // twice as long. floor division is required (§15.1).
      const anchor = 10000000;
      const interval = 1000000;
      const e = GridEpoch(
        id: 1,
        anchorUs: anchor,
        intervalUs: interval,
        parity: 0,
        strideBeats: 1,
        bpm: 60,
        mode: GridMode.gridLock,
      );

      expect(e.swapIndexAt(anchor), 0);
      expect(e.swapIndexAt(anchor + interval - 1), 0);
      expect(e.swapIndexAt(anchor + interval), 1);
      // Before the anchor the index must go negative, one per interval.
      expect(e.swapIndexAt(anchor - 1), -1);
      expect(e.swapIndexAt(anchor - interval), -1);
      expect(e.swapIndexAt(anchor - interval - 1), -2);

      // And the colour must alternate across the anchor without a doubled run.
      final colours = <bool>[
        for (var k = -4; k <= 4; k++)
          e.isColorBAt(anchor + k * interval + interval ~/ 2),
      ];
      for (var i = 1; i < colours.length; i++) {
        expect(colours[i], isNot(colours[i - 1]),
            reason: 'colour repeated across the anchor at step $i');
      }
    });

    test('5. 10 000 random epoch sequences: never two swaps < 334 ms apart',
        () {
      final rng = Random(20260913);
      var violations = 0;

      for (var run = 0; run < 10000; run++) {
        final g = GridEngine();
        var t = 1000000 + rng.nextInt(1000000);

        // A handful of abrupt tempo/stride changes per run.
        for (var step = 0; step < 6; step++) {
          final bpm = 40 + rng.nextDouble() * 180;
          final until = t + 400000 + rng.nextInt(2000000);
          final beatUs = (60000000 / bpm).round();
          var nextBeat = t;
          for (; t < until; t += 10 * _us) {
            final isBeat = t >= nextBeat;
            if (isBeat) nextBeat += beatUs;
            _feed(g, GridInput(
              nowUs: t,
              bpm: bpm,
              bpmConfidence: 0.5 + rng.nextDouble() * 0.5,
              snrNorm: rng.nextDouble(),
              energy: 0.3 + rng.nextDouble() * 0.7,
              beatDetected: isBeat,
            ));
          }
        }

        // The recorded swap instants, bisected to the microsecond, not the
        // 10 ms sample times: sampling at the ingest rate quantises a legal
        // 334 ms gap down to 330 ms and reports a violation that never
        // happened — the measurement breaking the thing it measures.
        //
        // And not `epoch.lastSwapUsAt(t)` either, which was the previous
        // version: that asks the LATEST epoch — possibly one still pending,
        // whose carried last-swap lies in the future — about a past instant.
        for (final i in _intervals(_swapTimes(g, -1 << 40, 1 << 52))) {
          if (i < _wcagFloorUs) violations++;
        }
        _forget(g);
      }
      expect(violations, 0);
    });
  });

  // ── Grid ──────────────────────────────────────────────────────────────────

  group('grid', () {
    test('1. 120 BPM for 60 s: CV < 1 %, every interval 1000 +/- 5 ms', () {
      final g = _runSteady(bpm: 120, seconds: 60);
      final ivals = _intervals(_swapTimes(g, 5000000, 60000000));

      expect(ivals.length, greaterThan(40));
      expect(_cv(ivals), lessThan(0.01));
      for (final i in ivals) {
        expect(i / 1000.0, closeTo(1000, 5));
      }
    });

    test('3. stride 1 -> 2: no swap skipped or doubled, colour does not jump',
        () {
      // 90 BPM (667 ms beat, stride 1) ramped to 130 (462 ms, stride 2).
      final g = _runSteady(bpm: 90, seconds: 20);
      final before = g.strideBeats;

      _runSteady(bpm: 130, seconds: 40, startUs: 20000000, into: g);
      expect(before, 1);
      expect(g.strideBeats, 2);

      final ivals = _intervals(_swapTimes(g, 25000000, 60000000));
      // No interval may be less than one nominal or more than two: a skipped
      // tick shows up as a double-length interval, a doubled tick as a half.
      final nominal = g.intervalUs!;
      for (final i in ivals) {
        expect(i, greaterThan(nominal * 0.75));
        expect(i, lessThan(nominal * 1.25));
      }
      // The handover itself must be invisible: the colour holds right up to the
      // new anchor and flips exactly there, once.
      //
      // Not a retrospective read of 20 s: the engine keeps no history, so
      // asking about a time before the current epoch's anchor extends the
      // CURRENT interval backwards over ground it never covered. That is a
      // question the grid cannot answer, and asking it was the bug in the first
      // version of this test.
      final anchor = g.epoch.anchorUs;
      expect(g.isColorBAt(anchor - 1), isNot(g.isColorBAt(anchor)));
      expect(g.isColorBAt(anchor - 2000), g.isColorBAt(anchor - 1),
          reason: 'colour holds up to the anchor');
    });

    test('4. interval change mid-interval takes effect only at the next tick',
        () {
      final g = _runSteady(bpm: 120, seconds: 20);
      final epochBefore = g.epoch;
      final nextTick = epochBefore.nextSwapUs(20000000)!;

      // Change the tempo halfway between two ticks.
      final mid = nextTick - epochBefore.intervalUs! ~/ 2;
      _feed(g, GridInput(
        nowUs: mid,
        bpm: 132,
        bpmConfidence: 0.9,
        snrNorm: 0.8,
        beatDetected: true,
      ));

      // The COLOUR in force right now must not have moved. Not the index —
      // a new epoch renumbers it (§15.16).
      expect(g.isColorBAt(mid), epochBefore.isColorBAt(mid));
      // Any new epoch must not start before the pending tick.
      if (g.epoch.id != epochBefore.id) {
        expect(g.epoch.anchorUs, greaterThanOrEqualTo(nextTick));
      }
    });
  });

  // ── Tempo and phase ───────────────────────────────────────────────────────

  group('tempo and phase', () {
    test('6. 120 -> 124 converges in < 3 s and the grid RUNS at the new tempo',
        () {
      final g = _runSteady(bpm: 120, seconds: 30);
      _runSteady(bpm: 124, seconds: 30, startUs: 30000000, into: g);

      // Converged: within 3 s of the change the interval matches the new tempo.
      final target = 60000000 / 124 * g.strideBeats;
      expect(g.intervalUs! / target, closeTo(1.0, 0.01));

      final ivals = _intervals(_swapTimes(g, 30000000, 60000000));
      final nominalMs = target / 1000.0;

      // The bound is the mechanism's own, not a round number: a legal phase
      // nudge moves an interval by up to `kPhaseCorrFrac` of the period, which
      // at 968 ms is 38.7 ms. "No interval off by more than 25 ms" forbids a
      // correction the spec requires — the note on `kPhaseCorrFrac` says so,
      // and this test was written against 25 anyway. It passed because the one
      // interval that carries the handover happened to fall a few frames before
      // 30 s in this particular run; when an unrelated fix moved the grid's
      // birth by two seconds, the same correct behaviour failed it. That is a
      // claim about the phase of one run, not about the mechanism.
      //
      // Measured here: 1000 ms (the handover keeps the OLD interval, which is
      // what makes a tempo change invisible — §3.1 lands the new epoch ON an
      // old tick rather than shortening anything), then 970, 970, 970, and one
      // 933 ms nudge.
      // The cap is a fraction of the interval BEING corrected, which across a
      // tempo change can still be the outgoing one — 4 % of 1000 ms, not of
      // 968 ms. Measured: a legal nudge of 40.0 ms, 38.71 ms of bound.
      final boundMs =
          max(25.0, GridEngine.kPhaseCorrFrac * max(nominalMs, 1000.0));
      for (final i in ivals) {
        expect((i / 1000.0 - nominalMs).abs(), lessThan(boundMs),
            reason: 'interval ${i / 1000} ms vs nominal $nominalMs, '
                'bound $boundMs ms');
      }

      // And the grid RUNS at the new tempo — the assertion the tolerance above
      // is too loose to make on its own. A grid stuck at 1000 ms would sit
      // inside the bound on every interval and be caught here.
      final sorted = List<int>.from(ivals)..sort();
      expect(sorted[sorted.length ~/ 2] / 1000.0, closeTo(nominalMs, 5),
          reason: 'median interval is not the new period');
    });

    test('7. 120 -> 60 (octave error): grid does not move before 8 bars', () {
      final g = _runSteady(bpm: 120, seconds: 30);
      final intervalBefore = g.intervalUs!;
      final anchorBefore = g.anchorUs;

      // Eight bars at 120 BPM in 4/4 is 16 s.
      _runSteady(bpm: 60, seconds: 15, startUs: 30000000, into: g);
      expect(g.intervalUs, intervalBefore,
          reason: 'halved tempo adopted too early');
      expect(g.anchorUs, anchorBefore);
    });

    test('8. 87 -> 174: tempo holds, stride changes, rhythm does not', () {
      final g = _runSteady(bpm: 87, seconds: 30);
      final intervalBefore = g.intervalUs!;
      final strideBefore = g.strideBeats;

      _runSteady(bpm: 174, seconds: 30, startUs: 30000000, into: g);

      // A doubled tempo is a stride question, not a tempo question (§6.1):
      // the visible interval must not change.
      expect(g.intervalUs! / intervalBefore, closeTo(1.0, 0.05));
      expect(g.strideBeats, greaterThan(strideBefore));
    });

    test('9a. stride 1, half-beat offset: corrects, one odd interval', () {
      // 75 BPM -> 800 ms beat, clears the 600 ms minimum at stride 1, so there
      // is no parity ambiguity and §6.2 owns the whole error.
      final g = _runSteady(bpm: 75, seconds: 20);
      expect(g.strideBeats, 1);

      final halfBeatUs = (60000000 / 75 / 2).round();
      _runSteady(
        bpm: 75,
        seconds: 20,
        startUs: 20000000 + halfBeatUs,
        into: g,
      );

      // Half a beat is |e| = 0.5, which §6.2 routes to a HARD RE-ANCHOR, and
      // claim 1 below is why that is the only possible answer: a gradual
      // correction moves 4 % of the period per 8-beat window, so half a beat
      // would take a dozen windows — over a minute — and the test demands 15 s.
      // The re-anchor costs exactly one uneven interval, which is what the name
      // of this test says. Three claims:
      final ivals = _intervals(_swapTimes(g, 20000000, 45000000));
      final nominal = g.intervalUs!;

      // 1. Converged within 15 s. Not 10: the 8-beat window lags the
      //    correction, so convergence is slower than the naive arithmetic.
      //
      //    Measured AT A BEAT of the shifted stream, not at a round wall-clock
      //    time. Phase error is only defined where a beat is: sampling at an
      //    arbitrary instant reports the distance to the nearest tick, which on
      //    a correctly aligned grid is anything at all. The first version of
      //    this assertion sampled at 40 s — 24.5 beats after the shift — and
      //    reported a perfect grid as being half a beat out.
      final beatUs = (60000000 / 75).round();
      final firstShiftedBeat = 20000000 + halfBeatUs;
      final lateBeat = firstShiftedBeat + 18 * beatUs; // ~34.8 s
      final sinceAnchor = lateBeat - g.epoch.anchorUs;
      var frac = (sinceAnchor % beatUs) / beatUs;
      if (frac > 0.5) frac -= 1.0;
      expect(frac.abs(), lessThan(0.04), reason: 'phase error after 15 s');

      // 2. Exactly one uneven interval — the re-anchor's. Every other one is
      //    within `max(25 ms, kPhaseCorrFrac * interval)`: the bound is tied to
      //    the mechanism, not to a fixed number. The old flat 25 ms forbade a
      //    legal correction at any interval above 625 ms, which is most of
      //    them — 4 % of 800 ms is 32 ms.
      final cap = (nominal * GridEngine.kPhaseCorrFrac)
          .clamp(25000.0, double.infinity);
      final uneven = ivals.where((i) => (i - nominal).abs() > cap).toList();
      expect(uneven.length, 1,
          reason: 'one re-anchor, not $uneven against nominal $nominal');

      // 3. Never under the floor.
      for (final i in ivals) {
        expect(i, greaterThanOrEqualTo(_wcagFloorUs));
      }
    });

    test('9b. stride 2, one beat off, metre KNOWN: aligns, one short interval',
        () {
      // 120 BPM -> 500 ms beat -> stride 2 -> 1000 ms interval. Being one beat
      // off is an INTEGER error: the continuous phase term of §6.2 reads it as
      // exactly zero, which is why §6.2.1 exists.
      final g = _runWithAccents(
        bpm: 120,
        seconds: 20,
        strength: (i) => i.isEven ? 0.9 : 0.3,
        withBar: true,
        meter: Meter.fourFour,
      );
      expect(g.strideBeats, 2);

      // Now the accents move to the beats BETWEEN the ticks.
      _runWithAccents(
        bpm: 120,
        seconds: 30,
        strength: (i) => i.isEven ? 0.3 : 0.9,
        withBar: true,
        meter: Meter.fourFour,
        startUs: 20000000,
        firstBeatIndex: 1,
        into: g,
      );

      final ivals = _intervals(_swapTimes(g, 20000000, 50000000));
      final nominal = g.intervalUs!;
      final short = ivals.where((i) => i < nominal * 0.9).toList();
      expect(short.length, 1, reason: 'exactly one shortened interval');
      expect(short.first, greaterThanOrEqualTo(_wcagFloorUs));
    });

    test('9c. stride 2, one beat off, metre UNKNOWN and strength flat: no guess',
        () {
      // The documented limit (§16.12). With no bar and no strength difference
      // there is no evidence, and the grid must NOT guess: an even grid on the
      // backbeat is better than one that flips on a coin toss.
      final g = _runWithAccents(
        bpm: 120,
        seconds: 20,
        strength: (i) => 0.6,
      );
      final anchorBefore = g.epoch.anchorUs;
      final idBefore = g.epoch.id;

      _runWithAccents(
        bpm: 120,
        seconds: 30,
        strength: (i) => 0.6,
        startUs: 20000000,
        firstBeatIndex: 1,
        into: g,
      );

      expect(g.epoch.anchorUs, anchorBefore, reason: 'no alignment guess');
      expect(g.epoch.id, idBefore);
    });

    test('10. a phase correction 50 ms before a tick does not land early', () {
      // The grid has to be carrying a REAL, still-uncorrected error, or nothing
      // was going to move and the blackout is never the reason the anchor
      // stayed put. Feeding one beat to a converged grid asserts that an
      // unnecessary correction did not happen — true with the blackout removed
      // too, which is why this test survived every mutation.
      //
      // §6.2 acts on a full window of 8 beats and clears it afterwards. Ten
      // late beats leave seven in the window, so the eleventh is the one that
      // decides, and the two halves below differ only in where it lands
      // relative to the next tick.
      const beatUs = 500000;
      const lateBy = 60 * _us;

      GridEngine tenLateBeats() {
        final g = _runSteady(bpm: 120, seconds: 20);
        for (var i = 0; i < 10; i++) {
          _feed(g, GridInput(
            nowUs: 20000000 + lateBy + i * beatUs,
            bpm: 120,
            bpmConfidence: 0.9,
            snrNorm: 0.8,
            energy: 0.6,
            beatDetected: true,
          ));
        }
        return g;
      }

      void decidingBeatAt(GridEngine g, int nowUs) {
        _feed(g, GridInput(
          nowUs: nowUs,
          bpm: 120,
          bpmConfidence: 0.9,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: true,
        ));
      }

      // (a) inside the 100 ms blackout: nothing moves.
      final a = tenLateBeats();
      final anchorA = a.epoch.anchorUs;
      final tick = a.epoch.nextSwapUs(25060000)!;
      expect(tick - 25060000, greaterThan(_correctionBlackoutUs),
          reason: 'the natural beat is itself inside the blackout');
      decidingBeatAt(a, tick - 50 * _us);
      expect(a.epoch.anchorUs, anchorA, reason: 'corrected inside blackout');

      // (b) the same evidence, clear of the blackout: it DOES move. Without
      //     this half, (a) passes for a grid that never corrects at all.
      final b = tenLateBeats();
      final anchorB = b.epoch.anchorUs;
      decidingBeatAt(b, 25060000);
      expect(b.epoch.anchorUs, isNot(anchorB),
          reason: 'the correction never happens at all');
    });

    // Test 11 was ONE test with an under-specified input: 60 s of energy with
    // no beats and no attacks. Its comment said COAST ("sound is still
    // present, but nothing corroborates the grid") and its input said HOLD
    // (nothing to corroborate WITH). Split on the owner's distinction of
    // 2026-09-13 rather than retired, so the case the single version could not
    // express becomes an assertion instead of a hole:
    //
    //   clarity 0   the analysis does not understand what it hears. The music
    //               is playing and the hits ARE there -> COAST.
    //   no hits     there is nothing to understand -> HOLD.
    //
    // Absence of EVIDENCE is not evidence of ABSENCE.
    //
    // §14.-1, both confirmed red for the right reason and reverted:
    //   * the no-hit door disabled -> 11b and 'STALE WITHOUT hits falls to
    //     HOLD' both fail; the grid coasts on into an empty room.
    //   * the door keyed on CLARITY instead of hits -> 'STALE WITH hits keeps
    //     running' fails, which is the whole point of the distinction.

    test('11a. clarity 0 but the hits are there: COAST, CV < 3 %, never HOLD',
        () {
      final g = _runSteady(bpm: 120, seconds: 20);
      const beatUs = 500000;
      var nextBeatUs = 20000000;
      for (var t = 20000000; t < 80000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          // Low, not absent: the tempo is still believed, the corroboration is
          // what has gone. That is a distorted PA or a crowd, not a rest.
          bpmConfidence: 0.2,
          snrNorm: 0.05,
          energy: 0.4,
          beatDetected: isBeat,
        ));
        expect(g.mode, isNot(GridMode.hold),
            reason: 'fell to HOLD while the hits were arriving');
      }
      expect(g.mode, anyOf(GridMode.gridCoast, GridMode.gridCoastStale));
      expect(_cv(_intervals(_swapTimes(g, 25000000, 80000000))),
          lessThan(0.03));
    });

    test('11b. energy but NO hits for 60 s: HOLD', () {
      // Bed of Roses in the engine's own language, and the other half of the
      // owner's decision. Armed explicitly — `grid_hold_nobeat_ms` ships at 0
      // until the A/B baseline exists, so the default path is 11a's.
      final g = GridEngine()
        ..applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': 3500});
      _runSteady(bpm: 120, seconds: 20, into: g);
      for (var t = 20000000; t < 80000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, energy: 0.4, snrNorm: 0.05));
      }
      expect(g.mode, GridMode.hold,
          reason: 'no beat and no attack for 60 s is not a fault to ride out');
      // And it really stopped: nothing ticked after the door closed.
      expect(_swapTimes(g, 26000000, 80000000), isEmpty);
    });

    test('12. rubato: ATTACK, one swap per attack, nothing in the 2100 ms gap',
        () {
      final g = GridEngine();
      const iois = <int>[700, 1400, 500, 2100];
      var tMs = 500;
      final attackTimes = <int>[];
      final swaps = <int>[];
      var lastColorB = false;
      var seeded = false;
      var i = 0;

      for (var t = 0; t < 30000000; t += 10 * _us) {
        final isAttack = t >= tMs * _us && t < tMs * _us + 10 * _us;
        if (isAttack) {
          attackTimes.add(t);
          tMs += iois[i % iois.length];
          i++;
        }
        _feed(g, GridInput(
          nowUs: t,
          energy: 0.5,
          snrNorm: 0.7,
          attackDetected: isAttack,
        ));
        final b = g.isColorBAt(t);
        if (!seeded) {
          lastColorB = b;
          seeded = true;
        } else if (b != lastColorB) {
          swaps.add(t);
          lastColorB = b;
        }
      }

      expect(g.mode, GridMode.attack);
      expect(swaps.length, closeTo(attackTimes.length, 1));
      // The longest gap is the 2100 ms rest: nothing may happen inside it.
      final longestGapStart = attackTimes[3];
      final inGap = swaps.where((s) =>
          s > longestGapStart + 100 * _us && s < longestGapStart + 2000 * _us);
      expect(inGap, isEmpty);
    });

    test('13. held tone for 30 s: ZERO swaps', () {
      // Acceptance criterion, and it is about SWAPS. The attack stream may be
      // noisy — measured at 5.9/s on this material — and the density guard
      // (§4.3, > 3/s sustained >= 1 s) is what has to stop it reaching the
      // screen. Attack density is measured by a separate diagnostic test.
      final g = _runSteady(bpm: 120, seconds: 10);

      final rng = Random(7);
      for (var t = 10000000; t < 40000000; t += 10 * _us) {
        // ~5.9 attacks/s of leakage ripple, plus sustained energy.
        final isAttack = rng.nextDouble() < 0.059;
        _feed(g, GridInput(
          nowUs: t,
          energy: 0.55,
          snrNorm: 0.6,
          attackDetected: isAttack,
        ));
      }

      // From 13 s, not 11. The density guard measures a rate, and a rate needs
      // a window: it cannot know the stream is dense until it has seen two
      // seconds of it. Until then the grid coasts, which §4.4 requires to be
      // visually indistinguishable from LOCK — the music has only just stopped
      // and nothing yet says otherwise. Measured: HOLD latches at 12.9 s.
      final held = g.isColorBAt(13000000);
      expect(_swapTimes(g, 13000000, 40000000), isEmpty);
      expect(g.isColorBAt(40000000), held,
          reason: 'the colour that was showing when the guard latched holds');
      expect(g.mode, GridMode.hold);
    });

    test('14. a cough in silence: one swap, state stays HOLD', () {
      final g = GridEngine();
      for (var t = 0; t < 3000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, isSilent: true));
      }
      expect(g.mode, GridMode.hold);
      final before = g.isColorBAt(3000000);

      _feed(g, const GridInput(
        nowUs: 3000000,
        energy: 0.7,
        snrNorm: 0.5,
        attackDetected: true,
      ));
      for (var t = 3010000; t < 9000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, isSilent: true));
      }

      expect(g.isColorBAt(9000000), !before,
          reason: 'exactly one swap from the single attack');
      expect(g.mode, GridMode.hold,
          reason: 'one attack must not start the machine');
    });

    test('15. flapping at the clarity boundary: max one transition in 4 s', () {
      // The input has to CROSS the threshold, not hover at it. The first
      // version jittered confidence between 0.35 and 0.40, where clarity never
      // cleanly reached either side, so the state was never going to move and
      // the assertion held with both sustain timers set to zero — an empty
      // test asserting the absence of something that could not happen.
      //
      // Here clarity is driven hard to both sides in 900 ms blocks: shorter
      // than the 2 s §4.1 asks for, so nothing may move, and long enough that
      // removing the timers makes it flap once a block.
      final g = _runSteady(bpm: 120, seconds: 20);
      expect(g.mode, GridMode.gridLock);

      final modes = <GridMode>[];
      final beatUs = (60000000 / 120).round();
      var nextBeatUs = 20000000;
      for (var t = 20000000; t < 28000000; t += 10 * _us) {
        final high = ((t - 20000000) ~/ 900000).isEven;
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: high ? 0.9 : 0.15,
          snrNorm: high ? 0.9 : 0.0,
          energy: 0.5,
          beatDetected: isBeat,
        ));
        modes.add(g.mode);
      }

      var transitions = 0;
      for (var i = 1; i < modes.length; i++) {
        if (modes[i] != modes[i - 1]) transitions++;
      }
      expect(transitions, lessThanOrEqualTo(1));
    });
  });

  // ── Rupture ───────────────────────────────────────────────────────────────

  group('rupture', () {
    test('16. cut 128 -> 174 with an energy gap: locks in <= 2 bars', () {
      final g = _runSteady(bpm: 128, seconds: 20);

      // 400 ms of silence, then a new tempo.
      for (var t = 20000000; t < 20400000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, energy: 0.0, isSilent: true));
      }
      _runSteady(bpm: 174, seconds: 20, startUs: 20400000, into: g);

      // Two bars at 174 BPM in 4/4 is 1.38 s. Allow the full 2 bars.
      final lockedBy = 20400000 + 1400000;
      expect(g.intervalUs! / (60000000 / 174 * g.strideBeats),
          closeTo(1.0, 0.02));

      final ivals = _intervals(_swapTimes(g, lockedBy, 40000000));
      final nominal = g.intervalUs!;
      final uneven =
          ivals.where((i) => (i - nominal).abs() > nominal * 0.1).toList();
      expect(uneven.length, 0,
          reason: 'after the re-lock every interval is even; nominal '
              '${nominal / 1000} ms, offenders '
              '${uneven.map((i) => i / 1000.0).toList()}, all '
              '${ivals.map((i) => i / 1000).toList()}');
    });

    test('17. an 800 ms spinback changes no epoch', () {
      final g = _runSteady(bpm: 128, seconds: 20);
      final epochBefore = g.epoch.id;

      // Beats decelerating and returning — disturbances under 1 s are ignored.
      var t = 20000000;
      var gap = (60000000 / 128).round();
      for (var k = 0; k < 8; k++) {
        _feed(g, GridInput(
          nowUs: t,
          bpm: 128,
          bpmConfidence: 0.4,
          energy: 0.6,
          beatDetected: true,
        ));
        gap = (gap * 1.35).round();
        t += gap;
        if (t > 20800000) break;
      }
      // A spinback returns to the SAME phase — that is what makes it a
      // disturbance and not a cut. Resume the beat stream in phase with the
      // grid, or the test measures an artificial discontinuity of its own
      // making rather than the spinback.
      final beatUs = (60000000 / 128).round();
      var resume = g.epoch.anchorUs;
      while (resume < 20800000) {
        resume += beatUs;
      }
      _runSteady(bpm: 128, seconds: 10, startUs: resume, into: g);

      expect(g.epoch.id, epochBefore);
    });

    test('18. one rupture sign alone does not trigger a rupture', () {
      final g = _runSteady(bpm: 128, seconds: 20);
      final intervalBefore = g.intervalUs!;
      final anchorBefore = g.anchorUs;

      // Energy gap only: no tempo change, no textural novelty.
      for (var t = 20000000; t < 20400000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, bpm: 128, bpmConfidence: 0.8));
      }
      _runSteady(bpm: 128, seconds: 5, startUs: 20400000, into: g);

      // Not "no new epoch": a phase nudge is a legitimate epoch change (§6.2)
      // and this test is about RUPTURE. What must not happen is the grid being
      // torn down — tempo reset, interval moved, anchor jumped.
      expect(g.intervalUs, intervalBefore, reason: 'needs two signs (§6.3)');
      expect(g.bpm, closeTo(128, 0.5));
      expect((g.anchorUs - anchorBefore).abs(), lessThan(g.intervalUs! ~/ 2),
          reason: 'a nudge, not a re-anchor');
    });
  });

  // ── Clock and lifecycle ───────────────────────────────────────────────────

  group('clock and lifecycle', () {
    test('19. a 10 s monotonic jump gives a new epoch, not a wild index', () {
      final g = _runSteady(bpm: 120, seconds: 20);
      final idBefore = g.epoch.id;

      // Device suspended: the next frame arrives 10 s later.
      _runSteady(bpm: 120, seconds: 5, startUs: 30000000, into: g);

      expect(g.epoch.id, greaterThan(idBefore));
      // Re-anchored rather than counting 10 s of phantom ticks: the new anchor
      // sits after the gap, not before it.
      expect(g.epoch.anchorUs, greaterThan(29000000));
    });

    test('20. a +/-30 ms clock slew never makes the index go backwards', () {
      final g = _runSteady(bpm: 120, seconds: 20);
      final rng = Random(11);
      final epochId = g.epoch.id;
      var last = g.swapIndexAt(20000000);
      var lastColorB = g.isColorBAt(20000000);
      var lastSwapUs = 20000000;
      final gaps = <int>[];

      for (var t = 20000000; t < 40000000; t += 50 * _us) {
        final skew = (rng.nextDouble() * 60000 - 30000).round();
        final idx = g.swapIndexAt(t + skew);
        expect(idx, greaterThanOrEqualTo(last));
        last = idx;

        // And what the viewer sees: the colour may not flip back and forth as
        // the query time jitters across a tick. A skewed sample either sees the
        // swap or does not; it never un-sees one.
        final b = g.isColorBAt(t + skew);
        if (b != lastColorB) {
          gaps.add(t - lastSwapUs);
          lastSwapUs = t;
          lastColorB = b;
        }
      }
      expect(gaps.length, greaterThan(15), reason: 'the grid stopped ticking');
      for (final gap in gaps) {
        expect(gap, greaterThanOrEqualTo(_wcagFloorUs),
            reason: 'a skewed sample produced a flicker');
      }
      // The index is only comparable inside one epoch; a re-anchor mid-test
      // would mean the assertion above compared two numbering schemes.
      expect(g.epoch.id, epochId);
    });

    test('21. a captureLatency change makes a new epoch and updates the lead',
        () {
      final g = _runSteady(bpm: 120, seconds: 20);
      final idBefore = g.epoch.id;
      final leadBefore = g.leadUs;

      // Bluetooth headphones connect: capture latency jumps 40 -> 180 ms.
      for (var t = 20000000; t < 22000000; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.85,
          energy: 0.6,
          beatDetected: t % 500000 < 10000,
          captureLatencyUs: 180000,
        ));
      }

      expect(g.leadUs, isNot(leadBefore));
      expect(g.epoch.id, greaterThan(idBefore));
    });
  });

  // ── Network ───────────────────────────────────────────────────────────────

  group('network', () {
    GridEpoch epochOf(int id, int anchorUs) => GridEpoch(
          id: id,
          anchorUs: anchorUs,
          intervalUs: 1000000,
          parity: 0,
          strideBeats: 2,
          bpm: 120,
          mode: GridMode.gridLock,
        );

    test('22. out-of-order epochs: the highest id wins', () {
      final g = GridEngine();
      g.applyEpoch(epochOf(5, 10000000));
      g.applyEpoch(epochOf(3, 99000000)); // stale, must be ignored
      expect(g.epoch.id, 5);
      expect(g.anchorUs, 10000000);

      g.applyEpoch(epochOf(6, 12000000));
      expect(g.epoch.id, 6);
      expect(g.anchorUs, 12000000);
    });

    test('23. a late joiner mid-epoch shows the right colour immediately', () {
      final host = GridEngine()..applyEpoch(epochOf(1, 10000000));
      final joiner = GridEngine();

      // Joins 7.5 intervals in.
      const joinUs = 17500000;
      joiner.applyEpoch(host.epoch);

      // Comparing the two engines alone proves nothing: they run the same code,
      // so any bug in it cancels out and the test agrees with itself. The
      // expectation is computed here, from the epoch the host sent.
      const anchorUs = 10000000;
      const intervalUs = 1000000;
      const wantIndex = (joinUs - anchorUs) ~/ intervalUs; // 7
      expect(wantIndex, 7);
      expect(joiner.swapIndexAt(joinUs), wantIndex);
      // parity 0, so index 7 is colour B.
      expect(joiner.epoch.isColorBAt(joinUs), isTrue);

      expect(joiner.swapIndexAt(joinUs), host.swapIndexAt(joinUs));
      expect(joiner.epoch.isColorBAt(joinUs), host.epoch.isColorBAt(joinUs));
    });

    test('24. host gone 15 s: same epoch continues, no visible jump', () {
      final client = GridEngine()..applyEpoch(epochOf(1, 10000000));
      final idBefore = client.epoch.id;

      // Nothing arrives for 15 s; local audio continues.
      _runSteady(bpm: 120, seconds: 15, startUs: 20000000, into: client);

      final ivals = _intervals(_swapTimes(client, 20000000, 35000000));
      final nominal = 1000000;
      for (final i in ivals) {
        expect((i - nominal).abs(), lessThan(nominal * 0.25),
            reason: 'a jump would be visible as an uneven interval');
      }
      // It may take over locally, but only by minting a new epoch.
      expect(client.epoch.id, greaterThanOrEqualTo(idBefore));
    });

    test('25. agreement follows the clock residual, not the raw skew', () {
      // The 99 % figure in the spec was unreachable and the arithmetic says so:
      // two devices whose clocks differ by d disagree about the colour for
      // exactly d/interval of the time. At 80 ms of UNCORRECTED skew on a
      // 1000 ms grid that is 8 %, so 92 % agreement, and no implementation can
      // do better. 99 % would need an interval over 8 s.
      //
      // The number only makes sense once ClockSync has done its job. §8 promises
      // that, so the test models it: 80 ms is the raw skew, the residual after
      // correction is the §7.1 budget of 20 ms, and the claim is DERIVED from
      // the residual rather than prescribed.
      const residualUs = 20000; // §7.1 budget
      const shortestIntervalUs = 667000; // §5.1, the worst case
      final expected = 1.0 - residualUs / shortestIntervalUs; // 0.970

      final a = GridEngine()
        ..applyEpoch(const GridEpoch(
          id: 1,
          anchorUs: 10000000,
          intervalUs: shortestIntervalUs,
          parity: 0,
          strideBeats: 2,
          bpm: 180,
          mode: GridMode.gridLock,
        ));
      final b = GridEngine()..applyEpoch(a.epoch);

      var agree = 0;
      var total = 0;
      for (var tt = 10000000; tt < 70000000; tt += _us) {
        total++;
        if (a.isColorBAt(tt) == b.isColorBAt(tt + residualUs)) agree++;
      }
      expect(agree / total, greaterThanOrEqualTo(expected - 0.001));

      // And the same number §13 sets as the spread_pct target, reached from the
      // other side: 20 ms of residual and > 97 % of devices on the same colour
      // are one requirement written twice. Neither may be changed alone.
      expect(expected, greaterThan(0.97));

      // Secondary, documenting the property rather than hiding it: without
      // clock correction the agreement is exactly 1 - 80/1000.
      final c = GridEngine()
        ..applyEpoch(const GridEpoch(
          id: 1,
          anchorUs: 10000000,
          intervalUs: 1000000,
          parity: 0,
          strideBeats: 2,
          bpm: 120,
          mode: GridMode.gridLock,
        ));
      final d = GridEngine()..applyEpoch(c.epoch);
      var rawAgree = 0;
      var rawTotal = 0;
      for (var tt = 10000000; tt < 70000000; tt += _us) {
        rawTotal++;
        if (c.isColorBAt(tt) == d.isColorBAt(tt + 80000)) rawAgree++;
      }
      expect(rawAgree / rawTotal, closeTo(0.92, 0.005));
    });
  });

  // ── Safety ────────────────────────────────────────────────────────────────

  group('safety', () {
    test('26. a blocked swap costs one doubled interval and no catch-up', () {
      final g = _runSteady(bpm: 120, seconds: 30);
      final swaps = _swapTimes(g, 10000000, 30000000);
      final nominal = g.intervalUs!;

      // The limiter withholds one swap; the index keeps running, so the next
      // one lands on the grid rather than immediately after the block.
      final blockedAt = swaps[5];
      final next = g.epoch.nextSwapUs(blockedAt)!;
      expect(next - blockedAt, closeTo(nominal.toDouble(), nominal * 0.02));

      // No interval anywhere may be shorter than the absolute floor — the
      // shape a catch-up would take.
      for (final i in _intervals(swaps)) {
        expect(i, greaterThanOrEqualTo(_wcagFloorUs));
      }
    });

    // The two palettes allowed over the luminance-gap ceiling, and the only
    // ones. Mono has been exempt since 2026-09-14 — the app's two neutrals are
    // the point of that palette. Electric joined it with the matte set on
    // 2026-09-28, by the owner's decision, at dL 0.575.
    //
    // Nothing else may be added here without the owner saying so in the
    // changelog: an exemption that spreads is not an exemption, it is a deleted
    // rule, which is what test 27b is for.
    const dLExempt = <ColorPalette>[
      ColorPalette.monochrome,
      ColorPalette.prestige,
    ];

    test('27b. only the named palettes are over the luminance ceiling', () {
      final exempt = <ColorPalette>[];
      for (final e in paletteColors.entries) {
        if (e.key == ColorPalette.custom) continue;
        final dL = (FlashLimiter.relativeLuminance(e.value[0]) -
                FlashLimiter.relativeLuminance(e.value[1]))
            .abs();
        if (dL > 0.45) exempt.add(e.key);
      }
      expect(exempt, dLExempt,
          reason: 'palettes over the ceiling: $exempt');
    });

    test('27. every palette: dL <= 0.45 unless exempt, R/(R+G+B) < 0.8', () {
      // Not a GridEngine test — a product constraint that the grid cannot
      // rescue.
      //
      // §11.3's HSV-value floor of 0.85 is GONE, by the owner's decision of
      // 2026-09-28: the shipped set is matte and every colour in it sits under
      // that floor. It was a taste rule — it stopped palettes from looking
      // washed out — and the taste changed.
      //
      // What is asserted here is what protects the viewer rather than the look:
      // the saturated-red ratio, and the luminance gap outside the two named
      // exemptions. The rest of the protection is elsewhere and was not
      // touched — invariant 2 keeps swaps at least 334 ms apart, which is WCAG
      // 2.3.1's three-per-second boundary, and §11.4 halves it again for
      // anyone who asks.
      for (final entry in paletteColors.entries) {
        if (entry.key == ColorPalette.custom) continue;
        final a = entry.value[0];
        final b = entry.value[1];
        if (!dLExempt.contains(entry.key)) {
          final dL = (FlashLimiter.relativeLuminance(a) -
                  FlashLimiter.relativeLuminance(b))
              .abs();
          expect(dL, lessThanOrEqualTo(0.45), reason: '${entry.key.name} dL');
        }
        for (final c in <Color>[a, b]) {
          expect(FlashLimiter.isSaturatedRed(c), isFalse,
              reason: '${entry.key.name} saturated red');
        }
      }
    });

    test('28. reduced flashing: same epoch, swaps on every second tick', () {
      final normal = _runSteady(bpm: 120, seconds: 30);
      final reduced = GridEngine()..reducedFlashing = true;
      _runSteady(bpm: 120, seconds: 30, into: reduced);

      // Same grid…
      expect(reduced.intervalUs, normal.intervalUs);
      expect(reduced.epoch.anchorUs, normal.epoch.anchorUs);
      // …half the swaps, so the device stays in step with the crowd.
      final n = _swapTimes(normal, 10000000, 30000000).length;
      final r = _swapTimes(reduced, 10000000, 30000000).length;
      expect(r, closeTo(n / 2, 1));
    });
  });

  // ── Mechanism tests ───────────────────────────────────────────────────────
  //
  // NOT acceptance criteria (§14 keeps those to the 30 above, and they assert
  // about what the viewer sees). These exist because of §14.-1: every mechanism
  // has to fall over when it is broken, and a mutation sweep found sixteen that
  // did not. Each test below names the mutation it answers.
  //
  // A mechanism with no test here is either covered above or should not exist.

  group('mechanism', () {
    test('the floor is 334 ms, and this is where that number lives', () {
      // The property test used to read its threshold from the constant it was
      // checking, so lowering the floor to 1 ms moved the assertion with it and
      // nothing failed. The number is WCAG 2.3.1's, not the code's.
      expect(GridEngine.kAbsMinIntervalUs, _wcagFloorUs);
    });

    test('an attack that is not isolated does not swap while HOLD is settling',
        () {
      // The isolation rule (§4.2) only bites in one window: HOLD has just been
      // entered, so the minimum dwell blocks promotion to ATTACK, and a second
      // attack arrives before the 2 s isolation window has cleared. Everywhere
      // else the promotion path reaches the same answer, which is why a
      // mutation that made every attack isolated killed nothing.
      final g = _runSteady(bpm: 120, seconds: 10);
      // 1.6 s of silence -> HOLD, and the dwell timer restarts there.
      var t = 10000000;
      for (; t < 11700000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, isSilent: true));
      }
      expect(g.mode, GridMode.hold);
      final swapsBefore = _swapTimes(g, 0, t).length;

      // Two attacks 150 ms apart, both inside HOLD's 500 ms dwell.
      for (final at in <int>[t + 100 * _us, t + 250 * _us]) {
        for (; t <= at; t += 10 * _us) {
          _feed(g, GridInput(
            nowUs: t,
            energy: 0.5,
            attackDetected: t == at,
          ));
        }
      }
      for (; t < 12500000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, energy: 0.5));
      }

      expect(_swapTimes(g, 0, t).length - swapsBefore, 1,
          reason: 'the second attack was not isolated and must not swap');
    });

    test('the minimum dwell holds a state past the point its exit is legal',
        () {
      // ATTACK dwells 4 s; its exit needs confidence and four coherent IOIs,
      // which a clean 120 BPM stream supplies in about 2 s. So there is a
      // window where the exit condition is satisfied and the state must not
      // move anyway — the whole content of §4.1's dwell, and no acceptance test
      // noticed when every dwell was set to zero.
      //
      // Measured from ENTERING the state, which is why aiming this at
      // GRID_LOCK does not work: by the time clarity drops, the 4 s are long
      // spent.
      final g = GridEngine();
      var t = 0;
      for (final at in <int>[500000, 1500000]) {
        for (; t <= at; t += 10 * _us) {
          _feed(g, GridInput(nowUs: t, energy: 0.5, attackDetected: t == at));
        }
      }
      expect(g.mode, GridMode.attack);
      final enteredUs = t;

      final beatUs = (60000000 / 120).round();
      var nextBeatUs = t;
      GridMode runTo(int untilUs) {
        for (; t < untilUs; t += 10 * _us) {
          final isBeat = t >= nextBeatUs;
          if (isBeat) nextBeatUs += beatUs;
          _feed(g, GridInput(
            nowUs: t,
            bpm: 120,
            bpmConfidence: 0.9,
            snrNorm: 0.8,
            energy: 0.6,
            beatDetected: isBeat,
          ));
        }
        return g.mode;
      }

      // Coherent and confident well before this, but the dwell runs to +4 s.
      expect(runTo(enteredUs + 3500000), GridMode.attack,
          reason: 'left before the dwell was up');
      expect(runTo(enteredUs + 6000000), GridMode.gridLock,
          reason: 'never left at all');
    });

    test('a clarity excursion shorter than 2 s moves nothing, either way', () {
      // §4.1 asks for the clarity threshold to be crossed and HELD for 2 s in
      // both directions. Test 15 asserts the consequence — no flapping — but it
      // jitters around the boundary, where the state was never going to move,
      // so setting both timers to zero left it green. The timers need the
      // clean excursion neither test provides.
      final beatUs = (60000000 / 120).round();
      var nextBeatUs = 0;

      GridEngine g = _runSteady(bpm: 120, seconds: 20);
      expect(g.mode, GridMode.gridLock);
      nextBeatUs = 20000000;

      void run(int fromUs, int toUs, {required double conf}) {
        for (var t = fromUs; t < toUs; t += 10 * _us) {
          final isBeat = t >= nextBeatUs;
          if (isBeat) nextBeatUs += beatUs;
          _feed(g, GridInput(
            nowUs: t,
            bpm: 120,
            bpmConfidence: conf,
            snrNorm: conf > 0.5 ? 0.8 : 0.0,
            energy: 0.6,
            beatDetected: isBeat,
          ));
        }
      }

      // 1.5 s of low clarity, then back: the grid must not have left LOCK.
      run(20000000, 21500000, conf: 0.2);
      expect(g.mode, GridMode.gridLock, reason: 'left on a 1.5 s dip');
      run(21500000, 24000000, conf: 0.9);
      expect(g.mode, GridMode.gridLock);

      // 2.5 s of it, and it does leave. Without this the first claim holds for
      // a grid that never coasts at all.
      run(24000000, 26600000, conf: 0.2);
      expect(g.mode, GridMode.gridCoast, reason: 'never left at all');

      // Coming back is symmetric: 1.5 s of clarity is not a re-lock, 2.5 s is.
      // The COAST dwell is 2 s, so this starts after that has elapsed.
      run(26600000, 28700000, conf: 0.2);
      run(28700000, 30200000, conf: 0.9);
      expect(g.mode, GridMode.gridCoast, reason: 're-locked on a 1.5 s spell');
      run(30200000, 32000000, conf: 0.9);
      expect(g.mode, GridMode.gridLock, reason: 'never re-locked at all');
    });

    test('a nudged anchor crossing a beat boundary is not an alignment error',
        () {
      // §15.25: the beat index of an EVENT is rounded, not floored. With floor,
      // a 40 ms nudge that carries the anchor across a beat boundary flips
      // posInStride and the alignment check reports a whole beat of error on a
      // grid that did not move. 9b stopped catching this once the anchor
      // started landing on a beat, so it gets its own test.
      final g = _runWithAccents(
        bpm: 120,
        seconds: 20,
        strength: (i) => i.isEven ? 0.9 : 0.3,
        withBar: true,
        meter: Meter.fourFour,
      );
      expect(g.strideBeats, 2);

      // Shift the stream 60 ms EARLY, so the grid is late and each beat sits at
      // roughly 0.88 of a grid beat after the anchor. That is the fraction
      // where floor and round disagree: floor calls the beat the previous one,
      // round calls it the next, and at stride 2 the two answers have opposite
      // parity. A late shift puts the fraction near 0.12, where both agree and
      // the bug is invisible — which is why the first version of this test
      // survived the mutation.
      //
      // The bar labelling is continuous across the shift: nothing has actually
      // moved relative to the bar, so any alignment fix here is spurious.
      final anchors = <int>[];
      var prev = g.epoch.anchorUs;
      final beatUs = (60000000 / 120).round();
      var nextBeatUs = 20000000 - 60 * _us;
      var beatIndex = 40;
      for (var t = 20000000; t < 45000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
          beatStrength: isBeat ? (beatIndex.isEven ? 0.9 : 0.3) : 0,
          beatInBar: isBeat ? beatIndex % 4 : null,
          meter: Meter.fourFour,
        ));
        if (isBeat) beatIndex++;
        if (g.epoch.anchorUs != prev) {
          anchors.add((g.epoch.anchorUs - prev).abs());
          prev = g.epoch.anchorUs;
        }
      }

      // Every anchor move is a nudge. A whole-beat jump is an alignment fix,
      // and there is nothing here to align: the accents never moved.
      for (final d in anchors) {
        expect(d, lessThan(beatUs ~/ 2),
            reason: 'a $d us jump is an alignment fix, not a nudge');
      }
    });

    test('incoherent IOIs do not reach the grid, however confident the tempo',
        () {
      // §4.1 asks for four consecutive IOIs inside +/-12 % of their median
      // BEFORE locking. Confidence alone is not evidence of a pulse.
      // A deterministic limp, not a random one: over 30 s of random IOIs four
      // consecutive ones land inside 12 % of their median by chance, and the
      // grid locks for a correct reason. 350 / 800 alternating never does.
      final g = GridEngine();
      var nextBeatUs = 0;
      var longBeat = false;
      for (var t = 0; t < 30000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) {
          nextBeatUs += longBeat ? 800000 : 350000;
          longBeat = !longBeat;
        }
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.9,
          snrNorm: 0.9,
          energy: 0.6,
          beatDetected: isBeat,
        ));
      }
      expect(g.mode, isNot(GridMode.gridLock));
    });

    test('silence for 1.5 s reaches HOLD from any state', () {
      final g = _runSteady(bpm: 120, seconds: 20);
      expect(g.mode, GridMode.gridLock);
      for (var t = 20000000; t < 22000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, isSilent: true));
      }
      expect(g.mode, GridMode.hold);
    });

    test('two attacks more than 3 s apart do not start the machine', () {
      // §4.2: the first attack out of HOLD swaps a colour but does not spin
      // the state machine up. A second within 3 s does. Two coughs a minute
      // apart are two coughs.
      final g = GridEngine();
      var t = 0;
      for (final at in <int>[1000000, 6000000]) {
        for (; t <= at; t += 10 * _us) {
          _feed(g, GridInput(
            nowUs: t,
            energy: 0.5,
            attackDetected: t == at,
          ));
        }
      }
      for (; t < 7000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, energy: 0.5));
      }
      expect(g.mode, GridMode.hold);
    });

    test('the density guard holds between its two thresholds', () {
      // Entry above 3/s, exit below 1.5/s. At 2/s — between them — a latched
      // guard must stay latched, or the state machine flaps and every
      // promotion costs a visible swap (§4.3).
      final g = GridEngine();
      var t = 0;
      // 6/s for 4 s: latches.
      for (; t < 4000000; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          energy: 0.6,
          attackDetected: t % 167000 < 10000,
        ));
      }
      expect(g.mode, GridMode.hold);
      final swapsBefore = _swapTimes(g, 0, t).length;

      // 2/s for 6 s: between the thresholds, so nothing is released.
      for (; t < 10000000; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          energy: 0.6,
          attackDetected: t % 500000 < 10000,
        ));
      }
      expect(g.mode, GridMode.hold);
      expect(_swapTimes(g, 0, t).length, swapsBefore,
          reason: 'the guard released between its thresholds');
    });

    test('4/4 above 200 BPM reaches stride 4, not stride 2', () {
      // §5.1: the smallest stride that clears the minimum interval. At 210 BPM
      // the beat is 286 ms, so stride 2 is 571 ms — under the 600 ms floor —
      // and only stride 4 clears it. The 4 has to be in the set.
      final g = _runSteady(bpm: 210, seconds: 30, meter: Meter.fourFour);
      expect(g.strideBeats, 4);
      expect(g.intervalUs, closeTo(4 * 60000000 / 210, 5000));
    });

    test('a tempo outside 40-220 BPM moves nothing (§5.3)', () {
      final g = _runSteady(bpm: 120, seconds: 20);
      final before = g.epoch;
      for (var t = 20000000; t < 30000000; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          bpm: 300,
          bpmConfidence: 0.9,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: t % 200000 < 10000,
        ));
      }
      expect(g.intervalUs, before.intervalUs);
      expect(g.strideBeats, before.strideBeats);
    });

    test('clarity is 0.45*conf + 0.25*snr + 0.30*phaseAgreement (§4.0)', () {
      // The weights are published in the spec and quoted in telemetry. Pin
      // them: a silent re-weighting would move every state threshold at once.
      final g = GridEngine();
      _feed(g, const GridInput(nowUs: 0, bpmConfidence: 1.0, snrNorm: 0.0));
      // No phase history yet -> |e| = 0.5 -> phaseAgreement = 0.
      expect(g.clarity, closeTo(0.45, 0.001));

      final h = GridEngine();
      _feed(h, const GridInput(nowUs: 0, bpmConfidence: 0.0, snrNorm: 1.0));
      expect(h.clarity, closeTo(0.25, 0.001));
    });

    // Rewritten 2026-09-13 on the same distinction as 11a/11b. The old
    // criterion read "never falls back to HOLD", full stop, which makes a
    // grid tick into an empty room forever.

    test('STALE WITH hits keeps running — it does not fall to HOLD', () {
      final g = GridEngine()
        ..applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': 3500});
      _runSteady(bpm: 120, seconds: 20, into: g);
      const beatUs = 500000;
      var nextBeatUs = 20000000;
      for (var t = 20000000; t < 60000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.2,
          snrNorm: 0.0,
          energy: 0.5,
          beatDetected: isBeat,
        ));
      }
      expect(g.mode, GridMode.gridCoastStale);
    });

    test('STALE WITHOUT hits falls to HOLD', () {
      final g = GridEngine()
        ..applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': 3500});
      _runSteady(bpm: 120, seconds: 20, into: g);
      for (var t = 20000000; t < 60000000; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.2,
          snrNorm: 0.0,
          energy: 0.5,
        ));
      }
      expect(g.mode, GridMode.hold,
          reason: 'a stale grid with nothing hitting it is not coasting, '
              'it is ticking into an empty room');
    });

    test('a hard re-anchor waits 2 s after the tempo becomes trustworthy', () {
      // §6.2. The 8-beat window usually satisfies this on its own — seven
      // intervals at 220 BPM is 1.91 s — so the gate only bites when the first
      // beat lands on the same frame confidence returns, at the top of the
      // tempo range. Narrow, and real: it is the shape of a beat arriving at
      // the instant a detector re-acquires.
      const beatUs = 272727; // 220 BPM, the fastest §5.3 allows
      final g = _runSteady(bpm: 220, seconds: 20);
      expect(g.strideBeats, 2);

      // The moment confidence returns has to be BOTH a frame and half a beat
      // off the grid, or the error is some other fraction and §6.2 nudges
      // instead of re-anchoring — which is a different mechanism and would make
      // this test about nothing.
      final anchorUs = g.epoch.anchorUs;
      var t0 = 23000000;
      while (((t0 - anchorUs) % beatUs - beatUs ~/ 2).abs() > 4000) {
        t0 += 10 * _us;
      }

      // Untrustworthy tempo up to there clears the window and the confidence
      // timer together, so both restart at t0.
      for (var t = 20000000; t < t0; t += 10 * _us) {
        _feed(g, GridInput(
          nowUs: t,
          bpm: 220,
          bpmConfidence: 0.3,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: t % beatUs < 10 * _us,
        ));
      }

      final anchorBefore = g.epoch.anchorUs;
      var nextBeatUs = t0;
      var movedAtUs = -1;
      for (var t = t0; t < t0 + 4000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 220,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
        ));
        if (movedAtUs < 0 && g.epoch.anchorUs != anchorBefore) movedAtUs = t;
      }

      expect(movedAtUs, greaterThanOrEqualTo(t0 + 2000000),
          reason: 'the window filled at 1.91 s and nothing held it back');
      expect(movedAtUs, lessThan(t0 + 3000000), reason: 'never corrected');
    });

    test('a pending epoch reports the OLD last swap for times before its anchor',
        () {
      // carriedLastSwapUs. Without it, `lastSwapUsAt` answers a question about
      // a time the epoch did not cover by extending itself backwards, and the
      // floor in _newEpoch is then measured against a swap that never happened.
      const e = GridEpoch(
        id: 2,
        anchorUs: 10000000,
        intervalUs: 1000000,
        parity: 0,
        strideBeats: 1,
        bpm: 60,
        mode: GridMode.gridLock,
        carriedLastSwapUs: 9400000,
      );
      expect(e.lastSwapUsAt(9900000), 9400000);
      expect(e.lastSwapUsAt(10000000), 10000000);
      expect(e.lastSwapUsAt(10500000), 10000000);
    });

    test('a tempo RAMP: the grid follows the music, and says so by moving', () {
      // cv = 0.000 on a perfectly periodic click does not prove the grid
      // follows the music. It proves it free-wheels. The phase corrector is
      // INACTIVE in that run, and a mechanism that never runs is not tested —
      // §14.-1a, one level up from a single test.
      //
      // So: 120 -> 124 BPM, linear, over 60 s. Measured on this input, with the
      // epoch events split by kind:
      //   mints 2   metadata refreshes 6   nudges 12   (21 epoch ids in 60 s)
      //   final 123.673 bpm, interval 978 ms, cv 0.019, intervals 940..1000 ms
      //   largest single correction 39 945 us against its own cap of 39 929
      //
      // A grid that ignored the ramp would end at 120.000 with cv 0.000, and
      // every claim below is chosen to fail in that case.
      final g = GridEngine();
      final epochIds = <int>[];
      var phase = 0.0;
      var nextBeat = 1.0;
      const dtS = 0.01;
      const seconds = 60;
      for (var i = 0; i * dtS < seconds; i++) {
        final tS = i * dtS;
        final bpm = 120.0 + 4.0 * tS / seconds;
        phase += bpm / 60.0 * dtS;
        var isBeat = false;
        if (phase >= nextBeat) {
          isBeat = true;
          nextBeat += 1.0;
        }
        final tUs = (tS * 1000000).round();
        // Through `_feed`, which BISECTS the swap instant. Reading the frame it
        // was noticed in quantises every interval to 10 ms, and a 4 % cap on a
        // 1 s interval is 40 — a claim about the cap cannot be made with 10 ms
        // of noise in the measurement.
        _feed(g, GridInput(
          nowUs: tUs,
          bpm: bpm,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
        ));
        if (epochIds.isEmpty || epochIds.last != g.epoch.id) {
          epochIds.add(g.epoch.id);
        }
      }

      // 1. It followed. The band is the engine's own 2 % interval tolerance,
      // because that is what it is allowed to sit still inside.
      final trueFinalUs = 2 * 60000000 / 124.0;
      expect(g.intervalUs! / trueFinalUs, closeTo(1.0, 0.02),
          reason: 'grid interval ${g.intervalUs} us against ${trueFinalUs.round()}');

      // 2. It moved WITH the music, which a free-wheeling grid cannot fake: the
      // second half of the ramp is faster than the first.
      final locked = _swapTimes(g, 10000000, seconds * 1000000);
      final ivals = _intervals(locked);
      int median(List<int> xs) {
        final ys = List<int>.from(xs)..sort();
        return ys[ys.length ~/ 2];
      }

      final early = median(_intervals(_swapTimes(g, 10000000, 30000000)));
      final late =
          median(_intervals(_swapTimes(g, 40000000, seconds * 1000000)));
      expect(late, lessThan(early - 10000),
          reason: 'early median ${early / 1000} ms, late ${late / 1000} ms — '
              'the grid did not speed up with the music');

      // 3. Still even. The target is the owner's 0.03, and the floor of ZERO is
      // as much a failure as a high value: on a moving input, zero means the
      // corrector never ran.
      final mean = ivals.reduce((a, b) => a + b) / ivals.length;
      var sq = 0.0;
      for (final i in ivals) {
        sq += (i - mean) * (i - mean);
      }
      final cv = sqrt(sq / ivals.length) / mean;
      expect(cv, lessThanOrEqualTo(0.03), reason: 'cv $cv');
      expect(cv, greaterThan(0.0), reason: 'cv is exactly 0 on a MOVING input: '
          'the grid is free-wheeling, not following');

      // 4. No correction beyond the mechanism's own cap. Measured against the
      // LOCAL nominal, not against the mean: the nominal itself shrinks by 32 ms
      // across this ramp, so a mean taken over the whole run calls the last
      // intervals corrections when they are simply the new tempo. The running
      // median of five neighbours tracks the ramp and ignores single
      // corrections, which is exactly the quantity a cap is defined against.
      //
      // The 5 ms slack is the frame: swaps are observed at 10 ms frames here,
      // so an interval can read half a frame either side of its true length.
      for (var k = 0; k < ivals.length; k++) {
        final lo = max(0, k - 2);
        final hi = min(ivals.length, k + 3);
        final nominal = median(ivals.sublist(lo, hi));
        final bound =
            (nominal * (1 - GridEngine.kPhaseCorrFrac)).round() - 1000;
        expect(ivals[k], greaterThanOrEqualTo(bound),
            reason: 'interval ${ivals[k] / 1000} ms against a local nominal of '
                '${nominal / 1000} ms and a 4 % cap');
        expect(ivals[k], greaterThanOrEqualTo(_wcagFloorUs));
      }

      // 5. A ramp may mint epochs. It may not mint one per frame: 6000 frames
      // went by, and 21 epoch ids came out of them.
      expect(epochIds.length, lessThan(60),
          reason: '${epochIds.length} epoch ids in $seconds s');
    });

    test('a hi-hat on eighths does not put the grid into HOLD', () {
      // The grid eats beat CANDIDATES, not every attack (owner, 14. 9. 2026).
      //
      // A hi-hat is a real transient and it does not move where the beat is.
      // Counted as one, it doubles the attack rate straight through the 3/s
      // density guard: measured on the golden click with hats, the engine sat
      // in HOLD for 98 % of the track and the only swaps in the whole piece
      // fell inside the breakdown, where the hats stop. The show ran exactly
      // when the music was absent.
      //
      // 120 BPM, kick on every beat, hat on every eighth: 4 attacks a second
      // against a guard that trips at 3.
      final g = GridEngine();
      const beatUs = 500000;
      var nextBeatUs = 0;
      var nextHatUs = 250000;
      for (var t = 0; t < 30000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        final isHat = t >= nextHatUs;
        if (isHat) nextHatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
          attackDetected: isBeat || isHat,
        ));
      }

      expect(g.mode, GridMode.gridLock,
          reason: 'the hats held the grid in ${g.mode.name}');
      // And it runs at the tempo, not at the hat rate.
      expect(g.intervalUs, isNotNull);
      expect(g.intervalUs! / 1000000, closeTo(1.0, 0.02));
      final swaps = _swapTimes(g, 10000000, 30000000);
      expect(swaps.length, greaterThan(15),
          reason: '${swaps.length} swaps in 20 s, expected ~20');
    });

    test('a NOISY tempo estimate still follows a cut', () {
      // The evidence rule used to ask for two beats of the SAME answer, within
      // 1 %. On a real estimate that never happens: on Paint It Black the
      // standard deviation of the tempo estimate was 8.4 BPM, about 6 %, so two
      // consecutive frames agreeing inside 1 % is a coin toss. A rule waiting
      // for that collects nothing and mints nothing — the opposite failure to
      // the bias it was protecting against, and invisible on a click.
      //
      // Measured with that rule, this input: the grid sat at 991 808 us — 121
      // BPM — for the whole 30 s after a cut to 140, 15.7 % off the music. With
      // the median of the window it ends at 854 168 us, 0.3 % off.
      final rng = Random(11);
      double gauss() {
        final u1 = rng.nextDouble().clamp(1e-9, 1.0);
        return sqrt(-2 * log(u1)) * cos(2 * pi * rng.nextDouble());
      }

      final g = GridEngine();
      var phase = 0.0;
      var nextBeat = 1.0;
      const dtS = 0.01;
      const sdBpm = 8.4;
      for (var i = 0; i * dtS < 60.0; i++) {
        final tS = i * dtS;
        final trueBpm = tS < 30.0 ? 120.0 : 140.0;
        phase += trueBpm / 60.0 * dtS;
        var isBeat = false;
        if (phase >= nextBeat) {
          isBeat = true;
          nextBeat += 1.0;
        }
        _feed(g, GridInput(
          nowUs: (tS * 1000000).round(),
          // The BEATS are true; the TEMPO ESTIMATE is noisy. That is what a
          // detector does: it finds the beat and argues about the tempo.
          bpm: (trueBpm + sdBpm * gauss()).clamp(60.0, 200.0),
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
        ));
      }

      final trueUs = 2 * 60000000 / 140.0;
      expect(g.intervalUs! / trueUs, closeTo(1.0, 0.01),
          reason: 'after a cut to 140 BPM under a 6 % noisy estimate the grid '
              'runs at ${g.intervalUs} us against ${trueUs.round()}');
      // And it did not pay for it with a storm of epochs.
      expect(g.epoch.id, lessThan(80), reason: '${g.epoch.id} epochs in 60 s');
    });

    test('a forward phase correction never re-fires a tick that already fired',
        () {
      // Invariant 2, from the one direction nothing was watching. §6.2 blocks a
      // correction that lands just BEFORE a tick; a forward shift bigger than
      // the time since the LAST tick drags that tick back into the future, the
      // colour un-swaps and swaps again. Measured on the golden click: two
      // changes 693 us apart and a third 25 ms later, with `under 334 ms` at 2.
      // The beats DRIFT against the grid — 125 BPM arriving while the estimate
      // still says 120 — so the phase error grows to the cap and the
      // corrections walk through every offset relative to a tick, including the
      // one just after it. A constant lateness cannot do this: it ties the size
      // of the correction to the distance from the tick, and the bad case is
      // exactly where those two come apart.
      final g = _runSteady(bpm: 120, seconds: 10);
      const driftedBeatUs = 480000; // 125 BPM
      var nextBeatUs = 10000000;
      for (var t = 10000000; t < 60000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += driftedBeatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.9,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
        ));
      }
      final swaps = _swapTimes(g, 10000000, 60000000);
      for (final i in _intervals(swaps)) {
        expect(i, greaterThanOrEqualTo(_wcagFloorUs),
            reason: '${i / 1000} ms between two swaps');
      }
    });

    test('ramp then HOLD: the residual is bounded by the tolerance band', () {
      // +1.1 % at the end of a ramp is either LAG — the tracker trailing while
      // the tempo moves, harmless — or BIAS, a standing error that a long mix
      // keeps paying for. The two look identical until the music stops moving.
      //
      // Measured: 120 -> 124 over 60 s, then 124 HELD for 20 s. With the old
      // 2 % tolerance the grid sat at 978 218 us against a true 967 742 for the
      // whole hold and never converged: BIAS, and the phase corrector hid it by
      // nudging every fourth interval. The band is the bias — a grid inside it
      // is never asked to move — so the band is the number that has to be
      // small, and the evidence rule (§3.1.0-b) is what makes a small one
      // affordable. At 0.5 % the same hold measures +0.13 %.
      final g = GridEngine();
      var phase = 0.0;
      var nextBeat = 1.0;
      const dtS = 0.01;
      const rampS = 60.0;
      const holdS = 20.0;
      for (var i = 0; i * dtS < rampS + holdS; i++) {
        final tS = i * dtS;
        final bpm = tS < rampS ? 120.0 + 4.0 * tS / rampS : 124.0;
        phase += bpm / 60.0 * dtS;
        var isBeat = false;
        if (phase >= nextBeat) {
          isBeat = true;
          nextBeat += 1.0;
        }
        _feed(g, GridInput(
          nowUs: (tS * 1000000).round(),
          bpm: bpm,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
        ));
      }

      // The bound is written out, NOT read from `kIntervalToleranceFrac`: a
      // test that takes its threshold from the constant it is checking asserts
      // x <= x, and widening the band back to 2 % would widen the test with it
      // and stay green. 0.5 % of a second is 5 ms, which is under one frame of
      // the pipeline — small enough that a long mix cannot accumulate anything
      // a listener could point at.
      const requiredFrac = 0.005;
      final trueUs = 2 * 60000000 / 124.0;
      final err = (g.intervalUs! - trueUs).abs() / trueUs;
      expect(err, lessThanOrEqualTo(requiredFrac),
          reason: 'after 20 s of a HELD tempo the grid runs at '
              '${g.intervalUs} us against ${trueUs.round()} — '
              '${(100 * err).toStringAsFixed(2)} % off');
      // And the band the engine ships with cannot exceed what this test
      // requires, or the next run is inside the band and outside the claim.
      expect(GridEngine.kIntervalToleranceFrac, lessThanOrEqualTo(requiredFrac));
    });

    test('the start-up runs at the same rate as the grid that follows', () {
      // Criterion 2b. ATTACK swaps on events and the grid swaps on ticks, so
      // the two are never averaged together — but the viewer sees one show, and
      // a handover from 2.2 swaps a second to 1.0 is a visible settling down at
      // the moment nobody should notice anything. Measured on the golden click
      // before this rule: attack 2.21/s against grid 1.00/s, and the first grid
      // tick 334 ms after the last attack swap.
      //
      // 120 BPM with an attack on every beat: the grid will run at stride 2,
      // one swap a second, so the start-up may not run faster than that either.
      final g = GridEngine();
      const beatUs = 500000;
      var nextBeatUs = 0;
      for (var t = 0; t < 12000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
          attackDetected: isBeat,
        ));
      }

      final swaps = _swapTimes(g, 0, 12000000);
      expect(swaps.length, greaterThan(4), reason: 'nothing happened at all');
      // Every interval, start-up and grid alike, at the grid's own pace. The
      // bound is the comfortable interval less one phase correction, not the
      // 334 ms floor: the floor is what the law allows, not what the eye
      // accepts.
      final bound =
          (1000000 * (1 - GridEngine.kPhaseCorrFrac)).round();
      for (final i in _intervals(swaps)) {
        expect(i, greaterThanOrEqualTo(bound),
            reason: 'interval ${i / 1000} ms, comfortable band 1000 ms');
      }
    });

    test('an epoch that never ticks cannot hand out a tick, or an anchor, days '
        'away', () {
      // Measured on test/audio/goldens/click120_kick: after the engine entered
      // gridLock at 5.098 s it made 0 swaps out of an expected ~55, because
      // every periodic mint asked for a healthy anchor and the snap in
      // `_newEpoch` -- "land on a tick of the outgoing epoch" -- moved it
      // 1 099 511.6 s, or 12.7 days, into the future. The outgoing epoch was
      // the ATTACK one-shot, whose interval is the value that MEANS "this one
      // never ticks again"; the arithmetic cannot tell a marker from a number
      // and returned anchor + 2^40 us.
      //
      // The assertion is about the viewer: a grid that swaps. The anchor bound
      // is here too because that is the quantity that failed, by a factor of
      // 550 000.
      final g = GridEngine();
      const beatUs = 500000; // 120 BPM
      var nextBeatUs = 0;
      for (var t = 0; t < 30000000; t += 10 * _us) {
        final isBeat = t >= nextBeatUs;
        if (isBeat) nextBeatUs += beatUs;
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.85,
          snrNorm: 0.8,
          energy: 0.6,
          beatDetected: isBeat,
          // Two attacks a second, which is what a kick on every beat is and
          // half of the density guard's 3/s -- the guard is not what is being
          // tested here.
          attackDetected: isBeat,
        ));
      }

      expect(g.mode, GridMode.gridLock);
      expect(g.epoch.anchorUs - 30000000, lessThan(2000000),
          reason: 'the latest decision anchors '
              '${((g.epoch.anchorUs - 30000000) / 1000000).round()} s out');
      // 120 BPM at stride 2 is one swap per second.
      expect(_swapTimes(g, 20000000, 30000000).length, closeTo(10, 2),
          reason: 'swaps ${_swapTimes(g, 20000000, 30000000).length} / '
              'expected 10 in the last 10 s');
    });
  });

}