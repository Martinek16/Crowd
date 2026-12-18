// issue-136: Flash basic-cadence guards — `fe_bc_min_beats` (no 1-beat
// gaps on tempo jumps) and `fe_bc_defer` (a blocked edge fires on the next
// beat instead of being dropped). Both dark.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

MusicalFrame _f(int t,
        {double bpm = 128,
        bool silent = false,
        bool clockBeat = false,
        bool strideEdge = false}) =>
    MusicalFrame(
      nowMs: t,
      isSilent: silent,
      isConfidentPulse: true,
      beatEdge: clockBeat,
      downbeatEdge: false,
      dropEdge: false,
      bpm: bpm,
      barPhase: 0,
      energy: 0.7,
      subBass: 0.3,
      spectralCentroid: 0.5,
      brightnessEnv: 0.8,
      beatIdx: -1,
      isHostBeat: false,
      clockBeat: clockBeat,
      clockStrideEdge: strideEdge,
      clockLeading: true,
    );

final _flash =
    VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.flash);

/// Feeds beats at [bpm]; [edgeAt] says which beat indices carry a stride
/// edge. Returns toggle times.
List<int> _run(FlashEffect fx, double bpm, int beats, bool Function(int) edgeAt,
    {int start = 10000}) {
  final beatMs = 60000 / bpm;
  final toggles = <int>[];
  var was = fx.torchOn;
  for (var i = 0; i < beats; i++) {
    final t = start + (i * beatMs).round();
    fx.onMusicalFrame(
        _f(t, bpm: bpm, clockBeat: true, strideEdge: edgeAt(i)), _flash);
    if (fx.torchOn != was) toggles.add(t);
    was = fx.torchOn;
  }
  return toggles;
}

List<double> _gapsInBeats(List<int> t, double bpm) => [
      for (var i = 1; i < t.length; i++) (t[i] - t[i - 1]) * bpm / 60000,
    ];

