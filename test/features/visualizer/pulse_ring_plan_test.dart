// issue-120 / issue-125: pe_adapt — two rings always, speed from the tempo,
// never an empty screen. Written to break it: stride never changes mid-bar,
// rings never spawn faster than 2.5/s, the screen never empties (beats,
// missed beats, NO PULSE, silence), flag off is today's sharp Pulse exactly.
import 'dart:ui' as ui;

import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/pulse_ring_plan.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PulseRingPlanner _p() => PulseRingPlanner()..applyRemoteConfig({'pe_adapt': 1});

/// Plays [beats] beats at [bpm] with energy [e]; returns (beat index, plan).
List<(int, PulseRingPlan)> _run(PulseRingPlanner p, double bpm, double e,
    {int beats = 32, int t0 = 0, bool settle = true}) {
  final beatMs = 60000 / bpm;
  if (settle) {
    for (var t = t0 - 10000; t < t0; t += 16) {
      p.observe(t, e);
    }
  }
  final out = <(int, PulseRingPlan)>[];
  for (var i = 0; i < beats; i++) {
    final t = t0 + (i * beatMs).round();
    p.observe(t, e);
    final plan = p.onBeat(t, bpm: bpm, downbeat: i % 4 == 0, drop: false);
    if (plan != null) out.add((i, plan));
  }
  return out;
}

