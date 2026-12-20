// issue-138: Pulse `pe_cr_area` — clean rings that move evenly through the
// screen AREA, so the share of the screen in colour B stays constant.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = Size(390, 844);
final _pulse =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.pulse);

MusicalFrame _f(int t, {required double bpm, int beatIdx = -1, bool beat = false}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: false,
      isConfidentPulse: true,
      beatEdge: beat,
      downbeatEdge: false,
      dropEdge: false,
      bpm: bpm,
      barPhase: 0,
      energy: 0.7,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
      beatIdx: beatIdx,
      clockBeat: beat,
      clockLeading: true,
    );

/// [seconds] of 60 fps frames, a clock beat every 60000/[bpm] ms (+[jitterMs]
/// alternating). Returns the B share of the screen, sampled after [warmS].
List<double> _shares(PulseEffectV2 fx, double bpm,
    {double seconds = 20, double warmS = 8, int jitterMs = 0}) {
  final beatMs = 60000 / bpm;
  final out = <double>[];
  var nextBeat = 1000.0;
  var i = 0;
  var lastT = 0;
  for (var t = 0; t < seconds * 1000; t += 16) {
    final isBeat = t >= nextBeat;
    if (isBeat) {
      i++;
      nextBeat += beatMs + (i.isEven ? jitterMs : -jitterMs);
    }
    fx.onMusicalFrame(_f(t, bpm: bpm, beatIdx: i, beat: isBeat), _pulse);
    final rec = ui.PictureRecorder();
    fx.paint(Canvas(rec), _size, const Color(0xFF203040),
        const Color(0xFFC06F1E), _pulse, (t - lastT).toDouble());
    rec.endRecording().dispose();
    lastT = t;
    if (t >= warmS * 1000) out.add(fx.cleanBShare(_size));
  }
  return out;
}

double _swing(List<double> v) => v.reduce(max) - v.reduce(min);

PulseEffectV2 _fx({bool area = false, double? share}) => PulseEffectV2()
  ..applyRemoteConfig({
    'pe_clean_rings': 1,
    if (area) 'pe_cr_area': 1,
    'pe_cr_b_share': ?share,
  });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rectDiscShare', () {
    test('0 at the centre, 1 past the corner, monotone', () {
      expect(PulseEffectV2.rectDiscShare(195, 422, 0), 0);
      expect(PulseEffectV2.rectDiscShare(195, 422, 465), closeTo(1, 1e-9));
      var prev = 0.0;
      for (var r = 1.0; r < 470; r += 3) {
        final v = PulseEffectV2.rectDiscShare(195, 422, r);
        expect(v, greaterThanOrEqualTo(prev));
        prev = v;
      }
    });

    test('a small circle is pi r^2 of the screen', () {
      final v = PulseEffectV2.rectDiscShare(195, 422, 100);
      expect(v, closeTo(pi * 100 * 100 / (390 * 844), 1e-9));
    });

    test('matches a point count past the short side', () {
      const a = 195.0, b = 422.0, r = 300.0;
      var inside = 0, all = 0;
      for (var x = -a; x < a; x += 1.5) {
        for (var y = -b; y < b; y += 1.5) {
          all++;
          if (x * x + y * y <= r * r) inside++;
        }
      }
      expect(PulseEffectV2.rectDiscShare(a, b, r), closeTo(inside / all, 0.003));
      expect(PulseEffectV2.rectDiscShare(b, a, r),
          PulseEffectV2.rectDiscShare(a, b, r));
    });
  });

  group('pe_cr_area', () {
    test('default off; needs pe_clean_rings', () {
      expect(PulseEffectV2().crAreaActive, isFalse);
      expect((PulseEffectV2()..applyRemoteConfig({'pe_cr_area': 1})).crAreaActive,
          isFalse);
      expect(_fx(area: true).crAreaActive, isTrue);
    });

    test('off (radial rings): the B share swings > 10 points per beat', () {
      final s = _shares(_fx(), 90); // n = 2
      expect(_swing(s), greaterThan(0.10));
    });

    for (final bpm in [90.0, 128.0, 160.0]) {
      test('on: the B share is constant at $bpm BPM (±1 point)', () {
        final s = _shares(_fx(area: true), bpm);
        final mean = s.reduce((a, b) => a + b) / s.length;
        expect(mean, closeTo(0.40, 0.01));
        expect(_swing(s), lessThan(0.02));
      });
    }

    test('pe_cr_b_share sets the share and is clamped', () {
      final s = _shares(_fx(area: true, share: 0.30), 110);
      expect(s.reduce((a, b) => a + b) / s.length, closeTo(0.30, 0.01));
      expect(_fx(area: true, share: 0.9).crShare, 0.50);
      expect(_fx(area: true, share: 0.0).crShare, 0.25);
    });

    test('on: jittered beats (±20 ms) keep it within ±3 points', () {
      final s = _shares(_fx(area: true), 120, jitterMs: 20);
      expect(_swing(s), lessThan(0.06));
    });

    test('rings never overlap and never cover the whole screen', () {
      final s = _shares(_fx(area: true), 100);
      expect(s.reduce(max), lessThan(0.6));
      expect(s.reduce(min), greaterThan(0.2));
    });
  });

  group('pe_cr_smooth', () {
    test('default off; needs pe_clean_rings', () {
      expect(PulseEffectV2().crSmoothActive, isFalse);
      expect(
        (PulseEffectV2()..applyRemoteConfig({'pe_cr_smooth': 1})).crSmoothActive,
        isFalse,
      );
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_clean_rings': 1, 'pe_cr_smooth': 1});
      expect(fx.crSmoothActive, isTrue);
    });

    test('newer faster-tempo ring can never overtake older ring', () {
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_clean_rings': 1, 'pe_cr_smooth': 1});

      // Spawn ring 1 at slow 95 BPM.
      fx.onMusicalFrame(_f(1000, bpm: 95, beatIdx: 0, beat: true), _pulse);
      var rec = ui.PictureRecorder();
      fx.paint(Canvas(rec), _size, const Color(0xFF203040),
          const Color(0xFFC06F1E), _pulse, 250.0);
      rec.endRecording().dispose();

      // Sudden tempo jump to 145 BPM -> spawn ring 2.
      fx.onMusicalFrame(_f(1250, bpm: 145, beatIdx: 1, beat: true), _pulse);

      // Step many frames and assert ring 0 is ALWAYS strictly ahead of ring 1!
      for (int i = 0; i < 40; i++) {
        rec = ui.PictureRecorder();
        fx.paint(Canvas(rec), _size, const Color(0xFF203040),
            const Color(0xFFC06F1E), _pulse, 16.67);
        rec.endRecording().dispose();
        final ps = fx.debugCleanRingProgress;
        if (ps.length >= 2) {
          expect(ps[0], greaterThan(ps[1]),
              reason: 'older ring must stay strictly ahead of newer ring');
        }
      }
    });
  });
}