void main() {
  const on = {'fe_basic_cadence': 1};

  group('bcFloorMs', () {
    test('off or bad tempo → the ms floor', () {
      expect(FlashEffect.bcFloorMs(600, 0, 128), 600);
      expect(FlashEffect.bcFloorMs(600, 1.5, double.nan), 600);
      expect(FlashEffect.bcFloorMs(600, 1.5, 0), 600);
    });
    test('1.5 beats at 128 BPM = 703 ms, never below the ms floor', () {
      expect(FlashEffect.bcFloorMs(600, 1.5, 128), 703);
      expect(FlashEffect.bcFloorMs(600, 1.5, 200), 600);
    });
    test('tempo clamped: a 10 BPM reading cannot stretch it past 2.25 s', () {
      expect(FlashEffect.bcFloorMs(600, 1.5, 10), 2250);
    });
  });

  test('config clamps and defaults', () {
    final fx = FlashEffect()
      ..applyRemoteConfig({...on, 'fe_bc_min_beats': 99, 'fe_bc_defer': 1});
    expect(fx.basicCadencePending, isFalse);
    // 99 → 4 beats: at 120 BPM edges every 2 beats are all too close
    // except every other one.
    final t = _run(fx, 120, 40, (i) => i.isEven);
    for (final g in _gapsInBeats(t, 120)) {
      expect(g, greaterThanOrEqualTo(4 - 0.01));
    }
  });

  group('fe_bc_min_beats', () {
    // A tempo jump makes Basic's stride edge land on consecutive beats for
    // a stretch (s1 gaps, field 166 aeef3e58).
    bool burst(int i) => i < 16 ? i.isEven : (i < 24 ? true : i.isEven);

    test('off: the burst passes as 1-beat gaps (the field symptom)', () {
      final fx = FlashEffect()..applyRemoteConfig(on);
      final gaps = _gapsInBeats(_run(fx, 100, 40, burst), 100);
      expect(gaps.where((g) => (g - 1).abs() < 0.05).length, greaterThan(3));
    });

    test('1.5: no gap under 1.5 beats, steady 2-beat stride untouched', () {
      final fx = FlashEffect()
        ..applyRemoteConfig({...on, 'fe_bc_min_beats': 1.5});
      final gaps = _gapsInBeats(_run(fx, 100, 40, burst), 100);
      expect(gaps.every((g) => g >= 1.5 - 0.01), isTrue, reason: '$gaps');
      final fx2 = FlashEffect()
        ..applyRemoteConfig({...on, 'fe_bc_min_beats': 1.5});
      final steady = _gapsInBeats(_run(fx2, 100, 40, (i) => i.isEven), 100);
      expect(steady.every((g) => (g - 2).abs() < 0.02), isTrue);
    });
  });

  group('fe_bc_defer', () {
    test('off: a blocked edge is dropped → 4-beat gap', () {
      final fx = FlashEffect()
        ..applyRemoteConfig({...on, 'fe_bc_min_gap_ms': 1500});
      // 128 BPM, 2-beat edges = 938 ms < 1500 floor: every other edge drops.
      final gaps = _gapsInBeats(_run(fx, 128, 32, (i) => i.isEven), 128);
      expect(gaps.every((g) => (g - 4).abs() < 0.05), isTrue, reason: '$gaps');
    });

    test('on: a just-blocked edge fires a beat late instead of a 4-beat hole',
        () {
      // 128 BPM, 2-beat edges = 938 ms against a 1000 ms floor: every edge
      // after a toggle is 62 ms too early.
      List<double> gaps(bool defer) {
        final fx = FlashEffect()
          ..applyRemoteConfig({
            ...on,
            'fe_bc_min_gap_ms': 1000,
            'fe_bc_defer': defer ? 1 : 0,
          });
        return _gapsInBeats(_run(fx, 128, 40, (i) => i.isEven), 128);
      }

      final off = gaps(false), onG = gaps(true);
      expect(off.every((g) => (g - 4).abs() < 0.05), isTrue, reason: '$off');
      expect(onG.every((g) => (g - 3).abs() < 0.05), isTrue, reason: '$onG');
    });

    test('after a late fire the next early edge is dropped: phase re-locks',
        () {
      // QA trace: 100 BPM, Basic's edges move from even beats (0, 2) to odd
      // beats (3, 5, …). Edge 3 is 1 beat after the toggle on 2 → kept, fires
      // late on beat 4. Edge 5 is then 1 beat early again; deferring it too
      // would keep Flash on even beats for good. It must be dropped so the
      // toggles return to the edges (odd beats).
      final fx = FlashEffect()
        ..applyRemoteConfig({...on, 'fe_bc_min_beats': 1.5, 'fe_bc_defer': 1});
      const bpm = 100.0;
      final t = _run(fx, bpm, 40, (i) => i == 0 || i == 2 || (i >= 3 && i.isOdd));
      final beats = [for (final x in t) ((x - 10000) * bpm / 60000).round()];
      expect(beats.take(3), [0, 2, 4], reason: 'late fire on beat 4: $beats');
      final late = beats.where((b) => b >= 6).toList();
      expect(late, isNotEmpty);
      expect(late.every((b) => b.isOdd), isTrue, reason: '$beats');
    });

    test('a deferred fire followed by an early edge: dropped, not deferred',
        () {
      final fx = FlashEffect()..applyRemoteConfig({...on, 'fe_bc_defer': 1});
      // 120 BPM (500 ms beats), 600 ms floor.
      fx.onMusicalFrame(_f(10000, bpm: 120, clockBeat: true, strideEdge: true),
          _flash); // toggle
      fx.onMusicalFrame(_f(10400, bpm: 120, strideEdge: true), _flash); // kept
      fx.onMusicalFrame(_f(10650, bpm: 120, clockBeat: true), _flash); // fired
      final s1 = fx.torchOn;
      fx.onMusicalFrame(
          _f(11000, bpm: 120, clockBeat: true, strideEdge: true), _flash);
      expect(fx.torchOn, s1, reason: '350 ms after the late fire: blocked');
      expect(fx.basicCadencePending, isFalse, reason: 'dropped, not kept');
      fx.onMusicalFrame(_f(11500, bpm: 120, clockBeat: true), _flash);
      expect(fx.torchOn, s1, reason: 'no stride edge, nothing pending');
      fx.onMusicalFrame(
          _f(12000, bpm: 120, clockBeat: true, strideEdge: true), _flash);
      expect(fx.torchOn, !s1, reason: 'next edge on phase toggles');
    });

    test('turning fe_basic_cadence off and on clears a kept edge', () {
      final fx = FlashEffect()..applyRemoteConfig({...on, 'fe_bc_defer': 1});
      fx.onMusicalFrame(_f(10000, clockBeat: true, strideEdge: true), _flash);
      fx.onMusicalFrame(_f(10300, strideEdge: true), _flash);
      expect(fx.basicCadencePending, isTrue);
      fx.applyRemoteConfig({'fe_basic_cadence': 0});
      fx.applyRemoteConfig({'fe_basic_cadence': 1});
      expect(fx.basicCadencePending, isFalse);
    });

    test('a single blocked edge comes back one beat later, parity kept', () {
      final fx = FlashEffect()..applyRemoteConfig({...on, 'fe_bc_defer': 1});
      // 120 BPM, beat 500 ms. Edge at 0 toggles; an early edge at +400 ms
      // (blocked by the 600 ms floor) is kept and fires on the beat at +500.
      fx.onMusicalFrame(_f(10000, bpm: 120, clockBeat: true, strideEdge: true),
          _flash);
      final s0 = fx.torchOn;
      fx.onMusicalFrame(_f(10400, bpm: 120, strideEdge: true), _flash);
      expect(fx.torchOn, s0);
      expect(fx.basicCadencePending, isTrue);
      fx.onMusicalFrame(_f(10500, bpm: 120), _flash); // not a beat
      expect(fx.torchOn, s0);
      fx.onMusicalFrame(_f(10650, bpm: 120, clockBeat: true), _flash);
      expect(fx.torchOn, !s0);
      expect(fx.basicCadencePending, isFalse);
    });

    test('silence drops a kept edge', () {
      final fx = FlashEffect()..applyRemoteConfig({...on, 'fe_bc_defer': 1});
      fx.onMusicalFrame(_f(10000, clockBeat: true, strideEdge: true), _flash);
      fx.onMusicalFrame(_f(10300, strideEdge: true), _flash);
      expect(fx.basicCadencePending, isTrue);
      fx.onMusicalFrame(_f(10316, silent: true), _flash);
      expect(fx.basicCadencePending, isFalse);
    });

    test('defaults off: identical to issue-134 behaviour', () {
      final a = FlashEffect()..applyRemoteConfig(on);
      final b = FlashEffect()
        ..applyRemoteConfig({...on, 'fe_bc_min_beats': 0, 'fe_bc_defer': 0});
      bool pattern(int i) => i % 3 != 1;
      expect(_run(a, 140, 60, pattern), _run(b, 140, 60, pattern));
    });
  });
}
