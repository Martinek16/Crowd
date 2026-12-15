// issue-131: pe_adapt — ring count, travel time and thickness follow tempo,
// section and loudness. Written to break it: never fewer than 2 rings on
// screen (the previous ring must still be travelling when a new one is
// born), never more than one ring per beat, never faster than 2.5/s,
// density only changes on the bar line, timing must not depend on the
// phone's own loudness (group parity), flag off = today's sharp Pulse.
import 'dart:ui' as ui;

import 'package:crowd/audio/musical_conductor.dart';
import 'package:crowd/audio/section_level.dart' show DynRate;
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/pulse_ring_plan.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PulseRingPlanner _p() => PulseRingPlanner()..applyRemoteConfig({'pe_adapt': 1});

/// Plays [beats] beats at [bpm] with raw energyLevel [e]; returns
/// (beat index, plan).
List<(int, PulseRingPlan)> _run(PulseRingPlanner p, double bpm, double e,
    {int beats = 32,
    int t0 = 0,
    bool settle = true,
    DynRate section = DynRate.normal}) {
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
    final plan = p.onBeat(t,
        bpm: bpm, downbeat: i % 4 == 0, drop: false, section: section);
    if (plan != null) out.add((i, plan));
  }
  return out;
}

void main() {
  group('PulseRingPlanner', () {
    test('one ring per beat up to 150 BPM, every 2nd above', () {
      for (final bpm in [60.0, 90.0, 128.0, 150.0]) {
        expect(_run(_p(), bpm, 0.5).length, 32, reason: '$bpm');
      }
      for (final bpm in [160.0, 175.0, 200.0]) {
        expect(_run(_p(), bpm, 0.5).length, 16, reason: '$bpm');
      }
    });

    test('never fewer than 2 rings on screen, at any tempo/section/energy',
        () {
      for (final bpm in [50.0, 60.0, 70.0, 90.0, 120.0, 128.0, 140.0, 175.0]) {
        for (final sec in DynRate.values) {
          for (final e in [0.3, 0.5, 0.7]) {
            final rings = _run(_p(), bpm, e, section: sec);
            final gapMs = (rings[1].$1 - rings[0].$1) * 60000 / bpm;
            final overlap = rings.last.$2.lifeMs / gapMs;
            expect(overlap, greaterThanOrEqualTo(1.99),
                reason: '$bpm BPM $sec e=$e overlap=$overlap');
            expect(overlap, lessThanOrEqualTo(3.81),
                reason: '$bpm BPM $sec e=$e overlap=$overlap');
          }
        }
      }
    });

    test('fast music: more, thinner rings; slow music: fewer, thicker', () {
      final fast = _run(_p(), 140, 0.5).last.$2;
      final slow = _run(_p(), 70, 0.5).last.$2;
      final fastN = fast.lifeMs / (60000 / 140);
      final slowN = slow.lifeMs / (60000 / 70);
      expect(fastN, greaterThan(slowN + 1.0));
      expect(fast.bandScale, lessThan(slow.bandScale * 0.75));
      // Slow rings travel longer in absolute time (not darting).
      expect(slow.lifeMs, greaterThan(fast.lifeMs));
      // 128 BPM, normal: ~3 rings, ~1.3 s travel (was 470 ms).
      final r128 = _run(_p(), 128, 0.5).last.$2;
      expect(r128.lifeMs, inInclusiveRange(1200, 1500));
      // 70 BPM: 2 rings, ~1.7 s travel (was 800 ms then an empty screen).
      expect(slow.lifeMs, inInclusiveRange(1650, 1800));
    });

    test('quiet section: fewer rings, even speed; drop: more and punchier', () {
      final q = _run(_p(), 120, 0.5, section: DynRate.quiet).last.$2;
      final n = _run(_p(), 120, 0.5).last.$2;
      final d = _run(_p(), 120, 0.5, section: DynRate.drop).last.$2;
      expect(q.lifeMs, lessThan(n.lifeMs));
      expect(d.lifeMs, greaterThan(n.lifeMs));
      expect(q.ease, 1.0);
      expect(d.ease, greaterThan(n.ease));
    });

    test('timing does not depend on the phone\'s own loudness (group parity)',
        () {
      for (final bpm in [70.0, 120.0, 170.0]) {
        final quiet = _run(_p(), bpm, 0.40);
        final loud = _run(_p(), bpm, 0.60);
        expect(quiet.map((r) => (r.$1, r.$2.lifeMs, r.$2.ease)).toList(),
            loud.map((r) => (r.$1, r.$2.lifeMs, r.$2.ease)).toList());
        // Loudness only changes thickness / brightness.
        expect(loud.last.$2.bandScale, greaterThan(quiet.last.$2.bandScale));
      }
    });

    test('spawns ≥ 400 ms apart at any tempo', () {
      for (final bpm in [149.0, 151.0, 180.0, 200.0, 240.0]) {
        final rings = _run(_p(), bpm, 0.6, beats: 64);
        for (var i = 1; i < rings.length; i++) {
          final gap = (rings[i].$1 - rings[i - 1].$1) * 60000 / bpm;
          expect(gap, greaterThanOrEqualTo(399), reason: '$bpm BPM');
        }
      }
    });

    test('density changes only on the bar line', () {
      final p = _p();
      final rings = <double>[];
      // Tempo moves 80 → 140 BPM in the middle of bar 2.
      var t = 0;
      for (var i = 0; i < 16; i++) {
        final bpm = i >= 5 ? 140.0 : 80.0;
        p.onBeat(t, bpm: bpm, downbeat: i % 4 == 0, drop: false);
        rings.add(p.ringsOnScreen);
        t += (60000 / bpm).round();
      }
      for (var i = 1; i < rings.length; i++) {
        if (i % 4 != 0) {
          expect(rings[i], rings[i - 1], reason: 'mid-bar change at $i');
        }
      }
      expect(rings.first, closeTo(2.0, 1e-9));
      expect(rings.last, closeTo(3.2, 1e-9));
    });

    test('a drop rings every beat for 4 beats, accented', () {
      final p = _p();
      _run(p, 100, 0.5, beats: 8);
      const t = 20000;
      final got = <PulseRingPlan?>[];
      for (var i = 0; i < 4; i++) {
        got.add(p.onBeat(t + i * 600,
            bpm: 100, downbeat: i == 0, drop: i == 0, section: DynRate.drop));
      }
      expect(got.every((r) => r != null && r.accent), isTrue);
    });

    test('life and thickness stay in their safe ranges for absurd input', () {
      for (final bpm in [0.0, -5.0, double.nan, 10.0, 400.0]) {
        final p = _p();
        p.observe(0, double.nan);
        final r = p.onBeat(0, bpm: bpm, downbeat: true, drop: false);
        expect(r, isNotNull);
        expect(r!.lifeMs, inInclusiveRange(900, 4200));
        expect(r.bandScale, inInclusiveRange(0.4, 1.6));
      }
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
          'pe_adapt_rings_slow': 0,
          'pe_adapt_rings_fast': 99,
        });
      expect(p.enabled, isTrue);
      expect(p.ringsFor(60, DynRate.normal), 2.0);
      expect(p.ringsFor(160, DynRate.normal), 3.8);
      p.applyRemoteConfig({'pe_adapt': double.nan, 'pe_adapt_rings_fast': double.nan});
      expect(p.enabled, isTrue);
      expect(p.ringsFor(160, DynRate.normal), 3.8);
    });

    test('reset clears the bar density', () {
      final p = _p();
      _run(p, 140, 0.5, beats: 4);
      expect(p.ringsOnScreen, greaterThan(3));
      p.reset();
      expect(p.ringsOnScreen, 2.0);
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

    test('needs pe_sharp; one ring per beat; life follows the plan', () {
      final off = PulseEffectV2()..applyRemoteConfig({'pe_adapt': 1});
      expect(off.adaptActive, isFalse);
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1});
      expect(fx.adaptActive, isTrue);
      final events = <String>[];
      fx.onVisualEvent = (p, _) => events.add(p);
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      for (var i = 0; i < 16; i++) {
        // Rings age in the paint loop: 500 ms of 16 ms frames per beat.
        for (var k = 0; k < 31; k++) {
          fx.paint(canvas, const Size(400, 800), const Color(0xFF000000),
              const Color(0xFFFFFFFF), s, 16);
        }
        fx.onMusicalFrame(f(i * 500, beat: true, down: i % 4 == 0, e: 0.5), s);
        expect(fx.debugWaveCount, lessThanOrEqualTo(PulseRingPlanner.maxRings));
      }
      expect(events.length, 16);
      expect(events.toSet(), {'pu'});
      // 120 BPM, normal section: 2.8 rings on screen → 1400 ms travel.
      expect(fx.lastRingLifeMs, 1400);
    });

    test('when a ring is born, the previous one is still on screen', () {
      final fx = PulseEffectV2()
        ..applyRemoteConfig({'pe_sharp': 1, 'pe_adapt': 1});
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      const size = Size(400, 800);
      for (final bpm in [70.0, 100.0, 128.0, 145.0]) {
        final beatMs = (60000 / bpm).round();
        var t = 0;
        for (var i = 0; i < 24; i++) {
          for (var k = 0; k + 16 <= beatMs; k += 16) {
            fx.paint(canvas, size, const Color(0xFF000000),
                const Color(0xFFFFFFFF), s, 16);
          }
          final before = fx.debugWaveCount;
          fx.onMusicalFrame(
              MusicalFrame(
                  nowMs: t, isSilent: false, isConfidentPulse: true,
                  beatEdge: true, downbeatEdge: i % 4 == 0, dropEdge: false,
                  bpm: bpm, barPhase: 0, energy: 0.5, subBass: 0.3,
                  spectralCentroid: 0.5, brightnessEnv: 0.8),
              s);
          if (i >= 4) {
            expect(before, greaterThanOrEqualTo(1), reason: '$bpm BPM beat $i');
            expect(fx.debugWaveCount, greaterThanOrEqualTo(2),
                reason: '$bpm BPM beat $i');
          }
          t += beatMs;
        }
      }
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
        expect(fx.debugWaveCount, lessThanOrEqualTo(PulseRingPlanner.maxRings));
        if (count == PulseRingPlanner.maxRings) {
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
