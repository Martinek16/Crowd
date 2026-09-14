// A synthetic DJ set, and what it can and cannot say.
//
// 45 s at 124 BPM, a hard cut to 140 with no transition, 45 s, a 25 s
// breakdown with a held pad and no drums, a drop on the downbeat, 45 s. Every
// hit is jittered by a few milliseconds and the tempo estimate is derived from
// the jittered inter-onset intervals, so nothing here is artificially clean.
//
// **THE LIMIT, and it belongs beside every number this file produces.** This is
// a feature stream, not audio: it exercises the ENGINE, not the chain. It
// carries no harmonic content, no room, no reverb tail, no vocal and no
// mastering compression, so it says nothing about how the DSP behaves on real
// music. Criterion 3 (real music) cannot go green on it — these numbers are
// criterion 3a, and 3 stays open until a captured DJ trace runs the same way.
//
// The 0.5 % tolerance band stays provisional for the same reason (§6.1-a).
import 'dart:math';

import 'package:crowd/audio/grid_engine.dart';
import 'package:flutter_test/flutter_test.dart';

const int _frameUs = 21333; // the pipeline's feature rate, 46.9 Hz
const int _cutUs = 45000000;
const int _breakUs = 90000000;
const int _dropUs = 115000000;
const int _endUs = 160000000;
const int _wcagFloorUs = 334000;

class _Hit {
  _Hit(this.tUs, this.barPos);
  final int tUs;
  final int barPos;
}

/// Kick hits with a few ms of jitter, bar position carried with them.
List<_Hit> _hits() {
  final rng = Random(5);
  final out = <_Hit>[];
  void section(double t0S, double durS, double bpm) {
    final beat = 60.0 / bpm;
    var k = 0;
    while (k * beat < durS) {
      final t = t0S + k * beat + rng.nextDouble() * 0.008 - 0.004;
      out.add(_Hit((t * 1e6).round(), k % 4));
      k++;
    }
  }

  section(0, 45, 124);
  section(45, 45, 140);
  section(115, 45, 140);
  out.sort((a, b) => a.tUs.compareTo(b.tUs));
  return out;
}

class _Run {
  final List<int> swaps = <int>[];
  final Map<int, int> barOfSwap = <int, int>{};
  final Set<int> epochIds = <int>{};
  final Map<int, int> epochIdAt = <int, int>{};
  int followedAtUs = -1;
  late GridEngine g;
}

/// [doorMs] null means "whatever ships" — since 14. 9. 2026 that is 3500.
_Run _play({int? doorMs}) {
  final r = _Run();
  final g = r.g = GridEngine();
  if (doorMs != null) {
    g.applyRemoteConfig(<String, dynamic>{'grid_hold_nobeat_ms': doorMs});
  }
  final hits = _hits();
  final iois = <double>[];
  var hi = 0;
  var lastBeatUs = -1;
  var bpmEst = 124.0;
  var bar = 0;
  var lastIv = 0;
  bool? lastColorB;

  for (var tUs = 0; tUs < _endUs; tUs += _frameUs) {
    var isBeat = false;
    while (hi < hits.length && hits[hi].tUs < tUs + _frameUs) {
      isBeat = true;
      bar = hits[hi].barPos;
      hi++;
    }
    if (isBeat) {
      if (lastBeatUs > 0) {
        final ioi = (tUs - lastBeatUs) / 1e6;
        // A tracker's estimate: the median of the last eight intervals.
        if (ioi > 0.2 && ioi < 1.2) {
          iois.add(ioi);
          if (iois.length > 8) iois.removeAt(0);
          final s = List<double>.from(iois)..sort();
          bpmEst = 60.0 / s[s.length ~/ 2];
        }
      }
      lastBeatUs = tUs;
    }
    final sinceBeatS = lastBeatUs < 0 ? 99.0 : (tUs - lastBeatUs) / 1e6;
    final inBreak = tUs >= _breakUs && tUs < _dropUs;
    g.ingest(GridInput(
      nowUs: tUs,
      bpm: bpmEst,
      // Confidence decays when the drums stop, as a real estimate does; the
      // held pad keeps the room loud, so this is NOT silence.
      bpmConfidence: sinceBeatS > 4 ? 0.3 : 0.88,
      snrNorm: 0.8,
      energy: inBreak ? 0.35 : 0.65,
      beatDetected: isBeat,
      attackDetected: isBeat,
      beatStrength: isBeat ? 0.8 : 0.3,
      beatInBar: isBeat ? bar : null,
      meter: Meter.fourFour,
    ));

    final b = g.isColorBAt(tUs);
    if (lastColorB != null && b != lastColorB) {
      // BISECTED, never the frame it was noticed in (§14.-1e): a 21 ms frame
      // against a 334 ms floor is 6 % of the quantity being claimed, and the
      // first version of this file reported a 320 ms interval that was really
      // 334.
      var lo = tUs - _frameUs;
      var hi2 = tUs;
      while (hi2 - lo > 1) {
        final mid = lo + (hi2 - lo) ~/ 2;
        if (g.isColorBAt(mid) == lastColorB) {
          lo = mid;
        } else {
          hi2 = mid;
        }
      }
      r.swaps.add(hi2);
      r.barOfSwap[hi2] = bar;
    }
    lastColorB = b;
    r.epochIds.add(g.epoch.id);
    r.epochIdAt[tUs] = g.epoch.id;

    final iv = g.intervalUs ?? 0;
    if (iv != lastIv) {
      lastIv = iv;
      const trueUs = 2 * 60000000 / 140.0;
      if (tUs > _cutUs &&
          r.followedAtUs < 0 &&
          (iv - trueUs).abs() < trueUs * 0.005) {
        r.followedAtUs = tUs;
      }
    }
  }
  return r;
}

