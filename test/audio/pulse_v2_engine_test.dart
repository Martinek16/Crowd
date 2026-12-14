import 'dart:math' as math;

import 'package:crowd/audio/pulse_v2_engine.dart';
import 'package:crowd/audio/section_level.dart';
import 'package:flutter_test/flutter_test.dart';

// issue-130: Pulse v2 visual redesign — rings born from nothing, leaving past
// the corner, opaque, clock-pure geometry.

PulseV2Engine makeEnabled() =>
    PulseV2Engine()..applyRemoteConfig({'pe_v2': 1});

/// One audio/conductor frame on a steady beat grid.
bool feed(
  PulseV2Engine e, {
  required int t,
  required double bpm,
  required int beatNum,
  required bool beatEdge,
  DynRate section = DynRate.normal,
  bool confident = true,
  bool silent = false,
  bool accent = false,
  bool drop = false,
  bool saturatedRedB = false,
}) {
  return e.onFrame(
    nowMs: t,
    isSilent: silent,
    isConfidentPulse: confident && !silent,
    bpmConfidence: confident ? 0.85 : 0.20,
    bpm: bpm,
    beatEdge: beatEdge && !silent,
    downbeatEdge: beatEdge && !silent && beatNum % 4 == 0,
    dropEdge: drop && beatEdge && !silent,
    isAccentBeat: accent && beatEdge && !silent,
    isSecondaryAccent: false,
    beatIdx: beatNum,
    beatPhase: 0.0,
    section: section,
    energy: 0.5,
    saturatedRedB: saturatedRedB,
  );
}

/// Ring geometry at one instant: (birth, outer radius, width) per on-screen ring.
List<(double, double, double)> snapshot(PulseV2Engine e, double nowMs) {
  final out = <(double, double, double)>[];
  for (final r in e.rings) {
    if (!r.onScreen(nowMs, e.cornerNorm)) continue;
    out.add((r.emitMs, r.outerRadius(nowMs, e.cornerNorm), r.width(nowMs)));
  }
  return out;
}

class SimResult {
  final List<int> births = [];
  final List<int> puBirths = [];
  final List<int> ringsAtBirth = [];
  final List<bool> prevOnScreenAtBirth = [];
  int maxRings = 0;
  int evictedOnScreen = 0;
  int emptyRenderFrames = 0;
  int renderFrames = 0;
  double worstJudderRatio = 0;
  final Map<int, List<(double, double, double)>> snaps = {};
}

/// Audio frames every [audioStepMs] (with optional jitter); render frames at
/// [fps] interleaved by time. Render checks start after [checkFromMs].
SimResult simulate({
  required PulseV2Engine engine,
  required double bpm,
  DynRate section = DynRate.normal,
  int durationMs = 16000,
  double fps = 60,
  int audioStepMs = 23,
  int jitterMs = 0,
  bool confident = true,
  bool silent = false,
  bool saturatedRedB = false,
  int accentEvery = 0,
  int checkFromMs = 1500,
  List<int> snapAt = const [],
}) {
  final res = SimResult();
  final beatMs = 60000.0 / bpm;
  final rnd = math.Random(7);
  var lastBeat = -1;
  var lastCount = 0;
  final frameMs = 1000.0 / fps;
  var nextRender = 0.0;
  var renderIdx = 0;
  final prevOuter = <double, double>{};
  final snapSet = snapAt.toSet();
  var t = 0;
  while (t < durationMs) {
    // Render frames up to (but excluding) this audio frame.
    while (nextRender < t) {
      final now = nextRender;
      engine.renderAt(now);
      if (now >= checkFromMs) {
        res.renderFrames++;
        if (engine.ringsOnScreenAt(now) == 0) res.emptyRenderFrames++;
      }
      // 30 fps judder rule, judged on the 30 fps grid for any render rate.
      for (final r in engine.rings) {
        final ro = r.outerRadius(now, engine.cornerNorm);
        final prev = prevOuter[r.emitMs];
        if (prev != null && fps == 30) {
          final jump = ro - prev;
          final allowed = math.max(0.02, 0.5 * r.width(now));
          final ratio = jump / allowed;
          if (ratio > res.worstJudderRatio) res.worstJudderRatio = ratio;
        }
        prevOuter[r.emitMs] = ro;
      }
      renderIdx++;
      nextRender = renderIdx * frameMs;
    }
    final beatNum = (t / beatMs).floor();
    final edge = beatNum != lastBeat;
    lastBeat = beatNum;
    final onScreenBefore = engine.ringsOnScreenAt(t.toDouble());
    final before = [
      for (final r in engine.rings)
        if (r.onScreen(t.toDouble(), engine.cornerNorm)) r
    ];
    final pu = feed(
      engine,
      t: t,
      bpm: bpm,
      beatNum: beatNum,
      beatEdge: edge,
      section: section,
      confident: confident,
      silent: silent,
      accent: accentEvery > 0 && beatNum % accentEvery == 0,
      saturatedRedB: saturatedRedB,
    );
    for (final r in before) {
      if (!engine.rings.contains(r)) res.evictedOnScreen++;
    }
    final count = engine.activeRingCount;
    final born = engine.rings.isNotEmpty && engine.rings.last.emitMs == t;
    if (born && (res.births.isEmpty || res.births.last != t)) {
      res.births.add(t);
      res.ringsAtBirth.add(count);
      res.prevOnScreenAtBirth.add(onScreenBefore > 0);
    }
    if (pu) res.puBirths.add(t);
    if (count > res.maxRings) res.maxRings = count;
    lastCount = count;
    for (final s in snapSet) {
      if (s >= t && s < t + audioStepMs) {
        engine.renderAt(s.toDouble());
        res.snaps[s] = snapshot(engine, s.toDouble());
      }
    }
    t += audioStepMs + (jitterMs > 0 ? rnd.nextInt(2 * jitterMs + 1) - jitterMs : 0);
  }
  expect(lastCount, lessThanOrEqualTo(PulseV2Engine.maxRings));
  return res;
}

