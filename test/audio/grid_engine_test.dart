import 'dart:math';

import 'package:crowd/audio/grid_engine.dart';
import 'package:flutter/painting.dart' show Color, HSVColor;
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

/// Feeds the grid a steady beat at [bpm] for [seconds], one frame every 10 ms
/// (the pipeline's hop), and returns the engine.
GridEngine _runSteady({
  required double bpm,
  required int seconds,
  double confidence = 0.85,
  int startUs = 0,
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
          if (i < GridEngine.kAbsMinIntervalUs) violations++;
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
      final nominal = g.intervalUs;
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
      final nextTick = epochBefore.nextSwapUs(20000000);

      // Change the tempo halfway between two ticks.
      final mid = nextTick - epochBefore.intervalUs ~/ 2;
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
    test('6. 120 -> 124 converges in < 3 s, no interval off by > 25 ms', () {
      final g = _runSteady(bpm: 120, seconds: 30);
      _runSteady(bpm: 124, seconds: 30, startUs: 30000000, into: g);

      // Converged: within 3 s of the change the interval matches the new tempo.
      final target = 60000000 / 124 * g.strideBeats;
      expect(g.intervalUs / target, closeTo(1.0, 0.01));

      final ivals = _intervals(_swapTimes(g, 30000000, 60000000));
      final nominalMs = target / 1000.0;
      for (final i in ivals) {
        expect((i / 1000.0 - nominalMs).abs(), lessThan(25),
            reason: 'interval ${i / 1000} ms vs nominal $nominalMs');
      }
    });

    test('7. 120 -> 60 (octave error): grid does not move before 8 bars', () {
      final g = _runSteady(bpm: 120, seconds: 30);
      final intervalBefore = g.intervalUs;
      final anchorBefore = g.anchorUs;

      // Eight bars at 120 BPM in 4/4 is 16 s.
      _runSteady(bpm: 60, seconds: 15, startUs: 30000000, into: g);
      expect(g.intervalUs, intervalBefore,
          reason: 'halved tempo adopted too early');
      expect(g.anchorUs, anchorBefore);
    });

    test('8. 87 -> 174: tempo holds, stride changes, rhythm does not', () {
      final g = _runSteady(bpm: 87, seconds: 30);
      final intervalBefore = g.intervalUs;
      final strideBefore = g.strideBeats;

      _runSteady(bpm: 174, seconds: 30, startUs: 30000000, into: g);

      // A doubled tempo is a stride question, not a tempo question (§6.1):
      // the visible interval must not change.
      expect(g.intervalUs / intervalBefore, closeTo(1.0, 0.05));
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
      final nominal = g.intervalUs;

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
      //    within the §6.2 nudge cap of 4 %, not the 25 ms this assertion used
      //    to demand: 4 % of 800 ms is 32 ms, so the old bound forbade the very
      //    mechanism the test exists to exercise.
      final cap = nominal * 0.04;
      final uneven = ivals.where((i) => (i - nominal).abs() > cap).toList();
      expect(uneven.length, 1,
          reason: 'one re-anchor, not $uneven against nominal $nominal');

      // 3. Never under the floor.
      for (final i in ivals) {
        expect(i, greaterThanOrEqualTo(GridEngine.kAbsMinIntervalUs));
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
      final nominal = g.intervalUs;
      final short = ivals.where((i) => i < nominal * 0.9).toList();
      expect(short.length, 1, reason: 'exactly one shortened interval');
      expect(short.first,
          greaterThanOrEqualTo(GridEngine.kAbsMinIntervalUs));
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
      final g = _runSteady(bpm: 120, seconds: 20);
      final tick = g.epoch.nextSwapUs(20000000);
      final before = g.swapIndexAt(tick - 60 * _us);

      // A late beat arriving 50 ms before the scheduled tick.
      _feed(g, GridInput(
        nowUs: tick - 50 * _us,
        bpm: 120,
        bpmConfidence: 0.9,
        snrNorm: 0.8,
        beatDetected: true,
      ));

      // The tick must not have been pulled forward.
      expect(g.swapIndexAt(tick - 40 * _us), before);
      expect(g.swapIndexAt(tick - 1), before);
    });
  });

  // ── States ────────────────────────────────────────────────────────────────

  group('states', () {
    test('11. clarity 0 for 60 s: keeps ticking, CV < 3 %, never HOLD', () {
      final g = _runSteady(bpm: 120, seconds: 20);
      // Sound is still present, but nothing corroborates the grid.
      for (var t = 20000000; t < 80000000; t += 10 * _us) {
        _feed(g, GridInput(nowUs: t, energy: 0.4, snrNorm: 0.05));
        expect(g.mode, isNot(GridMode.hold),
            reason: 'fell to HOLD while sound was present');
      }
      expect(
        g.mode,
        anyOf(GridMode.gridCoast, GridMode.gridCoastStale),
      );
      expect(_cv(_intervals(_swapTimes(g, 25000000, 80000000))),
          lessThan(0.03));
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
      final g = _runSteady(bpm: 120, seconds: 20);
      final modes = <GridMode>[];
      final rng = Random(3);

      for (var t = 20000000; t < 24000000; t += 10 * _us) {
        // snr jitters either side of whatever puts clarity at 0.35.
        _feed(g, GridInput(
          nowUs: t,
          bpm: 120,
          bpmConfidence: 0.35 + rng.nextDouble() * 0.05,
          snrNorm: 0.3 + rng.nextDouble() * 0.1,
          energy: 0.5,
          beatDetected: t % 500000 < 10000,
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
      expect(g.intervalUs / (60000000 / 174 * g.strideBeats),
          closeTo(1.0, 0.02));

      final ivals = _intervals(_swapTimes(g, lockedBy, 40000000));
      final nominal = g.intervalUs;
      final uneven =
          ivals.where((i) => (i - nominal).abs() > nominal * 0.1).length;
      expect(uneven, 0, reason: 'after the re-lock every interval is even');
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
      final intervalBefore = g.intervalUs;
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
      expect((g.anchorUs - anchorBefore).abs(), lessThan(g.intervalUs ~/ 2),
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

      for (var t = 20000000; t < 40000000; t += 50 * _us) {
        final skew = (rng.nextDouble() * 60000 - 30000).round();
        final idx = g.swapIndexAt(t + skew);
        expect(idx, greaterThanOrEqualTo(last));
        last = idx;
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
      final nominal = g.intervalUs;

      // The limiter withholds one swap; the index keeps running, so the next
      // one lands on the grid rather than immediately after the block.
      final blockedAt = swaps[5];
      final next = g.epoch.nextSwapUs(blockedAt);
      expect(next - blockedAt, closeTo(nominal.toDouble(), nominal * 0.02));

      // No interval anywhere may be shorter than the absolute floor — the
      // shape a catch-up would take.
      for (final i in _intervals(swaps)) {
        expect(i, greaterThanOrEqualTo(GridEngine.kAbsMinIntervalUs));
      }
    });

    test('27. every palette: dL <= 0.45, V >= 0.85, R/(R+G+B) < 0.8', () {
      // Not a GridEngine test — a product constraint from §11.3 that the grid
      // cannot rescue. Expected to fail today: Mono is dL 1.000 and V 0.0 on
      // one side, Volt is dL 0.630.
      for (final entry in paletteColors.entries) {
        if (entry.key == ColorPalette.custom) continue;
        final a = entry.value[0];
        final b = entry.value[1];
        final dL = (FlashLimiter.relativeLuminance(a) -
                FlashLimiter.relativeLuminance(b))
            .abs();
        expect(dL, lessThanOrEqualTo(0.45), reason: '${entry.key.name} dL');
        for (final c in <Color>[a, b]) {
          expect(FlashLimiter.isSaturatedRed(c), isFalse,
              reason: '${entry.key.name} saturated red');
          expect(HSVColor.fromColor(c).value, greaterThanOrEqualTo(0.85),
              reason: '${entry.key.name} HSV value');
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
}
