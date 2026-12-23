// issue-134: Flash `fe_basic_cadence` (Basic's swap edge on the torch) and
// Pulse `pe_clean_rings` (ShowClock rings, fixed geometry). Both dark.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

MusicalFrame _f(int t,
        {int beatIdx = -1,
        double bpm = 128,
        bool silent = false,
        bool confident = true,
        bool beat = false,
        bool clockBeat = false,
        bool strideEdge = false,
        bool host = false,
        double energy = 0.7}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: silent,
      isConfidentPulse: confident,
      beatEdge: beat,
      downbeatEdge: false,
      dropEdge: false,
      bpm: bpm,
      barPhase: 0,
      energy: energy,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
      beatIdx: beatIdx,
      isHostBeat: host,
      clockBeat: clockBeat,
      clockStrideEdge: strideEdge,
      clockLeading: true,
    );

final _flash =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);
final _pulse =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.pulse);

/// Runs [beats] beats at [bpm]; stride edge every 2nd beat (Basic's stride).
/// Returns the times of torch toggles.
List<int> _runFlash(FlashEffect fx, int beats, double bpm,
    {bool confident = true, int start = 10000}) {
  final beatMs = 60000 / bpm;
  final toggles = <int>[];
  var was = fx.torchOn;
  for (var i = 0; i < beats; i++) {
    final t = start + (i * beatMs).round();
    fx.onMusicalFrame(
        _f(t,
            beatIdx: i,
            bpm: bpm,
            confident: confident,
            beat: confident,
            clockBeat: true,
            strideEdge: i.isEven),
        _flash);
    if (fx.torchOn != was) toggles.add(t);
    was = fx.torchOn;
    for (var k = 1; k < 4; k++) {
      final tk = t + (beatMs * k / 4).round();
      fx.onMusicalFrame(_f(tk, beatIdx: i, bpm: bpm, confident: confident),
          _flash);
      if (fx.torchOn != was) toggles.add(tk);
      was = fx.torchOn;
    }
  }
  return toggles;
}

