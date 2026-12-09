// test/features/visualizer/brightness_steps_test.dart
//
// §18.1-a — brightness in steps, and the write gate that proves the rule holds.
//
// §12.4 is the shape of this file: every one of the seven `brt_*` keys gets one
// test that sets it to a NON-default value and asserts an observable
// difference. A key that cannot be given such a test is unused or unobservable,
// and both get written down rather than assumed.
//
// §14.-1 mutation log, 2026-09-13 — each of these was confirmed red for the
// right reason and reverted:
//   * dwell ignored (drop the `nowMs - _lastMoveMs >= _dwellMs` term)
//       -> 'a second move inside the dwell is refused'
//   * hysteresis ignored (`half = 0`)
//       -> 'an energy sitting on an edge does not oscillate'
//   * write gate always admits (drop the eps early-return in admit)
//       -> 'a steady level produces ONE write and then silence', plus four more
//   * ramp ignored (return `to` immediately)
//       -> 'a move is a ramp, not a jump'
//   * histogram bucketed on the value instead of the delta
//       -> 'the histogram counts the STEP, not the level'
import 'package:crowd/features/visualizer/brightness_steps.dart';
import 'package:flutter_test/flutter_test.dart';

/// The caller's already-capped bounds. Real numbers from SM-G780G: the app cap
/// lands the usable range near 0.10–0.35.
const double _floor = 0.10;
const double _ceil = 0.35;

BrightnessSteps _stepped([Map<String, dynamic> extra = const {}]) =>
    BrightnessSteps()
      ..applyRemoteConfig(<String, dynamic>{'brt_stepped': 1, ...extra});

