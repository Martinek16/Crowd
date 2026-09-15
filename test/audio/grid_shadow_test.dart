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
  int beatInBar = 0,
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
      beatInBar: beatInBar,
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

  group('the phase relation between the two paths', () {
    /// A swap aimed exactly at a shadow tick, offset by [offsetMs].
    int? at(GridShadowRunner r, int offsetMs, {double lead = 0}) {
      final e = r.engine.epoch;
      final tick = e.nextSwapUs(r.engine.epoch.anchorUs)!;
      return r.onActualSwap(
          swapAtUs: tick + offsetMs * 1000 + (lead * 1000).round(),
          appliedLeadMs: lead);
    }

    test('a swap on the tick reads zero', () {
      final r = _on();
      _runSteady(r);
      expect(at(r, 0), 0);
    });

    test('early and late are OPPOSITE signs, not the same number', () {
      // The single property the field exists for, and the one the absolute
      // version destroyed: 60 ms early and 60 ms late were both 60.
      final r = _on();
      _runSteady(r);
      expect(at(r, 60), 60);
      expect(at(r, -60), -60);
    });

    test('the applied lead is subtracted — the aim, not the act', () {
      // The live path fires EARLY on purpose. Measuring the firing instant
      // against the grid would read that deliberate anticipation as an error,
      // every time, at every tempo.
      final r = _on();
      _runSteady(r);
      expect(at(r, 0, lead: 80), 0,
          reason: 'the lead was counted as a phase error');
    });

    test('the reference is the NEARER tick, on both sides', () {
      // Asserted as properties, not as an arithmetic result tuned until it
      // matched: past the midpoint the NEXT tick is nearer, so the sign must
      // flip and the magnitude must stay inside half an interval. A value near
      // the whole interval would mean the previous tick was still the
      // reference.
      final r = _on();
      _runSteady(r);
      final iv = r.engine.intervalUs! ~/ 1000;
      final justPast = at(r, iv ~/ 2 + 20)!;
      expect(justPast, lessThan(0), reason: 'the sign did not flip: $justPast');
      expect(justPast.abs(), lessThanOrEqualTo(iv ~/ 2 + 1),
          reason: 'measured against the far tick: $justPast of $iv');
      final justBefore = at(r, iv ~/ 2 - 20)!;
      expect(justBefore, greaterThan(0));
      expect(justBefore.abs(), lessThanOrEqualTo(iv ~/ 2 + 1));
    });

    test('no grid means no comparison, not a zero', () {
      final r = _on();
      expect(r.onActualSwap(swapAtUs: 0, appliedLeadMs: 0), isNull);
    });

    test('iOS reports nothing to compare', () {
      final r = _on(android: false);
      _runSteady(r);
      expect(r.onActualSwap(swapAtUs: 1000000, appliedLeadMs: 0), isNull);
    });
  });

  test('reset clears the engine, the detector and the queue', () {
    final r = _on();
    _runSteady(r, seconds: 20);
    expect(r.engine.epoch.id, greaterThan(0));
    r.reset();
    expect(r.engine.epoch.id, 0);
    expect(r.onActualSwap(swapAtUs: 0, appliedLeadMs: 0), isNull);
    // And the queue: the first frames after a reset must not come straight out.
    expect(r.onAnalyzed(_frame(tMs: 0)), isNull);
  });

  group('the shadow measures itself, not the flag that gates the live path', () {
    test("atk_enabled = 0 does NOT silence the shadow's own detector", () {
      // §6.5-e: `atk_enabled` gates what attacks do to the SWAPS. The shadow
      // draws nothing, so the flag has nothing to gate here — and with the
      // detector off the ATTACK path and the density guard would both be inert
      // and the whole shadow run would measure a grid that cannot react.
      //
      // Observable: the engine's parallel measure only ever sees an attack, so
      // an answer from it is proof the detector ran.
      final r = GridShadowRunner(isAndroid: true)
        ..applyRemoteConfig(<String, dynamic>{
          'grid_shadow': 1.0,
          'bex_enabled': 1.0,
          'atk_enabled': 0.0,
        });
      // Its own feed: the detector needs an OSF that actually steps at the
      // beat, which the shared helper deliberately does not have.
      for (var t = 0; t < 30000; t += _hopUs ~/ 1000) {
        final isBeat = t % 500 == 0;
        r.onAnalyzed(_frame(
            tMs: t, isBeat: isBeat, osf: isBeat ? 0.95 : 0.05));
      }
      expect(r.engine.explanation, isNotNull,
          reason: 'the database flag switched off a measurement');
    });
  });

  group('the numbers the shadow run has to answer with', () {
    test('a shadow frame carries the bar position of ITS OWN frame', () {
      // The swap histogram is read against the live bar counter, and the
      // shadow frame is three frames behind the newest one. Taking the bar
      // from the newest frame would put every swap of a 120 BPM track three
      // frames' worth into the wrong slot — invisibly, because the number
      // would still look like a distribution.
      //
      // Each frame gets a DIFFERENT bar position, so an off-by-lookahead
      // cannot pass by accident.
      final r = _on();
      final out = <GridShadowFrame>[];
      for (var i = 0; i < 12; i++) {
        final f = r.onAnalyzed(_frame(tMs: i * 10, beatInBar: i % 4));
        if (f != null) out.add(f);
      }
      expect(out, isNotEmpty);
      for (var k = 0; k < out.length; k++) {
        expect(out[k].tUs, k * 10 * 1000, reason: 'the frame itself moved');
        expect(out[k].beatInBar, k % 4,
            reason: 'the bar came from a different frame than the grid did');
      }
    });

    test('with no epoch the verdict is nogrid, never a zero distance', () {
      final r = _on();
      final v = r.blockVerdict();
      expect(v, isNotNull);
      expect(v!.$1, ShadowVerdict.nogrid);
      expect(v.$2, -1, reason: 'a distance to a grid that does not exist');
    });

    test('a locked grid answers both tick and quiet, and the split is the '
        'tolerance', () {
      final r = _on();
      _runSteady(r, seconds: 20);
      final iv = r.engine.intervalUs!;
      var tick = 0;
      var quiet = 0;
      var nogrid = 0;
      for (var t = 20000; t < 40000; t += _hopUs ~/ 1000) {
        r.onAnalyzed(_frame(tMs: t, isBeat: t % (iv ~/ 1000) < 10));
        final v = r.blockVerdict()!;
        switch (v.$1) {
          case ShadowVerdict.tick:
            tick++;
            expect(v.$2 * 1000, lessThanOrEqualTo(iv ~/ 8));
          case ShadowVerdict.quiet:
            quiet++;
            expect(v.$2 * 1000, greaterThan(iv ~/ 8));
          case ShadowVerdict.nogrid:
            nogrid++;
        }
      }
      expect(nogrid, 0, reason: 'a locked grid reported no grid');
      expect(tick, greaterThan(0));
      expect(quiet, greaterThan(0));
      // The tolerance is +/- an eighth of the interval, so a quarter of the
      // lattice. Anything far from that means the distance is measured
      // against the wrong instant.
      expect(tick / (tick + quiet), closeTo(0.25, 0.08),
          reason: 'tick $tick quiet $quiet');
    });

    test('the capture latency reaches the shadow engine, not just the field',
        () {
      // Nothing else in the build supplies a capture latency, so this field is
      // the shadow's only lead. Held in a field and never forwarded, it would
      // leave the shadow scheduling at the default 60 ms while the live path
      // fires `captureLatencyUs + 20 ms` earlier — and the bar histogram and
      // the pg verdict would compare two differently phased grids.
      final r = _on()..captureLatencyUs = 90000;
      _runSteady(r, seconds: 5);
      expect(r.engine.leadUs, 90000 + 20000,
          reason: 'the latency stopped at the runner');
      final zero = _on();
      _runSteady(zero, seconds: 5);
      expect(zero.engine.leadUs, GridEngine.kDefaultLeadUs);
    });

    test('iOS has no verdict at all', () {
      final r = _on(android: false);
      _runSteady(r);
      expect(r.blockVerdict(), isNull);
    });
  });
}
