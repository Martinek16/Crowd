import 'package:crowd/audio/attack_detector.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/grid_engine.dart';
import 'package:crowd/audio/grid_shadow.dart';
import 'package:flutter_test/flutter_test.dart';

/// §14.-1: every assertion here was confirmed to fall when the thing it names
/// is broken.

const int _hopUs = 10000;

AnalyzedAudio _frame({
  required int tMs,
  double bpm = 120,
  double conf = 0.85,
  bool isBeat = false,
  double osf = 0.05,
  double energy = 0.6,
}) =>
    AnalyzedAudio.zero().copyWith(
      raw: AudioFeatures(
        env: 0.5,
        onset: 0.2,
        bands: const <double>[0.2, 0.4, 0.3, 0.3, 0.2, 0.1],
        rms: 0.4,
        peak: 0.6,
        timestamp: tMs,
        nativeOsf: osf,
      ),
      bpm: bpm,
      bpmConfidence: conf,
      isBeat: isBeat,
      beatIntensity: isBeat ? 0.7 : 0.1,
      energyLevel: energy,
      gateSnr: 24.0,
      gatingMask: 1.0,
      onsetThreshold: 0.5,
      beatsPerBar: 4,
    );

GridShadowRunner _on({bool android = true}) =>
    GridShadowRunner(isAndroid: android)
      ..applyRemoteConfig(<String, dynamic>{'grid_shadow': 1.0});

/// Feeds a steady beat and returns every shadow frame the runner produced.
List<GridShadowFrame> _runSteady(GridShadowRunner r,
    {double bpm = 120, int seconds = 30}) {
  final out = <GridShadowFrame>[];
  final beatMs = (60000 / bpm).round();
  var nextBeatMs = 0;
  for (var t = 0; t < seconds * 1000; t += _hopUs ~/ 1000) {
    final isBeat = t >= nextBeatMs;
    if (isBeat) nextBeatMs += beatMs;
    final f = r.onAnalyzed(_frame(tMs: t, bpm: bpm, isBeat: isBeat));
    if (f != null) out.add(f);
  }
  return out;
}

void main() {
  group('the gate', () {
    test('iOS never runs it, whatever the flag says', () {
      final r = _on(android: false);
      expect(r.enabled, isFalse);
      expect(_runSteady(r), isEmpty);
      expect(r.engine.epoch.id, 0, reason: 'the engine was fed on iOS');
    });

    test('Android with the flag off never runs it either', () {
      final r = GridShadowRunner(isAndroid: true);
      expect(r.enabled, isFalse);
      expect(_runSteady(r), isEmpty);
    });

    test('a config that mentions nothing leaves the flag alone', () {
      final r = _on()..applyRemoteConfig(<String, dynamic>{'unrelated': 1.0});
      expect(r.enabled, isTrue);
      final off = GridShadowRunner(isAndroid: true)
        ..applyRemoteConfig(<String, dynamic>{'unrelated': 1.0});
      expect(off.enabled, isFalse, reason: 'a missing column turned it ON');
    });
  });

  group('it computes and draws nothing', () {
    test('a steady stream reaches GRID_LOCK and a 1 s interval', () {
      final r = _on();
      final frames = _runSteady(r);
      expect(frames, isNotEmpty);
      expect(frames.map((f) => f.mode), contains(GridMode.gridLock));
      expect(r.engine.intervalUs, closeTo(1000000, 20000));
    });

    test('shadow swaps are reported with the gap to the previous one', () {
      final r = _on();
      final swaps = _runSteady(r).where((f) => f.swapped).toList();
      expect(swaps.length, greaterThan(15));
      for (final s in swaps.skip(1)) {
        expect(s.swapGapMs, greaterThanOrEqualTo(334),
            reason: 'the absolute floor does not hold in the shadow either');
      }
    });

    test('the first swap has no gap, and does not report one', () {
      final r = _on();
      final first = _runSteady(r).firstWhere((f) => f.swapped);
      expect(first.swapGapMs, -1,
          reason: 'a gap measured from nothing is not a measurement');
    });

    test('the lock time is the time to the FIRST lock', () {
      final r = _on();
      final frames = _runSteady(r);
      final locked = frames.where((f) => f.lockAfterS != null).toList();
      expect(locked, isNotEmpty);
      final firstLock = locked.first.lockAfterS!;
      expect(locked.last.lockAfterS, closeTo(firstLock, 0.001),
          reason: 'a later lock overwrote the first');
      expect(firstLock, greaterThan(0));
      expect(firstLock, lessThan(10));
    });
  });

  group('the attack delay', () {
    test('the input stream is held back by exactly the detector lookahead', () {
      // If these two ever disagree, every attack lands on the wrong frame and
      // nothing says so. The alignment is the reason the queue is that depth.
      final r = _on();
      var fed = 0;
      GridShadowFrame? last;
      for (var i = 0; i < 10; i++) {
        final f = r.onAnalyzed(_frame(tMs: i * 10));
        fed++;
        if (f != null) last = f;
      }
      expect(last, isNotNull);
      // Frame N produces the shadow frame for N - lookahead.
      expect(last!.tUs, (fed - 1 - AttackDetector.lookaheadFrames) * 10 * 1000);
    });

    test('nothing comes out before the queue has filled', () {
      final r = _on();
      for (var i = 0; i < AttackDetector.lookaheadFrames; i++) {
        expect(r.onAnalyzed(_frame(tMs: i * 10)), isNull);
      }
      expect(r.onAnalyzed(_frame(tMs: 30)), isNotNull);
    });
  });

  group('shadow versus actual', () {
    test('it is the distance to the NEARER tick, not to the next one', () {
      final r = _on();
      _runSteady(r);
      final d = r.onActualSwap();
      expect(d, isNotNull);
      // Half the interval is the worst case; anything beyond means the "next
      // tick" was measured instead of the nearest.
      expect(d!, lessThanOrEqualTo(r.engine.intervalUs! ~/ 2000 + 1));
    });

    test('no grid means no comparison, not a zero', () {
      final r = _on();
      expect(r.onActualSwap(), isNull);
    });

    test('iOS reports nothing to compare', () {
      final r = _on(android: false);
      _runSteady(r);
      expect(r.onActualSwap(), isNull);
    });
  });

  test('reset clears the engine, the detector and the queue', () {
    final r = _on();
    _runSteady(r, seconds: 20);
    expect(r.engine.epoch.id, greaterThan(0));
    r.reset();
    expect(r.engine.epoch.id, 0);
    expect(r.onActualSwap(), isNull);
    // And the queue: the first frames after a reset must not come straight out.
    expect(r.onAnalyzed(_frame(tMs: 0)), isNull);
  });
}