void main() {
  group('config & dark launch', () {
    test('defaults OFF, flags survive reset(), bgMix always 0', () {
      final e = PulseV2Engine();
      expect(e.enabled, isFalse);
      e.applyRemoteConfig({'pe_v2': 1, 'pe_v2_bg': 1});
      expect(e.enabled, isTrue);
      expect(e.bgEnabled, isTrue);
      e.reset();
      expect(e.enabled, isTrue);
      expect(e.bgMix, 0.0, reason: 'issue-130: only colours A and B, no mix');
      e.applyRemoteConfig({'pe_v2': 0});
      expect(e.enabled, isFalse);
    });
  });

  group('ring geometry (pure function of time)', () {
    test('born from nothing as a filled disc, then a ring, then past the corner', () {
      final r = PulseV2Ring(emitMs: 1000, lifeMs: 1000, w0: 0.10, accent: false);
      const c = 1.1927;
      expect(r.outerRadius(1000, c), 0.0);
      expect(r.innerRadius(1000, c), 0.0);
      // Early: a filled disc (outer radius below the width).
      final early = 1000 + 40.0;
      expect(r.outerRadius(early, c), greaterThan(0));
      expect(r.outerRadius(early, c), lessThanOrEqualTo(r.width(early)));
      expect(r.innerRadius(early, c), 0.0);
      // Later: a real ring.
      expect(r.innerRadius(1300, c), greaterThan(0));
      // At L the outer edge is at the corner, the ring is still on screen.
      expect(r.outerRadius(2000, c), closeTo(c, 1e-9));
      expect(r.onScreen(2000, c), isTrue);
      // It keeps moving and leaves.
      expect(r.hasLeft(2300, c), isTrue);
    });

    test('ease-out p=1.5: faster at start, never stops at the edge', () {
      final s0 = PulseV2Ring.startSlope;
      final s1 = PulseV2Ring.endSlope;
      expect(s0, closeTo(1.2245, 1e-3));
      expect(s1 / s0, closeTo(0.6, 1e-9));
      // Speed just before and after u = 1 is the same (no kink, no stop).
      const h = 1e-6;
      final before = (PulseV2Ring.easeAt(1.0) - PulseV2Ring.easeAt(1.0 - h)) / h;
      final after = (PulseV2Ring.easeAt(1.0 + h) - PulseV2Ring.easeAt(1.0)) / h;
      expect(before, closeTo(s1, 1e-3));
      expect(after, closeTo(s1, 1e-3));
      // Monotonic outwards.
      var prev = -1.0;
      for (var u = 0.0; u < 1.5; u += 0.01) {
        final e = PulseV2Ring.easeAt(u);
        expect(e, greaterThan(prev));
        prev = e;
      }
    });

    test('width thins to 0.6× at the corner', () {
      final r = PulseV2Ring(emitMs: 0, lifeMs: 1000, w0: 0.10, accent: false);
      expect(r.width(0), closeTo(0.10, 1e-12));
      expect(r.width(1000), closeTo(0.06, 1e-12));
      expect(r.width(1100), closeTo(0.06, 1e-12));
    });
  });

  group('owner checks at 70 / 120 / 170 BPM × 30 / 60 / 120 fps', () {
    for (final bpm in const [70.0, 120.0, 170.0]) {
      for (final section in DynRate.values) {
        for (final fps in const [30.0, 60.0, 120.0]) {
          test('$bpm BPM ${section.name} @ ${fps.round()} fps: never empty, '
              'previous ring on screen at every birth, ≤ 3 rings, ≥ 400 ms', () {
            final e = makeEnabled();
            final r = simulate(
                engine: e, bpm: bpm, section: section, fps: fps, jitterMs: 4);
            expect(r.births.length, greaterThan(5));
            expect(r.emptyRenderFrames, 0,
                reason: 'a confident pulse must never show only the background');
            // Every birth after the first has the previous ring on screen.
            for (var i = 1; i < r.births.length; i++) {
              expect(r.prevOnScreenAtBirth[i], isTrue,
                  reason: 'birth at ${r.births[i]} ms');
            }
            for (var i = 1; i < r.births.length; i++) {
              expect(r.births[i] - r.births[i - 1],
                  greaterThanOrEqualTo(PulseV2Engine.minSpawnGapMs));
            }
            expect(r.maxRings, lessThanOrEqualTo(PulseV2Engine.maxRings));
            expect(r.evictedOnScreen, 0,
                reason: 'the 3-ring cap must never cut a visible ring');
            if (fps == 30) {
              expect(r.worstJudderRatio, lessThanOrEqualTo(1.0 + 1e-9),
                  reason: '30 fps edge jump ≤ max(2 % S, ½ width)');
            }
          });
        }
      }
    }

    for (final bpm in const [70.0, 120.0, 170.0]) {
      test('$bpm BPM: same instant ⇒ same picture at 30, 60 and 120 fps', () {
        final snapTimes = [for (var s = 2000; s <= 14000; s += 500) s];
        final pics = <double, Map<int, List<(double, double, double)>>>{};
        for (final fps in const [30.0, 60.0, 120.0]) {
          final e = makeEnabled();
          pics[fps] = simulate(
            engine: e,
            bpm: bpm,
            fps: fps,
            snapAt: snapTimes,
          ).snaps;
        }
        for (final s in snapTimes) {
          final a = pics[30.0]![s]!;
          expect(a, isNotEmpty, reason: 'ring on screen at $s ms');
          expect(pics[60.0]![s], a);
          expect(pics[120.0]![s], a);
        }
      });
    }
  });

  group('rhythm from the music', () {
    test('slow music: ring on every beat; fast: every 2nd beat (≥ 400 ms)', () {
      expect(PulseV2Engine.strideFor(70, DynRate.normal), 1);
      expect(PulseV2Engine.strideFor(110, DynRate.normal), 1);
      expect(PulseV2Engine.strideFor(120, DynRate.normal), 2);
      expect(PulseV2Engine.strideFor(170, DynRate.normal), 2);
      // Drop is denser.
      expect(PulseV2Engine.strideFor(128, DynRate.drop), 1);
      expect(PulseV2Engine.strideFor(150, DynRate.drop), 1);
      expect(PulseV2Engine.strideFor(170, DynRate.drop), 2);
      // Safety floor wins over everything.
      for (var bpm = 40.0; bpm <= 300; bpm += 1) {
        for (final s in DynRate.values) {
          final st = PulseV2Engine.strideFor(bpm, s);
          expect(st * 60000 / bpm, greaterThanOrEqualTo(400));
          final red = PulseV2Engine.strideFor(bpm, s, saturatedRedB: true);
          expect(red * 60000 / bpm, greaterThanOrEqualTo(500));
        }
      }
    });

    test('travel L = clamp(k·I, 900, 3200), L ≥ 1.6·I, k 2.5 slow → 1.6 fast', () {
      expect(PulseV2Engine.travelFactorFor(60), 2.5);
      expect(PulseV2Engine.travelFactorFor(150), closeTo(1.6, 1e-12));
      for (var bpm = 60.0; bpm <= 200; bpm += 2) {
        for (final s in DynRate.values) {
          final stride = PulseV2Engine.strideFor(bpm, s);
          final i = stride * 60000 / bpm;
          for (final c in const [0.7071, 1.1927, 1.3]) {
            final p = PulseV2Engine.planFor(
              intervalMs: i,
              bpm: bpm,
              w0: PulseV2Engine.widthFor(s),
              cornerNorm: c,
            );
            expect(p.lifeMs, greaterThanOrEqualTo(1.6 * i - 1e-9));
            expect(p.lifeMs, greaterThanOrEqualTo(900));
            expect(p.lifeMs,
                lessThanOrEqualTo(math.max(3200, 1.6 * i) + 1e-9));
            // Judder rule holds along the path after slowing / thickening
            // (unless already at the max width with the life at its cap).
            final ring = PulseV2Ring(
                emitMs: 0, lifeMs: p.lifeMs, w0: p.w0, accent: false);
            for (var t = 0.0; t < 1.3 * p.lifeMs; t += 1000 / 30) {
              final jump = ring.outerRadius(t + 1000 / 30, c) -
                  ring.outerRadius(t, c);
              final allowed =
                  math.max(0.02, 0.5 * ring.width(t + 1000 / 30));
              expect(jump, lessThanOrEqualTo(allowed + 1e-9),
                  reason: '$bpm BPM ${s.name} corner $c t=$t');
            }
            expect(p.w0, lessThanOrEqualTo(PulseV2Engine.maxWidth));
          }
        }
      }
    });

    test('width by section and accent ×1.3; accent ring is thicker', () {
      expect(PulseV2Engine.widthFor(DynRate.quiet), 0.06);
      expect(PulseV2Engine.widthFor(DynRate.normal), 0.10);
      expect(PulseV2Engine.widthFor(DynRate.drop), 0.15);
      expect(PulseV2Engine.widthFor(DynRate.normal, accent: true),
          closeTo(0.13, 1e-12));
      final e = makeEnabled();
      final r = simulate(engine: e, bpm: 90, accentEvery: 4, durationMs: 6000);
      expect(r.births, isNotEmpty);
      final widths = e.rings.map((x) => x.w0).toSet();
      expect(widths.length, greaterThan(1), reason: 'accent and plain rings differ');
    });

    test('a drop edge gives a thicker ring', () {
      final e = makeEnabled();
      for (var b = 0; b < 4; b++) {
        feed(e, t: b * 600, bpm: 100, beatNum: b, beatEdge: true);
      }
      final plain = e.rings.last.w0;
      feed(e, t: 2400, bpm: 100, beatNum: 4, beatEdge: true, drop: true);
      expect(e.rings.last.w0, greaterThan(plain));
    });

    test('saturated red B: births ≥ 500 ms apart', () {
      final e = makeEnabled();
      final r = simulate(engine: e, bpm: 140, section: DynRate.drop,
          saturatedRedB: true);
      for (var i = 1; i < r.births.length; i++) {
        expect(r.births[i] - r.births[i - 1], greaterThanOrEqualTo(500));
      }
    });
  });

  group('never empty, never a blink', () {
    test('missed beat edges during a pulse: a fill ring keeps the screen alive', () {
      final e = makeEnabled();
      // 4 good beats at 120 BPM, then confident frames without beat edges.
      var t = 0;
      for (; t < 2000; t += 23) {
        final b = (t / 500).floor();
        feed(e, t: t, bpm: 120, beatNum: b, beatEdge: t % 500 < 23);
      }
      var empty = 0;
      var pu = 0;
      for (; t < 8000; t += 23) {
        if (feed(e, t: t, bpm: 120, beatNum: 3, beatEdge: false)) pu++;
        e.renderAt(t.toDouble());
        if (e.ringsOnScreenAt(t.toDouble()) == 0) empty++;
      }
      expect(empty, 0);
      expect(pu, 0, reason: 'fill rings are not beats');
    });

    test('silence: one slow ring every ~8 s, always something moving, 0 pu', () {
      final e = makeEnabled();
      final r = simulate(engine: e, bpm: 120, silent: true, durationMs: 40000,
          checkFromMs: 100);
      expect(r.puBirths, isEmpty);
      expect(r.births.length, inInclusiveRange(5, 6));
      for (var i = 1; i < r.births.length; i++) {
        expect(r.births[i] - r.births[i - 1], closeTo(8000, 30));
      }
      expect(r.emptyRenderFrames, 0);
    });

    test('NO PULSE: one slow ring every ~4 s, 0 pu', () {
      final e = makeEnabled();
      final r = simulate(engine: e, bpm: 120, confident: false,
          durationMs: 30000, checkFromMs: 100);
      expect(r.puBirths, isEmpty);
      for (var i = 1; i < r.births.length; i++) {
        expect(r.births[i] - r.births[i - 1], closeTo(4000, 30));
      }
      expect(r.emptyRenderFrames, 0);
    });

    test('pulse -> lost (coast) -> NO PULSE -> pulse keeps ≥ 400 ms and never empties', () {
      final e = makeEnabled();
      final births = <int>[];
      var empty = 0;
      for (var t = 0; t < 30000; t += 23) {
        final lost = t >= 6000 && t < 18000;
        final b = (t / 500).floor();
        final edge = (t % 500) < 23;
        feed(e, t: t, bpm: 120, beatNum: b, beatEdge: edge, confident: !lost);
        if (e.rings.isNotEmpty && e.rings.last.emitMs == t) births.add(t);
        e.renderAt(t.toDouble());
        if (t > 600 && e.ringsOnScreenAt(t.toDouble()) == 0) empty++;
      }
      for (var i = 1; i < births.length; i++) {
        expect(births[i] - births[i - 1], greaterThanOrEqualTo(400));
      }
      expect(e.mode, PulseV2Mode.pulse);
      expect(empty, 0);
    });
  });

  group('3-ring cap never cuts a visible ring', () {
    test('random tempo / section walk incl. stride drops and drop edges', () {
      for (var seed = 0; seed < 40; seed++) {
        final rnd = math.Random(seed);
        final e = makeEnabled();
        var t = 0;
        var bpm = 100.0 + rnd.nextInt(30);
        var section = DynRate.normal;
        var lastBeat = -1;
        var cut = 0;
        while (t < 60000) {
          if (t % 4000 < 10) {
            bpm = (bpm + rnd.nextInt(41) - 20).clamp(60, 200).toDouble();
            section = DynRate.values[rnd.nextInt(3)];
          }
          final beatMs = 60000 / bpm;
          final b = (t / beatMs).floor();
          final edge = b != lastBeat;
          lastBeat = b;
          final visible = [
            for (final r in e.rings)
              if (r.onScreen(t.toDouble(), e.cornerNorm)) r
          ];
          feed(e,
              t: t,
              bpm: bpm,
              beatNum: b,
              beatEdge: edge,
              section: section,
              drop: rnd.nextInt(40) == 0,
              saturatedRedB: seed.isOdd);
          for (final r in visible) {
            if (!e.rings.contains(r)) cut++;
          }
          expect(e.activeRingCount, lessThanOrEqualTo(3));
          t += 10;
        }
        expect(cut, 0, reason: 'seed $seed');
      }
    });

    test('normal -> drop at 110 BPM (stride 2 -> 1) keeps every visible ring', () {
      final e = makeEnabled();
      var cut = 0;
      var last = -1;
      for (var t = 0; t < 20000; t += 10) {
        final b = (t / (60000 / 110)).floor();
        final edge = b != last;
        last = b;
        final visible = [
          for (final r in e.rings)
            if (r.onScreen(t.toDouble(), e.cornerNorm)) r
        ];
        feed(e,
            t: t,
            bpm: 110.5,
            beatNum: b,
            beatEdge: edge,
            section: t < 8000 ? DynRate.quiet : DynRate.drop,
            drop: t == 8000);
        for (final r in visible) {
          if (!e.rings.contains(r)) cut++;
        }
        e.renderAt(t.toDouble());
        if (t > 1000) expect(e.ringsOnScreenAt(t.toDouble()), greaterThan(0));
      }
      expect(cut, 0);
    });
  });

  group('smooth transitions and clocks', () {
    test('section / stride / BPM changes never move a ring that is already out', () {
      final e = makeEnabled();
      final track = <double, double>{};
      var t = 0;
      void run(int until, double bpm, DynRate s) {
        final beatMs = 60000 / bpm;
        var last = (t / beatMs).floor();
        for (; t < until; t += 23) {
          final b = (t / beatMs).floor();
          feed(e, t: t, bpm: bpm, beatNum: b, beatEdge: b != last, section: s);
          last = b;
          e.renderAt(t.toDouble());
          for (final r in e.rings) {
            final ro = r.outerRadius(t.toDouble(), e.cornerNorm);
            final prev = track[r.emitMs];
            if (prev != null) {
              expect(ro, greaterThanOrEqualTo(prev));
              expect(ro - prev, lessThan(0.08), reason: 'no jump');
            }
            track[r.emitMs] = ro;
          }
        }
      }

      run(6000, 100, DynRate.normal);
      run(12000, 100, DynRate.drop);
      run(18000, 140, DynRate.normal);
      run(24000, 80, DynRate.quiet);
    });

    test('render clock never goes back: geometry is monotonic under jitter', () {
      final e = makeEnabled();
      final rnd = math.Random(3);
      final track = <double, double>{};
      var render = 0.0;
      for (var t = 0; t < 10000; t += 33) {
        final jt = t + rnd.nextInt(17) - 8;
        final b = (jt / 500).floor();
        feed(e, t: jt, bpm: 120, beatNum: b, beatEdge: jt % 500 < 33);
        for (var k = 0; k < 4; k++) {
          render += 8.3 + rnd.nextDouble() * 0.4 - (k == 0 ? 20 : 0);
          e.renderAt(render);
          for (final r in e.rings) {
            final ro = r.outerRadius(e.renderNowMs, e.cornerNorm);
            final prev = track[r.emitMs];
            if (prev != null) expect(ro, greaterThanOrEqualTo(prev));
            track[r.emitMs] = ro;
          }
        }
      }
    });

    test('viewport: rings leave past the real corner', () {
      final e = makeEnabled()..setViewport(390, 844);
      expect(e.cornerNorm, closeTo(0.5 * math.sqrt(390 * 390 + 844 * 844) / 390, 1e-9));
      e.setViewport(500, 500);
      expect(e.cornerNorm, closeTo(math.sqrt(2) / 2, 1e-9));
      e.setViewport(0, 100); // ignored
      expect(e.cornerNorm, closeTo(math.sqrt(2) / 2, 1e-9));
    });
  });

  group('group mode parity', () {
    test('host and client fed the same beats show the same rings', () {
      final host = makeEnabled();
      final client = makeEnabled();
      for (var t = 0; t < 12000; t += 23) {
        final b = (t / 468.75).floor();
        final edge = t % 469 < 23;
        feed(host, t: t, bpm: 128, beatNum: b, beatEdge: edge);
        feed(client, t: t, bpm: 128, beatNum: b, beatEdge: edge);
        host.renderAt(t.toDouble());
        client.renderAt(t.toDouble());
        expect(snapshot(client, t.toDouble()), snapshot(host, t.toDouble()));
      }
    });

    test('client recovers a dropped beat packet via the beatIdx step', () {
      final e = makeEnabled();
      var births = 0;
      var lastIdx = -1;
      for (var t = 0; t < 8000; t += 23) {
        final b = (t / 600).floor();
        // Beat edges never arrive; only beatIdx advances (host beats).
        final born = e.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: 100,
          beatEdge: false,
          downbeatEdge: false,
          dropEdge: false,
          isAccentBeat: false,
          isSecondaryAccent: false,
          beatIdx: b,
          beatPhase: 0,
          section: DynRate.normal,
          energy: 0.5,
          allowBeatIdxStep: true,
        );
        if (born) births++;
        lastIdx = b;
      }
      expect(lastIdx, greaterThan(10));
      expect(births, greaterThan(8));
    });
  });

  group('WCAG helpers kept', () {
    test('saturated red detection', () {
      expect(PulseV2Engine.isSaturatedRed(0xFFFF0000), isTrue);
      expect(PulseV2Engine.isSaturatedRed(0xFFFF8080), isFalse);
      expect(PulseV2Engine.isSaturatedRed(0xFF000000), isFalse);
    });
  });
}