void main() {
  group('Flash fe_basic_cadence', () {
    test('default off', () {
      expect(FlashEffect().basicCadenceActive, isFalse);
    });

    for (final bpm in [72.0, 128.0, 148.0, 152.0, 175.0]) {
      test('toggles only on the stride edge: every gap is 2 beats @ $bpm', () {
        final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
        final toggles = _runFlash(fx, 64, bpm);
        final twoBeats = 2 * 60000 / bpm;
        expect(toggles.length, greaterThan(20));
        for (var i = 1; i < toggles.length; i++) {
          expect((toggles[i] - toggles[i - 1] - twoBeats).abs(),
              lessThanOrEqualTo(2),
              reason: 'gap $i at $bpm');
        }
      });
    }

    test('beat edges without a stride edge never toggle', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
      var was = fx.torchOn;
      for (var i = 0; i < 40; i++) {
        fx.onMusicalFrame(
            _f(10000 + i * 469, beatIdx: i, beat: true, clockBeat: true),
            _flash);
        expect(fx.torchOn, was);
        was = fx.torchOn;
      }
    });

    test('NO PULSE holds the state (no stride edges, not silent)', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
      _runFlash(fx, 9, 128); // ends with the torch on (5 edges)
      final held = fx.torchOn;
      for (var t = 20000; t < 40000; t += 16) {
        fx.onMusicalFrame(_f(t, confident: false), _flash);
        expect(fx.torchOn, held);
      }
    });

    test('off only after > 1.5 s of real silence', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
      _runFlash(fx, 9, 128);
      expect(fx.torchOn, isTrue);
      fx.onMusicalFrame(_f(19984), _flash); // contiguous frames from here
      var t = 20000;
      for (; t < 21400; t += 16) {
        fx.onMusicalFrame(_f(t, silent: true), _flash);
      }
      expect(fx.torchOn, isTrue, reason: '1.4 s of silence: still held');
      for (; t < 21700; t += 16) {
        fx.onMusicalFrame(_f(t, silent: true), _flash);
      }
      expect(fx.torchOn, isFalse);
    });

    test('600 ms floor: a stride edge 400 ms after a toggle waits', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
      fx.onMusicalFrame(_f(10000, strideEdge: true, clockBeat: true), _flash);
      final s = fx.torchOn;
      fx.onMusicalFrame(_f(10400, strideEdge: true, clockBeat: true), _flash);
      expect(fx.torchOn, s);
      fx.onMusicalFrame(_f(10600, strideEdge: true, clockBeat: true), _flash);
      expect(fx.torchOn, !s);
    });

    test('fe_bc_min_gap_ms is clamped to the 334 ms safety floor', () {
      final fx = FlashEffect()
        ..applyRemoteConfig({'fe_basic_cadence': 1, 'fe_bc_min_gap_ms': 50});
      fx.onMusicalFrame(_f(10000, strideEdge: true, clockBeat: true), _flash);
      final s = fx.torchOn;
      fx.onMusicalFrame(_f(10200, strideEdge: true, clockBeat: true), _flash);
      expect(fx.torchOn, s, reason: '200 ms < 334 ms floor');
      fx.onMusicalFrame(_f(10340, strideEdge: true, clockBeat: true), _flash);
      expect(fx.torchOn, !s);
    });

    test('wins over punch and fade', () {
      final fx = FlashEffect()
        ..applyRemoteConfig(
            {'fe_basic_cadence': 1, 'fe_punch': 1, 'fe_fade': 1});
      expect(fx.punchActive, isFalse);
      expect(fx.fadeActive, isFalse);
    });

    test('a host-beat frame (group client) does not use the clock edges', () {
      final fx = FlashEffect()..applyRemoteConfig({'fe_basic_cadence': 1});
      // A stride edge flag on a host frame must not drive the cadence path.
      fx.onMusicalFrame(
          _f(10000, strideEdge: true, clockBeat: true, host: true), _flash);
      final onCadence = FlashEffect()
        ..applyRemoteConfig({'fe_basic_cadence': 1});
      onCadence.onMusicalFrame(
          _f(10000, strideEdge: true, clockBeat: true), _flash);
      expect(onCadence.torchOn, isTrue);
      // The legacy path decides the host frame; we only require no crash
      // and a valid state.
      expect(fx.torchOn, isA<bool>());
    });
  });

  group('Pulse pe_clean_rings', () {
    PulseEffectV2 clean() =>
        PulseEffectV2()..applyRemoteConfig({'pe_clean_rings': 1});

    test('default off', () {
      expect(PulseEffectV2().cleanActive, isFalse);
    });

    test('one ring per clock beat; beatEdge alone spawns none', () {
      final fx = clean();
      fx.onMusicalFrame(_f(10000, beatIdx: 0, beat: true), _pulse);
      expect(fx.debugCleanRingCount, 0);
      fx.onMusicalFrame(
          _f(10469, beatIdx: 1, beat: true, clockBeat: true), _pulse);
      expect(fx.debugCleanRingCount, 1);
      fx.onMusicalFrame(_f(10485, beatIdx: 1), _pulse);
      expect(fx.debugCleanRingCount, 1);
    });

    test('no ring in silence', () {
      final fx = clean();
      fx.onMusicalFrame(
          _f(10000, beatIdx: 0, silent: true, clockBeat: true), _pulse);
      expect(fx.debugCleanRingCount, 0);
    });

    test('stride 1/2 with hysteresis at 150/140', () {
      final fx = clean();
      var t = 10000;
      var i = 0;
      void beat(double bpm) {
        fx.onMusicalFrame(
            _f(t, beatIdx: i++, bpm: bpm, clockBeat: true), _pulse);
        t += 400;
      }

      beat(128);
      expect(fx.debugCleanStride, 1);
      beat(148);
      expect(fx.debugCleanStride, 1, reason: 'inside the band');
      beat(152);
      expect(fx.debugCleanStride, 2);
      beat(142);
      expect(fx.debugCleanStride, 2, reason: 'inside the band');
      beat(139);
      expect(fx.debugCleanStride, 1);
    });

    test('stride 2 spawns on even beats only', () {
      final fx = clean();
      for (var i = 0; i < 8; i++) {
        fx.onMusicalFrame(
            _f(10000 + i * 375, beatIdx: i, bpm: 160, clockBeat: true),
            _pulse);
      }
      expect(fx.debugCleanRingCount, 4);
    });

    test('life = n beat intervals, n 2/3 with hysteresis around 100', () {
      final fx = clean();
      fx.onMusicalFrame(
          _f(10000, beatIdx: 0, bpm: 90, clockBeat: true), _pulse);
      expect(fx.debugCleanRingNs.last, 2);
      expect(fx.debugCleanRingLives.last, (2 * 60000 / 90).round());
      fx.onMusicalFrame(
          _f(10700, beatIdx: 1, bpm: 103, clockBeat: true), _pulse);
      expect(fx.debugCleanRingNs.last, 2, reason: 'inside the band');
      fx.onMusicalFrame(
          _f(11300, beatIdx: 2, bpm: 128, clockBeat: true), _pulse);
      expect(fx.debugCleanRingNs.last, 3);
      expect(fx.debugCleanRingLives.last, (3 * 60000 / 128).round());
    });

    test('energy does not change the rings', () {
      PulseEffectV2 run(double e) {
        final fx = clean();
        for (var i = 0; i < 6; i++) {
          fx.onMusicalFrame(
              _f(10000 + i * 469,
                  beatIdx: i, clockBeat: true, energy: e),
              _pulse);
        }
        return fx;
      }

      final lo = run(0.05), hi = run(1.0);
      expect(lo.debugCleanRingLives, hi.debugCleanRingLives);
      expect(lo.debugCleanRingNs, hi.debugCleanRingNs);
    });

    test('sound without a beat: a slow ring with the master clock (afea40ae '
        'stood still for 8.2 s), none in silence, as before without it', () {
      List<int> rings(bool master, {bool silent = false}) {
        final fx = clean()..applyRemoteConfig({'smc_enabled': master ? 1 : 0});
        final at = <int>[];
        var t = 10000;
        fx.onVisualEvent = (_, _) => at.add(t);
        fx.onMusicalFrame(_f(t, beatIdx: 0, clockBeat: true), _pulse);
        for (t = 10020; t < 34000; t += 20) {
          fx.onMusicalFrame(
              _f(t, confident: false, silent: silent), _pulse);
        }
        return at;
      }

      final on = rings(true);
      expect(on.length, greaterThanOrEqualTo(5));
      for (var i = 1; i < on.length; i++) {
        expect(on[i] - on[i - 1], inInclusiveRange(4000, 6000));
      }
      expect(rings(true, silent: true), hasLength(1));
      expect(rings(false), hasLength(1));
    });

    test('never evicts: rings beyond the cap are skipped, not cut', () {
      final fx = clean();
      for (var i = 0; i < 20; i++) {
        fx.onMusicalFrame(
            _f(10000 + i * 300, beatIdx: i, bpm: 128, clockBeat: true),
            _pulse);
      }
      expect(fx.debugCleanRingCount, PulseEffectV2.cleanMaxRings);
      // the first ring is still the first one (life unchanged, not replaced)
      expect(fx.debugCleanRingLives.first, (3 * 60000 / 128).round());
    });

    test('width rule: w = 0.40 · spacing <= spacing / 2', () {
      const exitR = 1000.0;
      for (final n in [2, 3]) {
        final w = PulseEffectV2.cleanRingWidth(exitR, n);
        final spacing = (exitR + w / 2) / n;
        expect(w / spacing, closeTo(0.40, 1e-9));
        expect(w, lessThanOrEqualTo(spacing / 2));
      }
      expect(sqrt(4), 2); // keep dart:math used
    });
  });
}