void main() {
  group('the value STANDS until it has a reason to move', () {
    test('off by default — the continuous path keeps the screen', () {
      final b = BrightnessSteps();
      expect(b.stepped, isFalse);
      expect(
        b.target(nowMs: 0, level01: 0.5, floor: _floor, ceiling: _ceil),
        isNull,
        reason: 'null means "caller, use your own target"',
      );
    });

    test('a steady level produces ONE write and then silence', () {
      final b = _stepped();
      var written = 0;
      for (var t = 0; t < 60000; t += 100) {
        final v = b.target(
            nowMs: t, level01: 0.40, floor: _floor, ceiling: _ceil)!;
        if (b.admit(v)) written++;
      }
      // 600 ticks over a minute; the continuous tracker writes on every one.
      expect(written, 1, reason: 'one write to land on the level, then nothing');
    });

    test('a second move inside the dwell is refused', () {
      final b = _stepped(<String, dynamic>{'brt_dwell_ms': 12000});
      b.target(nowMs: 0, level01: 0.10, floor: _floor, ceiling: _ceil);
      final first = b.index;
      // Energy jumps to the top level 5 s later — inside the dwell.
      b.target(nowMs: 5000, level01: 0.95, floor: _floor, ceiling: _ceil);
      expect(b.index, first, reason: 'dwell not elapsed');
      // And it takes at the far side of the dwell.
      b.target(nowMs: 12001, level01: 0.95, floor: _floor, ceiling: _ceil);
      expect(b.index, greaterThan(first));
    });

    test('an energy sitting on an edge does not oscillate', () {
      // Edge into level 1 with 4 levels is 0.25; hysteresis 0.08 puts the up
      // boundary at 0.29 and the down boundary at 0.21.
      final b = _stepped(<String, dynamic>{'brt_dwell_ms': 0});
      b.target(nowMs: 0, level01: 0.10, floor: _floor, ceiling: _ceil);
      expect(b.index, 0);
      var moves = 0;
      var prev = b.index;
      // Dither across the raw edge by +/- 0.02 — inside the dead band.
      for (var t = 1000; t < 30000; t += 100) {
        final l = 0.25 + ((t ~/ 100).isEven ? 0.02 : -0.02);
        b.target(nowMs: t, level01: l, floor: _floor, ceiling: _ceil);
        if (b.index != prev) {
          moves++;
          prev = b.index;
        }
      }
      expect(moves, 0, reason: 'the dead band absorbs the dither');
    });

    test('a move is a ramp, not a jump', () {
      final b = _stepped(
          <String, dynamic>{'brt_dwell_ms': 0, 'brt_ramp_ms': 3000});
      final low =
          b.target(nowMs: 0, level01: 0.05, floor: _floor, ceiling: _ceil)!;
      final mid =
          b.target(nowMs: 1000, level01: 0.95, floor: _floor, ceiling: _ceil)!;
      final part =
          b.target(nowMs: 2500, level01: 0.95, floor: _floor, ceiling: _ceil)!;
      final done =
          b.target(nowMs: 4001, level01: 0.95, floor: _floor, ceiling: _ceil)!;
      expect(mid, closeTo(low, 1e-9), reason: 'the ramp starts where it was');
      expect(part, greaterThan(low));
      expect(part, lessThan(done));
      expect(done, closeTo(_ceil, 1e-9), reason: 'top level is the ceiling');
    });

    test('the ramp lands on the level even if the energy moves on', () {
      // Never-freeze in miniature: a ramp abandoned mid-flight because the
      // input wandered would leave the screen at an arbitrary value.
      final b = _stepped(
          <String, dynamic>{'brt_dwell_ms': 20000, 'brt_ramp_ms': 3000});
      b.target(nowMs: 0, level01: 0.05, floor: _floor, ceiling: _ceil);
      // Dwell elapsed: this move is allowed and starts a 3 s ramp.
      b.target(nowMs: 20000, level01: 0.95, floor: _floor, ceiling: _ceil);
      expect(b.index, 3);
      // Energy collapses again, but the dwell forbids another move, so the
      // ramp still reaches the level it was sent to.
      final v =
          b.target(nowMs: 25000, level01: 0.05, floor: _floor, ceiling: _ceil)!;
      expect(v, closeTo(_ceil, 1e-9));
    });

    test('a cap change under our feet moves the held value with it', () {
      // The battery tier can drop mid-session. The level index is unchanged;
      // the VALUE it maps to has to follow the new ceiling, not strand itself.
      final b = _stepped();
      final before =
          b.target(nowMs: 0, level01: 0.95, floor: _floor, ceiling: _ceil)!;
      final after =
          b.target(nowMs: 9000, level01: 0.95, floor: _floor, ceiling: 0.20)!;
      expect(before, closeTo(_ceil, 1e-9));
      expect(after, closeTo(0.20, 1e-9));
      expect(b.index, 3, reason: 'the level did not move, only the cap');
    });
  });

  group('the write gate — the same gate in both modes', () {
    test('the first value of a session always goes out', () {
      // No previous write to be near. Deriving "unchanged" from a gap that does
      // not exist yet hides the one write that sets the screen (§15.29).
      expect(BrightnessSteps().admit(0.0), isTrue);
    });

    test('a converged continuous tracker writes almost nothing', () {
      // The A arm, reproduced exactly: value += (target - value) * 0.05 at
      // 10 Hz, from the measured silence value to the measured value under
      // music. 600 ticks in the window; this counts how many become writes.
      final b = BrightnessSteps();
      var v = 0.0270; // measured silence value on SM-G780G
      const target = 0.1800; // measured value under music
      var written = 0;
      for (var t = 0; t < 60000; t += 100) {
        v += (target - v) * 0.05;
        if (b.admit(v)) written++;
      }
      // Measured: 24. The gate compares against the last value WRITTEN, so the
      // cost of the approach is its total travel divided by eps
      // (0.153 / 0.005 = 31 at most), never the 600 ticks of the window.
      expect(written, lessThan(40),
          reason: 'cost is set by how far it moves, not how often it ticks');
      expect(written, greaterThan(1),
          reason: 'but the real move still reaches the panel');
    });

    test('the histogram counts the STEP, not the level', () {
      final b = BrightnessSteps();
      b.admit(0.50); // first write: no delta to bucket
      b.admit(0.51); // 0.010 -> bucket 1
      b.admit(0.58); // 0.070 -> bucket 2
      b.admit(0.90); // 0.320 -> bucket 3
      expect(b.deltaHist, <int>[0, 1, 1, 1]);
      expect(b.writes, 4);
    });

    test('a sub-threshold move is not a write, but it IS a delta', () {
      // The rejected call still lands in bucket 0. Counting only admitted
      // values would make "too small to write" empty by construction, and that
      // bucket is the one number that says whether the rule is holding.
      final b = BrightnessSteps();
      expect(b.admit(0.50), isTrue);
      expect(b.admit(0.5049), isFalse, reason: 'inside brt_write_eps');
      expect(b.writes, 1);
      expect(b.deltaHist, <int>[1, 0, 0, 0]);
    });

    test('the first bucket edge sits exactly on brt_write_eps', () {
      // Not a fixed 0.01: a rejected 0.004 and an admitted 0.009 would share a
      // bucket and the distinction would be unreadable. Edges are eps, 10*eps,
      // 30*eps, so they also stay ordered when eps is moved for an A/B.
      final b = BrightnessSteps()
        ..applyRemoteConfig(<String, dynamic>{'brt_write_eps': 0.02});
      b.admit(0.500);
      b.admit(0.519); // 0.019, just under eps  -> bucket 0, and REFUSED
      b.admit(0.521); // 0.021, just over eps   -> bucket 1, admitted
      b.admit(0.821); // 0.300, under 30 * eps  -> bucket 2
      b.admit(1.521); // 0.700, over 30 * eps   -> bucket 3
      expect(b.deltaHist, <int>[1, 1, 1, 1]);
      expect(b.writes, 4, reason: 'the one just under eps was refused');
    });

    test('drain returns the window and clears it', () {
      final b = BrightnessSteps();
      b.admit(0.1);
      b.admit(0.9);
      final (w, h) = b.drain();
      expect(w, 2);
      expect(h, <int>[0, 0, 0, 1]);
      expect(b.writes, 0);
      expect(b.deltaHist, <int>[0, 0, 0, 0]);
    });

    test('reset clears the write memory too', () {
      final b = BrightnessSteps()..admit(0.5);
      b.reset();
      expect(b.index, -1);
      expect(b.admit(0.5), isTrue, reason: 'no previous write after a reset');
    });
  });

  group('§12.4 — every key set to a non-default value, and what changes', () {
    test('brt_stepped: null target becomes a real one', () {
      const at = <String, dynamic>{};
      expect(
        BrightnessSteps().target(
            nowMs: 0, level01: 0.5, floor: _floor, ceiling: _ceil),
        isNull,
      );
      expect(
        (BrightnessSteps()
              ..applyRemoteConfig(<String, dynamic>{'brt_stepped': 1, ...at}))
            .target(nowMs: 0, level01: 0.5, floor: _floor, ceiling: _ceil),
        isNotNull,
      );
    });

    test('brt_levels: four distinct values become six', () {
      List<double> sweep(int n) {
        final b = _stepped(
            <String, dynamic>{'brt_levels': n, 'brt_dwell_ms': 0, 'brt_ramp_ms': 0});
        final seen = <double>{};
        for (var i = 0; i <= 100; i++) {
          seen.add(b.target(
              nowMs: i * 1000,
              level01: i / 100.0,
              floor: _floor,
              ceiling: _ceil)!);
        }
        return seen.toList();
      }

      expect(sweep(4).length, 4);
      expect(sweep(6).length, 6);
    });

    test('brt_level_low: the bottom level sits somewhere else', () {
      double bottom(double low) => _stepped(<String, dynamic>{
            'brt_level_low': low,
          }).target(nowMs: 0, level01: 0.0, floor: _floor, ceiling: _ceil)!;
      expect(bottom(0.35), closeTo(_floor + 0.25 * 0.35, 1e-9));
      expect(bottom(0.70), closeTo(_floor + 0.25 * 0.70, 1e-9));
    });

    test('brt_hysteresis: 0 lets the edge dither through, 0.08 does not', () {
      int moves(double h) {
        final b = _stepped(
            <String, dynamic>{'brt_hysteresis': h, 'brt_dwell_ms': 0});
        b.target(nowMs: 0, level01: 0.10, floor: _floor, ceiling: _ceil);
        var n = 0;
        var prev = b.index;
        for (var t = 1000; t < 20000; t += 100) {
          final l = 0.25 + ((t ~/ 100).isEven ? 0.02 : -0.02);
          b.target(nowMs: t, level01: l, floor: _floor, ceiling: _ceil);
          if (b.index != prev) {
            n++;
            prev = b.index;
          }
        }
        return n;
      }

      expect(moves(0.0), greaterThan(100), reason: 'no dead band, it chatters');
      expect(moves(0.08), 0);
    });

    test('brt_dwell_ms: 0 moves immediately, 12000 does not', () {
      int indexAfter(int dwell) {
        final b = _stepped(<String, dynamic>{'brt_dwell_ms': dwell});
        b.target(nowMs: 0, level01: 0.05, floor: _floor, ceiling: _ceil);
        b.target(nowMs: 5000, level01: 0.95, floor: _floor, ceiling: _ceil);
        return b.index;
      }

      expect(indexAfter(0), 3);
      expect(indexAfter(12000), 0);
    });

    test('brt_ramp_ms: 0 is a jump, 3000 is not', () {
      double midMove(int ramp) {
        final b = _stepped(
            <String, dynamic>{'brt_dwell_ms': 0, 'brt_ramp_ms': ramp});
        b.target(nowMs: 0, level01: 0.05, floor: _floor, ceiling: _ceil);
        b.target(nowMs: 1000, level01: 0.95, floor: _floor, ceiling: _ceil);
        return b.target(
            nowMs: 1100, level01: 0.95, floor: _floor, ceiling: _ceil)!;
      }

      expect(midMove(0), closeTo(_ceil, 1e-9));
      expect(midMove(3000), lessThan(_ceil - 0.1));
    });

    test('brt_write_eps: 0 admits every move, 0.005 does not', () {
      int writes(double eps) {
        final b = BrightnessSteps()
          ..applyRemoteConfig(<String, dynamic>{'brt_write_eps': eps});
        var v = 0.10;
        var n = 0;
        for (var i = 0; i < 50; i++) {
          v += 0.001;
          if (b.admit(v)) n++;
        }
        return n;
      }

      expect(writes(0.0), 50);
      expect(writes(0.005), lessThan(15));
    });

    test('every key is clamped, and an absent key leaves the default', () {
      final b = BrightnessSteps()
        ..applyRemoteConfig(<String, dynamic>{
          'brt_levels': 99,
          'brt_level_low': 9.0,
          'brt_hysteresis': 9.0,
          'brt_dwell_ms': 999999,
          'brt_ramp_ms': 999999,
          'brt_write_eps': 9.0,
        });
      expect(b.levels, 8);
      expect(b.levelLow, 0.95);
      expect(b.hysteresis, 0.30);
      expect(b.dwellMs, 60000);
      expect(b.rampMs, 10000);
      expect(b.writeEps, 0.10);
      expect(b.stepped, isFalse, reason: 'brt_stepped was absent');
    });
  });

  group('what a ramp actually costs', () {
    test('the cost is the TRAVEL over eps, not the sampling rate', () {
      // §18.1-a feared that a smoothly sampled ramp would rebuild the
      // continuous mode with longer pauses: 3 s at 10 Hz = 30 writes a
      // transition, 4 transitions a minute = 120 writes/min and nothing gained.
      // It does not, because the gate is cumulative against the last WRITE.
      // Sampling the same ramp three times as often costs the same.
      int cost(int tickMs) {
        final b = _stepped(
            <String, dynamic>{'brt_dwell_ms': 0, 'brt_ramp_ms': 3000});
        var written = 0;
        b.target(nowMs: 0, level01: 0.05, floor: _floor, ceiling: _ceil);
        for (var t = tickMs; t <= 4000; t += tickMs) {
          final v =
              b.target(nowMs: t, level01: 0.95, floor: _floor, ceiling: _ceil)!;
          if (b.admit(v)) written++;
        }
        return written;
      }

      final travel = _ceil - (_floor + 0.25 * BrightnessSteps.kDefaultLevelLow);
      final budget = BrightnessSteps().writeBudget(travel);
      expect(cost(100), lessThanOrEqualTo(budget));
      expect(cost(33), lessThanOrEqualTo(budget),
          reason: 'three times the ticks, the same cost');
      expect(cost(100), greaterThan(1), reason: 'it is a ramp, not a jump');
    });
  });

  group('brt_max_step (issue-92)', () {
    // The 1.0.0+151 case: drop boost asks for +0.16 from 0.20 in one update.
    test('off by default: a +0.16 request passes whole', () {
      final b = BrightnessSteps();
      b.admit(0.20);
      expect(b.limit(0.36), 0.36);
      expect(b.limited, 0);
    });

    test('0.08 caps a jump up and down, and counts it', () {
      final b = BrightnessSteps()..applyRemoteConfig({'brt_max_step': 0.08});
      b.admit(0.20);
      expect(b.limit(0.36), closeTo(0.28, 1e-9));
      expect(b.limit(0.05), closeTo(0.12, 1e-9));
      expect(b.limit(0.25), 0.25);
      expect(b.drainLimited(), 2);
      expect(b.limited, 0);
    });

    test('a capped rise reaches the target in steps, never more than the cap', () {
      final b = BrightnessSteps()..applyRemoteConfig({'brt_max_step': 0.05});
      var shown = 0.20;
      b.admit(shown);
      final steps = <double>[];
      for (var i = 0; i < 10; i++) {
        final v = b.limit(0.40);
        if (b.admit(v)) {
          steps.add(v - shown);
          shown = v;
        }
      }
      expect(shown, closeTo(0.40, 1e-9));
      expect(steps.every((d) => d <= 0.05 + 1e-9), isTrue);
      expect(steps.length, 4);
    });

    test('first write of a session is never limited', () {
      final b = BrightnessSteps()..applyRemoteConfig({'brt_max_step': 0.02});
      expect(b.limit(0.9), 0.9);
    });

    test('clamped: tiny values become 0.01, huge 0.50, zero or negative = off', () {
      final b = BrightnessSteps();
      b.applyRemoteConfig({'brt_max_step': 0.001});
      expect(b.maxStep, 0.01);
      b.applyRemoteConfig({'brt_max_step': 7});
      expect(b.maxStep, 0.50);
      b.applyRemoteConfig({'brt_max_step': -1});
      expect(b.maxStep, 0.0);
      expect(BrightnessSteps.configKeys, contains('brt_max_step'));
    });
  });
}