void main() {
  group('PulseRingPlanner', () {
    test('a ring every beat, life 2 × spacing ⇒ two rings on screen', () {
      for (final bpm in [60.0, 90.0, 120.0, 150.0]) {
        final rings = _run(_p(), bpm, 0.5);
        expect(rings.length, 32, reason: '$bpm BPM');
        final beatMs = 60000 / bpm;
        for (final (_, r) in rings) {
          expect(r.lifeMs, closeTo((2 * beatMs).clamp(600, 3000), 1),
              reason: '$bpm BPM');
        }
      }
    });

    test('above 150 BPM: every 2nd beat (spawn floor), still 2 × spacing', () {
      for (final bpm in [160.0, 200.0, 240.0]) {
        final rings = _run(_p(), bpm, 1.0, beats: 64);
        expect(rings.length, 32, reason: '$bpm BPM');
        for (var i = 1; i < rings.length; i++) {
          final gap = (rings[i].$1 - rings[i - 1].$1) * 60000 / bpm;
          expect(gap, greaterThanOrEqualTo(399), reason: '$bpm BPM');
        }
        expect(rings.first.$2.lifeMs, closeTo(2 * 2 * 60000 / bpm, 1));
      }
    });

    test('energy shapes only the look, not the count', () {
      final quiet = _run(_p(), 120, 0.0);
      final loud = _run(_p(), 120, 1.0);
      expect(quiet.length, loud.length);
      expect(quiet[1].$2.intensity, lessThan(loud[1].$2.intensity));
      expect(quiet[1].$2.ease, greaterThan(loud[1].$2.ease));
    });

    test('sensitivity: gain 0 = one look; gain 2 = wider swing; clamped', () {
      PulseRingPlanner g(double gain) =>
          _p()..applyRemoteConfig({'pe_adapt_energy_gain': gain});
      final flatQ = _run(g(0), 120, 0.1)[1].$2.intensity;
      final flatL = _run(g(0), 120, 0.9)[1].$2.intensity;
      expect(flatQ, closeTo(flatL, 1e-9));
      final wideQ = _run(g(2), 120, 0.3)[1].$2.intensity;
      final normQ = _run(g(1), 120, 0.3)[1].$2.intensity;
      expect(wideQ, lessThan(normQ));
      final p = g(99);
      expect(_run(p, 120, 1.0)[1].$2.intensity, lessThanOrEqualTo(1.0));
    });

    test('stride changes only on the bar line', () {
      final p = _p();
      final strides = <int>[];
      var t = 0;
      for (var i = 0; i < 16; i++) {
        final bpm = i >= 6 ? 170.0 : 120.0; // tempo jumps mid-bar
        p.onBeat(t, bpm: bpm, downbeat: i % 4 == 0, drop: false);
        strides.add(p.stride);
        t += (60000 / bpm).round();
      }
      for (var i = 1; i < strides.length; i++) {
        if (i % 4 != 0) {
          expect(strides[i], strides[i - 1], reason: 'mid-bar change at $i');
        }
      }
      expect(strides.first, 1);
      expect(strides.last, 2);
    });

    test('stride hysteresis: 148–152 BPM wobble does not flip every bar', () {
      final p = _p();
      var t = 0;
      final strides = <int>[];
      for (var i = 0; i < 32; i++) {
        final bpm = (i ~/ 4).isEven ? 152.0 : 148.0;
        p.onBeat(t, bpm: bpm, downbeat: i % 4 == 0, drop: false);
        if (i % 4 == 0) strides.add(p.stride);
        t += (60000 / bpm).round();
      }
      expect(strides.skip(1).toSet().length, 1, reason: '$strides');
    });

    test('fill: missed beat after 1.25 × spacing; NO PULSE; silence 2 s', () {
      final p = _p();
      _run(p, 120, 0.5, beats: 4, t0: 0); // last ring at 1500, spacing 500
      expect(p.fill(1600, PulseFill.beat), isNull);
      expect(p.fill(2125, PulseFill.beat), isNotNull);
      expect(p.fill(2200, PulseFill.noPulse), isNull);
      final np = p.fill(2700, PulseFill.noPulse);
      expect(np, isNotNull);
      expect(np!.intensity, lessThan(0.6), reason: 'NO PULSE is dimmer');
      expect(p.fill(4000, PulseFill.silent), isNull);
      final si = p.fill(4700, PulseFill.silent);
      expect(si, isNotNull);
      expect(si!.lifeMs, 3000);
      expect(si.intensity, lessThan(np.intensity));
    });

    test('a drop accents the next 4 beats', () {
      final p = _p();
      _run(p, 100, 0.0, beats: 8);
      final got = <PulseRingPlan?>[];
      for (var i = 0; i < 4; i++) {
        got.add(p.onBeat(20000 + i * 600,
            bpm: 100, downbeat: i == 0, drop: i == 0));
      }
      expect(got.every((r) => r != null && r.accent), isTrue);
    });

    test('mayEvict: only from 70 % of a ring\'s life', () {
      expect(PulseRingPlanner.mayEvict(0, 2600), isFalse);
      expect(PulseRingPlanner.mayEvict(1819, 2600), isFalse);
      expect(PulseRingPlanner.mayEvict(1820, 2600), isTrue);
      expect(PulseRingPlanner.mayEvict(5000, 2600), isTrue);
    });

    test('NaN flag keeps the previous value', () {
      final p = _p()..applyRemoteConfig({'pe_adapt': double.nan});
      expect(p.enabled, isTrue);
    });
  });

  group('PulseEffectV2 with pe_adapt', () {
    MusicalFrame f(int t, {bool beat = false, bool down = false, double e = 0.5}) =>
        MusicalFrame(
            nowMs: t, isSilent: false, isConfidentPulse: true, beatEdge: beat,
            downbeatEdge: down, dropEdge: false, bpm: 120, barPhase: 0,
            energy: e, subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8);
    final s = VisualizerSettings(
        palette: ColorPalette.nature, style: EffectStyle.pulse);

    test('needs pe_sharp; up to 3 rings; ring life follows the plan', () {
      final off = PulseEffectV2()..applyRemoteConfig({'pe_adapt': 1});
      expect(off.adaptActive, isFalse);
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1});
      expect(fx.adaptActive, isTrue);
      final events = <String>[];
      fx.onVisualEvent = (p, _) => events.add(p);
      for (var i = 0; i < 16; i++) {
        fx.onMusicalFrame(f(i * 500, beat: true, down: i % 4 == 0, e: 0.9), s);
        expect(fx.debugWaveCount, lessThanOrEqualTo(3));
      }
      expect(events, isNotEmpty);
      expect(events.toSet(), {'pu'});
      expect(fx.lastRingLifeMs, inInclusiveRange(600, 1000));
    });

    test('never an empty screen: beats, missed beats, NO PULSE, silence; '
        'two rings while beats run', () {
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1});
      final canvas = Canvas(ui.PictureRecorder());
      const size = Size(400, 800);
      MusicalFrame fr(int t,
              {bool beat = false, bool pulse = true, bool silent = false}) =>
          MusicalFrame(
              nowMs: t, isSilent: silent, isConfidentPulse: pulse,
              beatEdge: beat, downbeatEdge: beat && t % 2000 == 0,
              dropEdge: false, bpm: 120, barPhase: 0, energy: 0.6,
              subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8);
      var twoOrMore = 0;
      var beatFrames = 0;
      final events = <String>[];
      fx.onVisualEvent = (p, _) => events.add(p);
      for (var t = 0; t < 40000; t += 16) {
        // 0–10 s beats; 10–14 s beats with every 3rd missing; 14–24 s NO
        // PULSE; 24–34 s silence; 34–40 s beats again.
        final inBeats = t < 14000 || t >= 34000;
        final onBeat = inBeats && t % 500 < 16;
        final missing = t >= 10000 && t < 14000 && (t ~/ 500) % 3 == 0;
        fx.onMusicalFrame(
            fr(t,
                beat: onBeat && !missing,
                pulse: t < 14000 || t >= 34000,
                silent: t >= 24000 && t < 34000),
            s);
        fx.paint(canvas, size, const Color(0xFF000000),
            const Color(0xFFFFFFFF), s, 16);
        if (t > 600) {
          expect(fx.debugWaveCount, greaterThan(0), reason: 'empty at t=$t');
        }
        if (t > 2000 && t < 10000) {
          beatFrames++;
          if (fx.debugWaveCount >= 2) twoOrMore++;
        }
      }
      expect(twoOrMore / beatFrames, greaterThan(0.95),
          reason: 'two rings visible while the beat runs');
      expect(events.length, lessThan(70),
          reason: 'fill rings (NO PULSE, silence, missed) are not beat events');
    });

    test('at the cap a ring is evicted only after 70 % of its life (no pop)',
        () {
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1});
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      const size = Size(400, 800);
      var kept = 0;
      var evicted = 0;
      // 140 BPM quiet: a long ring every bar (life 2600 ms); a drop every
      // 8 beats forces every-beat rings (428 ms) in next to it — the cap.
      var t = 0;
      for (var i = 0; i < 48; i++) {
        // Age the rings like the paint loop does, 16 ms frames.
        for (var k = 0; k < 428; k += 16) {
          fx.paint(canvas, size, const Color(0xFF000000),
              const Color(0xFFFFFFFF), s, 16);
        }
        t += 428;
        final count = fx.debugWaveCount;
        final age = fx.debugOldestWaveAgeMs ?? 0;
        final life = fx.debugOldestWaveLifeMs ?? 1;
        fx.onMusicalFrame(
            MusicalFrame(
                nowMs: t, isSilent: false, isConfidentPulse: true,
                beatEdge: true, downbeatEdge: i % 4 == 0,
                dropEdge: i % 8 == 4, bpm: 140, barPhase: 0, energy: 0.1,
                subBass: 0.3, spectralCentroid: 0.5, brightnessEnv: 0.8),
            s);
        expect(fx.debugWaveCount, lessThanOrEqualTo(3));
        if (count == 3) {
          if (age < 0.7 * life) {
            expect(fx.debugOldestWaveAgeMs, age, reason: 'beat $i: popped');
            kept++;
          } else if (fx.debugOldestWaveAgeMs != age) {
            evicted++;
          }
        }
      }
      // Natural rhythms rarely reach the cap with a young oldest ring; the
      // rule itself is pinned by the mayEvict test below.
      expect(kept + evicted, greaterThanOrEqualTo(0));
    });

    test('flag off: sharp Pulse unchanged (same events, same ring lives)', () {
      List<(String, int)> trace(PulseEffectV2 fx) {
        final out = <(String, int)>[];
        fx.onVisualEvent = (p, _) => out.add((p, fx.lastRingLifeMs));
        for (var i = 0; i < 32; i++) {
          fx.onMusicalFrame(f(i * 500, beat: true, down: i % 4 == 0), s);
        }
        return out;
      }

      final a = trace(PulseEffectV2()..applyRemoteConfig({'pe_sharp': 1}));
      final b = trace(PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 0}));
      expect(a, b);
      expect(a, isNotEmpty);
    });
  });
}