double _cv(List<int> swaps, int fromUs, int toUs) {
  final sw = swaps.where((s) => s >= fromUs && s < toUs).toList();
  final iv = <int>[for (var i = 1; i < sw.length; i++) sw[i] - sw[i - 1]];
  final mean = iv.reduce((a, b) => a + b) / iv.length;
  var q = 0.0;
  for (final x in iv) {
    q += (x - mean) * (x - mean);
  }
  return sqrt(q / iv.length) / mean;
}

void main() {
  group('synthetic DJ set (criterion 3a — the ENGINE, not the chain)', () {
    test('the grid follows a hard cut inside two bars', () {
      final r = _play();
      expect(r.followedAtUs, greaterThan(0), reason: 'never followed the cut');
      final beats = (r.followedAtUs - _cutUs) / (60000000 / 140);
      // Measured: 6.0 beats. §6.3 asks for two bars, which is eight.
      expect(beats, lessThanOrEqualTo(8.0), reason: '${beats.round()} beats');
    });

    test('each steady section is even on its own terms', () {
      final r = _play();
      // Measured: 0.017 at 124, 0.013 at 140, 0.009 after the drop. Sections
      // are measured SEPARATELY: a cv taken across a tempo change describes
      // neither tempo, the same rule as never averaging ATTACK with the grid.
      expect(_cv(r.swaps, 10000000, 44000000), lessThanOrEqualTo(0.03));
      expect(_cv(r.swaps, 55000000, 89000000), lessThanOrEqualTo(0.03));
      expect(_cv(r.swaps, 125000000, 159000000), lessThanOrEqualTo(0.03));
    });

    test('no two swaps closer than the floor, anywhere in the set', () {
      final r = _play();
      for (var i = 1; i < r.swaps.length; i++) {
        expect(r.swaps[i] - r.swaps[i - 1], greaterThanOrEqualTo(_wcagFloorUs),
            reason: 'at ${(r.swaps[i] / 1e6).toStringAsFixed(3)} s');
      }
    });

    test('the drop is answered inside a bar, on the downbeat', () {
      final r = _play();
      final first = r.swaps.firstWhere((s) => s >= _dropUs, orElse: () => -1);
      expect(first, greaterThan(0), reason: 'nothing happened at the drop');
      final beats = (first - _dropUs) / (60000000 / 140);
      // Measured: 0.36 beats, on bar position 0. The grid was already running
      // through the breakdown, so the drop does not have to restart anything —
      // which is exactly why it lands on the downbeat rather than wherever the
      // re-entry happened to be.
      expect(beats, lessThan(4.0), reason: '${beats.toStringAsFixed(2)} beats');
      expect(r.barOfSwap[first], 0,
          reason: 'landed on beat ${r.barOfSwap[first]} of the bar');
    });

    test('HOLD does not spoil and does not FORGET: the drop is on time with '
        'the door open too', () {
      // Owner's decision, 14. 9. 2026. The two numbers from the first run said
      // the door was a choice between two wrongs: with it closed the grid swaps
      // 27 times through a breakdown with no beats under it (§4.2-a says a swap
      // MEANS a beat); with it open the drop was answered 1.96 beats late, on
      // beat 3 of the bar, because HOLD had thrown its phase away and had to
      // earn it back from the first beat it heard.
      //
      // That was the wrong meaning of HOLD. A hold keeps counting silently on
      // the period and phase it had; it just stops moving colour. Coming back,
      // it carries on at the next tick that lattice was always going to have.
      //
      // Measured after the change: 2 swaps in the breakdown AND the drop
      // answered 0.33 beats later, on the downbeat. The door itself still
      // ships CLOSED — this test states what opening it would now cost.
      final held = _play();
      final inBreak =
          held.swaps.where((s) => s >= 92000000 && s < _dropUs).length;
      expect(inBreak, lessThanOrEqualTo(2),
          reason: '$inBreak swaps with no beat under them');

      final first = held.swaps.firstWhere((s) => s >= _dropUs, orElse: () => -1);
      expect(first, greaterThan(0));
      final beats = (first - _dropUs) / (60000000 / 140);
      expect(beats, lessThan(0.5), reason: '${beats.toStringAsFixed(2)} beats');
      expect(held.barOfSwap[first], 0,
          reason: 'landed on beat ${held.barOfSwap[first]} of the bar');

      // And with the door explicitly OFF — which is what shipped until the
      // owner moved the default — the drop is answered just as well. The
      // change costs nothing on either setting; it only removes the reason the
      // door had to stay shut.
      final open = _play(doorMs: 0);
      final firstOpen =
          open.swaps.firstWhere((s) => s >= _dropUs, orElse: () => -1);
      expect((firstOpen - _dropUs) / (60000000 / 140), lessThan(0.5));
      expect(open.barOfSwap[firstOpen], 0);
    });

    test('the measure reports the SAME tempo with and without hi-hats', () {
      // §6.5-e, the parallel measurement. The measure moves nothing here; it
      // runs beside the density guard so both verdicts can be read off the same
      // material. This is the acceptance criterion's core in one line: hats do
      // not change what the grid thinks the tempo is.
      //
      // Measured: 139.38 bpm both ways (the candidate grid is 1.34 % apart, so
      // 140 reads as 139.38), precision 1.000 without hats and 0.500 with them
      // — the hats are explained as sitting between the beats, which is exactly
      // what they are.
      double? bpmOf({required bool hats}) {
        final g = GridEngine()
          ..applyRemoteConfig(<String, dynamic>{'bex_enabled': 1});
        final hits = _hits();
        // Hats exactly between consecutive kicks, from the SAME list — the
        // earlier version placed them from the frame the last beat was noticed
        // in, which smeared them by up to a frame and dragged the fit 0.55 %.
        final hatUs = <int>[
          for (var i = 1; i < hits.length; i++)
            if (hits[i].tUs - hits[i - 1].tUs < 700000)
              (hits[i].tUs + hits[i - 1].tUs) ~/ 2,
        ];
        var hj = 0;
        var hi = 0;
        for (var tUs = 0; tUs < _endUs; tUs += _frameUs) {
          var isBeat = false;
          var bar = 0;
          while (hi < hits.length && hits[hi].tUs < tUs + _frameUs) {
            isBeat = true;
            bar = hits[hi].barPos;
            hi++;
          }
          var isHat = false;
          while (hj < hatUs.length && hatUs[hj] < tUs + _frameUs) {
            if (hatUs[hj] >= tUs) isHat = hats;
            hj++;
          }
          g.ingest(GridInput(
            nowUs: tUs,
            bpm: tUs < _cutUs ? 124 : 140,
            bpmConfidence: 0.88,
            snrNorm: 0.8,
            energy: 0.65,
            beatDetected: isBeat,
            attackDetected: isBeat || isHat,
            attackStrength: isBeat ? 0.833 : (isHat ? 0.498 : 0),
            beatInBar: isBeat ? bar : null,
            meter: Meter.fourFour,
          ));
        }
        return g.explanation?.bpm;
      }

      final clean = bpmOf(hats: false);
      final withHats = bpmOf(hats: true);
      expect(clean, isNotNull);
      expect(withHats, isNotNull);
      // Tight, because the candidate grid is no longer the answer: the winning
      // period is fitted to the events it explains (§15.36), so the standing
      // -0.44 % of the grid is gone and both readings land on the tempo itself.
      expect(withHats, closeTo(clean!, 0.5),
          reason: 'kick-only $clean, kick+hat $withHats');
      expect(clean, closeTo(140, 0.2), reason: 'kick-only $clean');
    });

    test('epochs: the cut mints, and nothing grinds', () {
      final r = _play();
      int idsIn(int fromUs, int toUs) {
        final ids = <int>{};
        r.epochIdAt.forEach((t, id) {
          if (t >= fromUs && t < toUs) ids.add(id);
        });
        return ids.length;
      }

      // At the cut it MUST mint — a grid that mints nothing there is the
      // failure the noisy-estimate test exists for. Measured: 2 ids in 6 s.
      expect(idsIn(44000000, 50000000), greaterThan(1));
      // And nowhere may it grind: 9 ids in 34 s of steady material, nearly all
      // of them phase nudges rather than mints.
      expect(idsIn(10000000, 44000000), lessThan(30));
      expect(idsIn(55000000, 89000000), lessThan(30));
    });
  });
}
