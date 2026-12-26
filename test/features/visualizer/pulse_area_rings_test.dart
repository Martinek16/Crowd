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

  test('with the second full, no kind of Pulse ring is born', () {
    for (final cfg in <Map<String, dynamic>>[
      {'pe_clean_rings': 1, 'pe_cr_area': 1, 'pe_cr_smooth': 1},
      {'pe_sharp': 1},
      {'pe_sharp': 1, 'pe_adapt': 1},
      {'pe_v2': 1},
      <String, dynamic>{},
    ]) {
      int rings({required bool full}) {
        final fx = PulseEffectV2()
          ..applyRemoteConfig({...cfg, 'smc_enabled': 1});
        fx.safetySeam.applyRemoteConfig({'smc_enabled': 1});
        var now = 0, born = 0;
        fx.safetyClockMs = () => now;
        fx.onVisualEvent = (p, _) {
          if (p == 'pu') born++;
        };
        for (var i = 1; i < 600; i++) {
          now = i * 16;
          if (full) {
            while (fx.safetySeam.chargeRing(now)) {}
          }
          fx.onMusicalFrame(
              _f(now, bpm: 120, beatIdx: now ~/ 500, beat: now % 500 < 16),
              _pulse);
        }
        return born + fx.debugWaveCount + fx.debugCleanRingCount;
      }

      expect(rings(full: false), greaterThan(0), reason: '$cfg');
      expect(rings(full: true), 0, reason: '$cfg');
    }
  });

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

    test('pe_cr_stride_2 locks 2-beat cadence and spawns on dropEdge', () {
      final fx = PulseEffectV2()
        ..applyRemoteConfig({
          'pe_clean_rings': 1,
          'pe_cr_smooth': 1,
          'pe_cr_stride_2': 1,
        });
      expect(fx.crStride2Active, isTrue);

      // Even beat spawns, odd beat skips -> 2 rings across 4 beats at 128 BPM.
      for (int b = 0; b < 4; b++) {
        fx.onMusicalFrame(
            _f(1000 + b * 470, bpm: 128, beatIdx: b, beat: true), _pulse);
      }
      expect(fx.debugCleanRingCount, 2);

      // Guaranteed spawn on dropEdge even on an odd beat index.
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 3100,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: true,
          bpm: 128,
          barPhase: 0,
          energy: 0.9,
          subBass: 0.8,
          spectralCentroid: 0.5,
          brightnessEnv: 1.0,
          beatIdx: 5,
          clockBeat: false,
          clockLeading: true,
        ),
        _pulse,
      );
      expect(fx.debugCleanRingCount, 3);
    });
  });

  group('Flash fe_bc_drop_on (issue-143)', () {
    test('pre-drop breath dips dark and dropEdge guarantees torch ON', () {
      final fx = FlashEffect()
        ..applyRemoteConfig({
          'fe_basic_cadence': 1,
          'fe_bc_drop_on': 1,
          'fe_bc_min_gap_ms': 600,
        });
      final settings = VisualizerSettings(
          palette: ColorPalette.nature, style: EffectStyle.flash);

      // Turn torch ON on normal stride edge at t=1000.
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1000,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: true,
          downbeatEdge: true,
          dropEdge: false,
          bpm: 128,
          barPhase: 0,
          energy: 0.7,
          subBass: 0.5,
          spectralCentroid: 0.5,
          brightnessEnv: 0.8,
          clockBeat: true,
          clockStrideEdge: true,
          clockLeading: true,
        ),
        settings,
      );
      expect(fx.torchOn, isTrue);

      // Pre-drop breath at t=1400 (>= 334 ms WCAG floor) dips torch OFF.
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1400,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: false,
          bpm: 128,
          barPhase: 0,
          energy: 0.2,
          subBass: 0.05,
          spectralCentroid: 0.3,
          brightnessEnv: 0.4,
          clockBeat: false,
          clockStrideEdge: false,
          clockLeading: true,
          isPreDropBreath: true,
        ),
        settings,
      );
      expect(fx.torchOn, isFalse);

      // Coasting clockStrideEdge during the same pre-drop breath at t=1700
      // MUST NOT flip the torch back ON before the drop!
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1700,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: true,
          downbeatEdge: false,
          dropEdge: false,
          bpm: 128,
          barPhase: 0,
          energy: 0.2,
          subBass: 0.05,
          spectralCentroid: 0.3,
          brightnessEnv: 0.4,
          clockBeat: true,
          clockStrideEdge: true,
          clockLeading: true,
          isPreDropBreath: true,
        ),
        settings,
      );
      expect(fx.torchOn, isFalse);

      // Drop hits at t=1800 (400 ms after dip: < 600 ms groove floor, >= 334 ms WCAG!)
      // -> MUST explode ON!
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 1800,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: true,
          bpm: 128,
          barPhase: 0,
          energy: 0.95,
          subBass: 0.9,
          spectralCentroid: 0.5,
          brightnessEnv: 1.0,
          clockBeat: false,
          clockStrideEdge: false,
          clockLeading: true,
        ),
        settings,
      );
      expect(fx.torchOn, isTrue);

      // Another dropEdge while already ON must KEEP torch ON (never flip OFF).
      fx.onMusicalFrame(
        const MusicalFrame(
          nowMs: 2500,
          isSilent: false,
          isConfidentPulse: true,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: true,
          bpm: 128,
          barPhase: 0,
          energy: 0.95,
          subBass: 0.9,
          spectralCentroid: 0.5,
          brightnessEnv: 1.0,
          clockBeat: true,
          clockStrideEdge: true,
          clockLeading: true,
        ),
        settings,
      );
      expect(fx.torchOn, isTrue);
    });
  });
}
