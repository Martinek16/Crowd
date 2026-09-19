// test/audio/color_metronome_stride_two_test.dart
//
// cm_stride_two — the cadence is a tempo THRESHOLD with hysteresis, not a
// division of a fixed millisecond target, and the stride is {1, 2}.
//
// The owner's rule: "first beat, no waiting; if too fast, every second; never
// third or fourth." What cm_target_ms = 1100 does instead is round(1100/beatMs)
// clamped 1-4, with nothing from the music in it. Measured on ea389196 (428
// gaps, 144.3 BPM): 3 beats 29.9 %, 4 beats 33.6 % — 72 % of gaps are three
// beats or longer.
//
// These tests try to break the threshold rather than confirm it: the default
// must be byte-identical, the clamp must hold on every path INCLUDING the
// accent and breakdown ones that can ask for 4, the dead band must actually
// resist flapping, and the 180 BPM ceiling must be respected — above it a
// stride of 1 collides with the 334 ms absolute floor.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/color_metronome.dart';

/// 130 BPM as a beat interval — the threshold chosen from the locked-window
/// BPM distribution, where it splits the fleet's locked time 49/51.
const double kSlowMs130 = 461.5;

double _beat(double bpm) => 60000.0 / bpm;

ColorMetronome _cm({required bool strideTwo, double targetMs = 1100}) {
  final cm = ColorMetronome()
    ..enabled = true
    ..targetMs = targetMs
    ..slowMs = kSlowMs130
    ..strideHoldMs = 0 // no commitment timer unless a test asks for one
    ..minGapFrac = 0
    ..strideTwoOnly = strideTwo;
  return cm;
}

/// Runs [beats] grid ticks at [bpm] and returns the stride the module settled
/// on, plus how many of those ticks asked for a colour.
({int stride, int swaps}) _run(
  ColorMetronome cm, {
  required double bpm,
  int beats = 40,
  bool breakdown = false,
}) {
  final beatMs = _beat(bpm);
  var t = 0.0;
  var swaps = 0;
  for (var i = 0; i < beats; i++) {
    if (cm.onTick(
      nowMs: t,
      bpm: bpm,
      locked: true,
      bpmConf: 0.9,
      isDownbeat: i % 4 == 0,
      breakdown: breakdown,
      dropEdge: false,
    )) {
      swaps++;
    }
    t += beatMs;
  }
  return (stride: cm.stride, swaps: swaps);
}

void main() {
  group('off — byte-identical to today', () {
    test('the target still owns the stride at every tempo', () {
      // round(1100 / beatMs) clamped 1-4: this is the behaviour being replaced,
      // and it must be untouched with the flag off.
      for (final bpm in <double>[85, 100, 128, 144, 160, 192]) {
        final cm = _cm(strideTwo: false);
        final r = _run(cm, bpm: bpm);
        final expected = (1100 / _beat(bpm)).round().clamp(1, 4);
        expect(r.stride, expected,
            reason: 'bpm=$bpm changed with the flag off');
      }
    });

    test('the target reaches 3 and 4 with the flag off — the defect', () {
      // Guards the premise. If this stops being true the flag is solving
      // nothing and the finding has moved.
      expect(_run(_cm(strideTwo: false), bpm: 144).stride, greaterThanOrEqualTo(3));
      expect(_run(_cm(strideTwo: false), bpm: 192).stride, greaterThanOrEqualTo(3));
    });
  });

  group('on — never 3, never 4, on any path', () {
    test('no tempo in the live range produces a stride above 2', () {
      for (var bpm = 80.0; bpm <= 192.0; bpm += 2.0) {
        final r = _run(_cm(strideTwo: true), bpm: bpm);
        expect(r.stride, lessThanOrEqualTo(2),
            reason: 'bpm=$bpm settled on stride ${r.stride}');
        expect(r.stride, greaterThanOrEqualTo(1));
      }
    });

    test('a breakdown cannot smuggle 4 back in', () {
      // breakStride defaults to 4 and is a separate path from the target.
      final cm = _cm(strideTwo: true)..breakStride = 4;
      final r = _run(cm, bpm: 128, breakdown: true);
      expect(r.stride, lessThanOrEqualTo(2));
    });

    test('the accent path cannot either', () {
      final cm = _cm(strideTwo: true)..useAccent = true;
      final beatMs = _beat(128);
      var t = 0.0;
      for (var i = 0; i < 16; i++) {
        cm.onTick(
          nowMs: t,
          bpm: 128,
          locked: true,
          bpmConf: 0.9,
          isDownbeat: i % 4 == 0,
          breakdown: false,
          dropEdge: false,
          accentCycle: 4,
          accentPhase: i % 4,
        );
        t += beatMs;
      }
      expect(cm.stride, lessThanOrEqualTo(2));
    });
  });

  group('the threshold behaves like a threshold', () {
    test('clearly slow runs every beat', () {
      // 90 BPM: 667 ms beat, far above the 499 ms release edge.
      expect(_run(_cm(strideTwo: true), bpm: 90).stride, 1);
    });

    test('clearly fast runs every second beat', () {
      // 160 BPM: 375 ms beat, below the 425 ms engage edge.
      expect(_run(_cm(strideTwo: true), bpm: 160).stride, 2);
    });

    test('the dead band holds what it was given — and that is the point', () {
      // 128 BPM (469 ms) sits between the engage edge (425) and the release
      // edge (499), so the stride is PATH DEPENDENT by design. The fleet's
      // locked median is 132.6 BPM, i.e. inside this band, so this is not a
      // corner case — it is where most of the material lives.
      final fromSlow = _cm(strideTwo: true);
      _run(fromSlow, bpm: 90, beats: 8); // settle at 1
      _run(fromSlow, bpm: 128, beats: 24);
      expect(fromSlow.stride, 1, reason: 'entered slow, should hold 1');

      final fromFast = _cm(strideTwo: true);
      _run(fromFast, bpm: 170, beats: 8); // settle at 2
      _run(fromFast, bpm: 128, beats: 24);
      expect(fromFast.stride, 2, reason: 'entered fast, should hold 2');
    });

    test('the commitment timer resists a brief excursion', () {
      final cm = _cm(strideTwo: true)..strideHoldMs = 5000;
      _run(cm, bpm: 90, beats: 8);
      expect(cm.stride, 1);
      // Two beats at a fast tempo is far under strideHoldMs: must not flip.
      _run(cm, bpm: 170, beats: 2);
      expect(cm.stride, 1, reason: 'flipped inside the commitment timer');
    });
  });

  group('the 334 ms floor ceiling', () {
    test('stride 2 never reaches the floor, even at bpm_range_max', () {
      // 192 BPM: 2 x 312.5 = 625 ms, clear of 334.
      expect(_beat(192) * 2, greaterThan(334.0));
    });

    test('stride 1 DOES reach it above 180 BPM — the hard ceiling', () {
      // Records why any future threshold must sit at or below 180 BPM: above
      // that, a stride of 1 collides with the absolute floor and the second
      // event is discarded as blocks.abs.
      expect(_beat(181), lessThan(334.0));
      expect(_beat(179), greaterThan(334.0));
      // And with the 130 BPM threshold the fast side is stride 2 there anyway.
      expect(_run(_cm(strideTwo: true), bpm: 181).stride, 2);
    });
  });
}
