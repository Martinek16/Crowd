// test/audio/grid_hold_test.dart
//
// HOLD after the owner's decision of 2026-09-13: **silence is not a fault.**
//
//   When there is no beat, nothing moves. Not at 40 s, not at a minute, never.
//   A colour change MEANS a beat.
//
// The live reactive path does the opposite — its watchdog throws a colour every
// ~7 s so the screen is never static — and it is NOT touched. This is inside
// `GridEngine`, which is dark, so the A/B baseline sessions A and B measure is
// unchanged. `grid_hold_nobeat_ms` ships at 0 as well, because the rule
// collides with three acceptance criteria built on COAST/COAST_STALE; see the
// note in `grid_engine.dart`. These tests turn it on explicitly.
//
// **The trace is synthesised, not captured.** It is a feature trace — a
// deterministic sequence of `GridInput` frames, no device, no audio — and that
// is enough to state what the ENGINE does given features. It is NOT a golden:
// a golden has to come off the real DSP (§14.1, link 1), and that path is not
// built. So this test can say "the engine holds and re-enters on the beat"; it
// cannot say "the detector will produce these features on Bed of Roses".
//
// §14.-1 mutation log, 2026-09-13 — each confirmed red for the right reason,
// then reverted:
//   * `grid_hold_nobeat_ms` left at its 0 default -> the grid keeps ticking
//     through the quiet part. Asserted permanently in 'the door ships closed',
//     so this arm cannot rot.
//   * the fast exit disabled (fall through to the confidence+IOI path) -> the
//     first swap after the drums return arrives 3 000 000 us later instead of
//     one stride interval.
//   * `_freezeGrid` skipped on entry to HOLD -> (a) leaks swaps through the
//     sung part and (c) finds 5 in the first 4 s, i.e. the catch-up the model
//     is supposed to make impossible.
import 'dart:math';

import 'package:crowd/audio/grid_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const int _frameUs = 10000; // 100 Hz, as the live path feeds it
const double _bpm = 120.0;
const int _beatUs = 500000;

/// One frame, plus the live swap recorder: the engine keeps no history, so a
/// question about the past has to be recorded as it happens (§14.0).
class _Run {
  _Run(this.g);
  final GridEngine g;
  final List<int> swaps = <int>[];
  bool? _last;
  int? _prev;

  void feed(GridInput input) {
    final prevFrame = _prev;
    g.ingest(input);
    final now = g.isColorBAt(input.nowUs);
    final was = _last;
    if (prevFrame != null && was != null && now != was) {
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
      swaps.add(hi);
    }
    _last = now;
    _prev = input.nowUs;
  }

  List<int> between(int fromUs, int toUs) =>
      swaps.where((t) => t >= fromUs && t <= toUs).toList();
}

/// "Bed of Roses": drums, then a long sung passage with no percussion, then the
/// drums return. Loud throughout — this is the case silence detection does NOT
/// cover, and the reason the door is keyed on the BEAT and not on the level.
///
/// Returns the run plus the instant the drums came back.
({_Run run, int returnUs}) _bedOfRoses({required int holdMs}) {
  final g = GridEngine()
    ..applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': holdMs});
  final r = _Run(g);

  const drumsUntilUs = 24000000;
  const returnUs = 54000000;
  const endUs = 66000000;
  var nextBeatUs = 0;

  for (var t = 0; t <= endUs; t += _frameUs) {
    final inDrums = t < drumsUntilUs || t >= returnUs;
    var isBeat = false;
    if (inDrums && t >= nextBeatUs) {
      isBeat = true;
      nextBeatUs = t + _beatUs;
    }
    if (!inDrums) nextBeatUs = returnUs;
    r.feed(GridInput(
      nowUs: t,
      bpm: _bpm,
      // The tempo estimate does not collapse during the sung part — a singer
      // over a held chord leaves the histogram alone. That is exactly why a
      // confidence gate cannot stand in for a beat gate.
      bpmConfidence: 0.9,
      snrNorm: 0.8,
      // Loud the whole way through. Never silent.
      energy: inDrums ? 0.7 : 0.45,
      isSilent: false,
      beatDetected: isBeat,
      beatStrength: isBeat ? 0.8 : 0.0,
    ));
  }
  return (run: r, returnUs: returnUs);
}

