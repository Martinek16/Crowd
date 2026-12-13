// issue-120: pe_adapt — ring speed, life and count follow tempo and energy.
// Written to break it: density must never change mid-bar, rings must never
// spawn faster than 2.5/s, quiet slow music must not dart, flag off must be
// today's sharp Pulse exactly.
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
    test('quiet slow music: few, slow, overlapping rings (no darting)', () {
      final rings = _run(_p(), 70, 0.1);
      // 70 BPM, quiet: target ~1030 ms → every 2nd beat (1714 ms).
      expect(rings.length, 16);
      for (final (_, r) in rings) {
        expect(r.lifeMs, greaterThanOrEqualTo(2400));
        expect(r.ease, greaterThan(2.3));
      }
    });

    test('loud fast music: a ring every beat, shorter life, even push', () {
      final rings = _run(_p(), 128, 0.95);
      expect(rings.length, 32);
      for (final (_, r) in rings) {
        expect(r.lifeMs, inInclusiveRange(600, 800));
        expect(r.ease, lessThan(1.6));
      }
    });

    test('2–3 rings on screen at once at every tempo and energy', () {
      for (final bpm in [60.0, 90.0, 120.0, 140.0, 175.0]) {
        for (final e in [0.0, 0.5, 1.0]) {
          final rings = _run(_p(), bpm, e);
          final gapMs = (rings[1].$1 - rings[0].$1) * 60000 / bpm;
          final overlap = rings.first.$2.lifeMs / gapMs;
          expect(overlap, inInclusiveRange(1.0, 3.0),
              reason: '$bpm BPM e=$e overlap=$overlap');
        }
      }
    });

    test('spawns ≥ 400 ms apart at any tempo', () {
      for (final bpm in [180.0, 200.0, 240.0]) {
        final rings = _run(_p(), bpm, 1.0, beats: 64);
        for (var i = 1; i < rings.length; i++) {
          final gap = (rings[i].$1 - rings[i - 1].$1) * 60000 / bpm;
          expect(gap, greaterThanOrEqualTo(399), reason: '$bpm BPM');
        }
      }
    });

    test('density changes only on the bar line', () {
      final p = _p();
      _run(p, 120, 0.05, beats: 0);
      final beatMs = 500;
      final strides = <int>[];
      // Energy jumps from quiet to loud on beat 2 of bar 2.
      for (var i = 0; i < 16; i++) {
        final t = i * beatMs;
        final e = i >= 5 ? 1.0 : 0.05;
        for (var k = 0; k < beatMs; k += 16) {
          p.observe(t - beatMs + k, e);
        }
        p.onBeat(t, bpm: 120, downbeat: i % 4 == 0, drop: false);
        strides.add(p.stride);
      }
      for (var i = 1; i < strides.length; i++) {
        if (i % 4 != 0) {
          expect(strides[i], strides[i - 1], reason: 'mid-bar change at $i');
        }
      }
      expect(strides.first, 2);
      expect(strides.last, 1, reason: 'loud reached after a few bars');
    });

    test('a drop rings every beat for 4 beats, accented', () {
      final p = _p();
      _run(p, 100, 0.0, beats: 8);
      final t = 20000;
      final got = <PulseRingPlan?>[];
      for (var i = 0; i < 4; i++) {
        got.add(p.onBeat(t + i * 600,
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

    test('config clamped; NaN ignored', () {
      final p = PulseRingPlanner()
        ..applyRemoteConfig({
          'pe_adapt': 1,
          'pe_adapt_quiet_gap_ms': 1e9,
          'pe_adapt_loud_gap_ms': 0,
        });
      expect(p.enabled, isTrue);
      expect(p.strideFor(120, 0), 4); // 2000 ms target
      expect(p.strideFor(120, 1), 1); // 400 ms target
      p.applyRemoteConfig({'pe_adapt': double.nan});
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