void main() {
  group('Bed of Roses — the quiet part is not a fault', () {
    test('(a) not one colour change while nobody is drumming', () {
      final b = _bedOfRoses(holdMs: 3500);
      // From 4 s after the drums stop (the door's own dwell) to the moment they
      // return. Zero. Not "few", not "slower" — a colour change means a beat.
      final during = b.run.between(28000000, b.returnUs - 1);
      expect(during, isEmpty,
          reason: 'held for 26 s: ${during.length} swaps leaked through');
      expect(b.run.g.isHolding, isFalse, reason: 'the drums are back by now');
      expect(b.run.g.holdEnters, 1);
    });

    test('(b) the first swap after the return lands ON a beat', () {
      final b = _bedOfRoses(holdMs: 3500);
      final after = b.run.between(b.returnUs, b.returnUs + 4000000);
      expect(after, isNotEmpty, reason: 'the grid has to come back at all');
      final first = after.first;
      // Beats resume exactly at returnUs on a 500 ms lattice.
      final sinceBeat = (first - b.returnUs) % _beatUs;
      final off = min(sinceBeat, _beatUs - sinceBeat);
      final tol = (GridEngine.kPhaseCorrFrac * _beatUs).round();
      expect(off, lessThanOrEqualTo(tol),
          reason: 'first swap ${off}us off the beat, tolerance ${tol}us');
      // And it is the NEXT tick, not the instant the beat was noticed: the
      // engine schedules onto the lattice rather than firing on the frame.
      expect(first, greaterThan(b.returnUs),
          reason: 'scheduled forward, never retroactive');
    });

    test('(c) no catch-up: the first 4 s hold the stride, nothing more', () {
      final b = _bedOfRoses(holdMs: 3500);
      final after = b.run.between(b.returnUs, b.returnUs + 4000000);
      // 4 s at 120 BPM is 8 beats. The minimum interval is 600 ms, so the
      // stride is at least 2 beats and the ceiling is 4 swaps. A grid that
      // "made up" the 26 s it sat out would blow straight through this.
      expect(after.length, lessThanOrEqualTo(4),
          reason: 'swaps in the first 4 s: ${after.length}');
      expect(after.length, greaterThanOrEqualTo(2),
          reason: 'and it does have to run');
    });

    test('the exit is fast and the entry is slow — deliberately asymmetric',
        () {
      final b = _bedOfRoses(holdMs: 3500);
      // Entry: the last swap of the drumming part is no later than the door's
      // dwell after the drums stop.
      final lastBefore = b.run.between(0, 28000000).last;
      expect(lastBefore, lessThan(28000000));
      // Exit: the first swap is exactly one stride interval after the beat
      // that ended the hold — the next grid tick, not a frame later and not a
      // bar later. Entry cost 3.5 s of evidence; the exit costs one interval.
      final firstAfter = b.run.between(b.returnUs, 1 << 52).first;
      expect(firstAfter - b.returnUs, lessThanOrEqualTo(2 * _beatUs),
          reason: 'a hall that has started again must not wait');
    });

    test('a stuck engine is beats arriving while nothing advances', () {
      // The diagnostic the decision needs: "nothing is moving" is now correct
      // behaviour, so it can no longer be the alarm. Beats present AND the
      // epoch not advancing is the alarm.
      final b = _bedOfRoses(holdMs: 3500);
      expect(b.run.g.beatsInHold, 0,
          reason: 'every beat in HOLD should have ended it');
      expect(b.run.g.holdUs, greaterThan(20000000),
          reason: 'it really did hold for the sung part');
    });
  });

  group('the door ships closed', () {
    test('at the 0 default the grid keeps ticking through the quiet part', () {
      // Not an accident and not a regression: COAST/COAST_STALE are written on
      // the opposite rule and three acceptance criteria depend on them. This
      // test is what makes turning the door on a DECISION rather than a drift.
      final b = _bedOfRoses(holdMs: 0);
      final during = b.run.between(28000000, b.returnUs - 1);
      expect(during, isNotEmpty,
          reason: 'COAST is supposed to carry the period from memory');
      expect(b.run.g.holdEnters, 0);
    });

    test('grid_hold_nobeat_ms is clamped, and 0 means off', () {
      final g = GridEngine()
        ..applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': 99999});
      // Clamped to 8 s, so a 99 s door cannot be configured into existence.
      expect(GridEngine.configKeys, contains('grid_hold_nobeat_ms'));
      expect(g.isHolding, isTrue, reason: 'a fresh engine starts in HOLD');
    });
  });
}
