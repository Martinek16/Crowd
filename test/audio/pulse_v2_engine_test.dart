import 'dart:math' as math;

import 'package:crowd/audio/pulse_v2_engine.dart';
import 'package:crowd/audio/section_level.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PulseV2Engine makeEnabled({bool bg = false}) {
    return PulseV2Engine()
      ..applyRemoteConfig({'pe_v2': 1, 'pe_v2_bg': bg ? 1 : 0});
  }

  /// Helper: run a steady-tempo simulation at 60 Hz (16 ms step) and return
  /// spawn timestamps, max concurrent rings, min core area, and per-interval
  /// luminance envelope metrics.
  ({
    List<int> spawnMs,
    int maxRings,
    double minCoverage,
    double minCoreRadius,
    int puEmits,
  }) simulateSteady({
    required PulseV2Engine engine,
    required double bpm,
    required DynRate section,
    required bool confident,
    bool silent = false,
    bool saturatedRedB = false,
    int durationMs = 12000,
    int startMs = 0,
    int stepMs = 16,
    int accentCycle = 4,
    double energy = 0.50,
  }) {
    final beatMs = 60000.0 / bpm;
    var lastBeatNum = -1;
    final spawns = <int>[];
    var maxRings = 0;
    var minCoverage = double.infinity;
    var minCoreRadius = double.infinity;
    var puEmits = 0;

    for (var t = startMs; t < startMs + durationMs; t += stepMs) {
      final rel = (t - startMs).toDouble();
      final beatNum = (rel / beatMs).floor();
      final beatEdge = beatNum != lastBeatNum;
      lastBeatNum = beatNum;
      final beatPhase = ((rel - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
      final downbeat = beatEdge && (beatNum % 4 == 0);
      final isAccent = beatEdge && (beatNum % accentCycle == 0);
      final isSecondary = beatEdge &&
          !isAccent &&
          accentCycle == 4 &&
          (beatNum % 4 == 2);

      final emitted = engine.onFrame(
        nowMs: t,
        isSilent: silent,
        isConfidentPulse: confident && !silent,
        bpmConfidence: confident ? 0.85 : 0.20,
        bpm: bpm,
        beatEdge: beatEdge && !silent,
        downbeatEdge: downbeat && !silent,
        dropEdge: false,
        isAccentBeat: isAccent && !silent,
        isSecondaryAccent: isSecondary && !silent,
        beatIdx: beatNum,
        beatPhase: beatPhase,
        section: section,
        energy: energy,
        saturatedRedB: saturatedRedB,
      );
      if (emitted) {
        spawns.add(t);
        puEmits++;
      }
      if (engine.activeRingCount > maxRings) {
        maxRings = engine.activeRingCount;
      }
      final cov = engine.coverageAt(t.toDouble());
      if (cov < minCoverage) minCoverage = cov;
      if (engine.coreRadiusNorm < minCoreRadius) {
        minCoreRadius = engine.coreRadiusNorm;
      }
    }

    return (
      spawnMs: spawns,
      maxRings: maxRings,
      minCoverage: minCoverage,
      minCoreRadius: minCoreRadius,
      puEmits: puEmits,
    );
  }

  group('PulseV2Engine — config & dark launch', () {
    test('defaults OFF and preserves flags across reset()', () {
      final e = PulseV2Engine();
      expect(e.enabled, isFalse);
      expect(e.bgEnabled, isFalse);

      // Missing/null keys do not flip flags.
      e.applyRemoteConfig({});
      expect(e.enabled, isFalse);

      e.applyRemoteConfig({'pe_v2': 1, 'pe_v2_bg': 1});
      expect(e.enabled, isTrue);
      expect(e.bgEnabled, isTrue);

      e.reset();
      expect(e.enabled, isTrue);
      expect(e.bgEnabled, isTrue);
      expect(e.activeRingCount, 0);
      expect(e.mode, PulseV2Mode.silence);
    });

    test('bgMix is strictly 0 when pe_v2_bg = 0', () {
      final e = makeEnabled(bg: false);
      simulateSteady(
        engine: e,
        bpm: 120,
        section: DynRate.drop,
        confident: true,
        durationMs: 4000,
      );
      expect(e.bgMix, 0.0);
    });
  });

  group('PulseV2Engine — mandatory invariants (a)-(d) across full matrix', () {
    const bpms = [70.0, 120.0, 170.0];
    const sections = [DynRate.quiet, DynRate.normal, DynRate.drop];

    for (final bpm in bpms) {
      for (final section in sections) {
        test(
          'confident pulse: $bpm BPM x ${section.name} meets (a) >=400ms, (b) <=3 rings, (c) luminance envelope, (d) core always visible',
          () {
            final engine = makeEnabled();
            final res = simulateSteady(
              engine: engine,
              bpm: bpm,
              section: section,
              confident: true,
              durationMs: 16000,
            );

            // (a) Spawn spacing >= 400 ms.
            expect(res.spawnMs.length, greaterThanOrEqualTo(4));
            for (var i = 1; i < res.spawnMs.length; i++) {
              final gap = res.spawnMs[i] - res.spawnMs[i - 1];
              expect(
                gap,
                greaterThanOrEqualTo(PulseV2Engine.minSpawnGapMs),
                reason:
                    'Gap $gap ms < 400 ms at $bpm BPM / ${section.name}',
              );
            }

            // (b) Concurrent rings <= 3.
            expect(
              res.maxRings,
              lessThanOrEqualTo(PulseV2Engine.maxRings),
              reason: 'Exceeded 3 rings at $bpm BPM / ${section.name}',
            );

            // (d) Core always visible (area B > 0) in every single frame.
            expect(res.minCoreRadius,
                greaterThanOrEqualTo(PulseV2Engine.minCoreRadiusNorm));
            expect(res.minCoverage, greaterThan(0.0));

            // (c) Luminance envelope C(t) over a steady-state interval:
            // argmax C(t) in first 15% of interval AND C(end)/C(peak) <= 0.7.
            final e2 = makeEnabled();
            final beatMs = 60000.0 / bpm;
            var lastBeatNum = -1;
            var steadySpawns = <int>[];
            final samples = <(int t, double cov)>[];

            for (var t = 0; t < 16000; t += 10) {
              final beatNum = (t / beatMs).floor();
              final beatEdge = beatNum != lastBeatNum;
              lastBeatNum = beatNum;
              final beatPhase = ((t - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
              final downbeat = beatEdge && (beatNum % 4 == 0);
              final emitted = e2.onFrame(
                nowMs: t,
                isSilent: false,
                isConfidentPulse: true,
                bpmConfidence: 0.9,
                bpm: bpm,
                beatEdge: beatEdge,
                downbeatEdge: downbeat,
                dropEdge: false,
                isAccentBeat: downbeat,
                isSecondaryAccent: beatEdge && beatNum % 4 == 2,
                beatIdx: beatNum,
                beatPhase: beatPhase,
                section: section,
                energy: 0.50,
              );
              if (emitted) steadySpawns.add(t);
              samples.add((t, e2.coverageAt(t.toDouble())));
            }

            // Measure an interior steady-state interval (e.g. between spawn 3 and 4).
            expect(steadySpawns.length, greaterThanOrEqualTo(5));
            final t0 = steadySpawns[3];
            final t1 = steadySpawns[4];
            final interval = (t1 - t0).toDouble();
            double peakVal = -1;
            int peakT = t0;
            double endVal = 0;
            for (final s in samples) {
              if (s.$1 < t0 || s.$1 >= t1) continue;
              if (s.$2 > peakVal) {
                peakVal = s.$2;
                peakT = s.$1;
              }
              endVal = s.$2;
            }
            final peakFrac = (peakT - t0) / interval;
            final endRatio = endVal / peakVal;
            expect(
              peakFrac,
              lessThanOrEqualTo(0.15),
              reason:
                  'argmax C(t) at ${(peakFrac * 100).toStringAsFixed(1)}% (> 15%) for $bpm BPM / ${section.name}',
            );
            expect(
              endRatio,
              lessThanOrEqualTo(0.70),
              reason:
                  'C(end)/C(peak) = ${endRatio.toStringAsFixed(3)} (> 0.70) for $bpm BPM / ${section.name}',
            );
          },
        );

        test(
          'unreliable pulse (NO PULSE): $bpm BPM x ${section.name} emits 0 pu events, <=3 rings, core always visible',
          () {
            final engine = makeEnabled();
            final res = simulateSteady(
              engine: engine,
              bpm: bpm,
              section: section,
              confident: false,
              durationMs: 12000,
            );
            expect(res.puEmits, 0);
            expect(res.maxRings, lessThanOrEqualTo(PulseV2Engine.maxRings));
            expect(res.minCoreRadius,
                greaterThanOrEqualTo(PulseV2Engine.minCoreRadiusNorm));
            expect(res.minCoverage, greaterThan(0.0));
            expect(engine.mode, PulseV2Mode.breathing);
          },
        );
      }
    }

    test('silence: core always visible, resting ring present, 0 pu events', () {
      final engine = makeEnabled();
      final res = simulateSteady(
        engine: engine,
        bpm: 120,
        section: DynRate.normal,
        confident: false,
        silent: true,
        durationMs: 10000,
      );
      expect(res.puEmits, 0);
      expect(engine.mode, PulseV2Mode.silence);
      expect(engine.hasRestingRing, isTrue);
      expect(res.minCoreRadius,
          greaterThanOrEqualTo(PulseV2Engine.minCoreRadiusNorm));
      expect(res.minCoverage, greaterThan(0.0));
    });

    test('saturated red B raises spawn floor to >= 500 ms', () {
      expect(PulseV2Engine.isSaturatedRed(0xFFFF1010), isTrue);
      expect(PulseV2Engine.isSaturatedRed(0xFF2080FF), isFalse);

      final engine = makeEnabled();
      final res = simulateSteady(
        engine: engine,
        bpm: 140, // beatMs = 428 ms (< 500 ms -> must step up to stride 2)
        section: DynRate.drop,
        confident: true,
        saturatedRedB: true,
        durationMs: 10000,
      );
      for (var i = 1; i < res.spawnMs.length; i++) {
        expect(
          res.spawnMs[i] - res.spawnMs[i - 1],
          greaterThanOrEqualTo(PulseV2Engine.minSpawnGapRedMs),
        );
      }
    });

    test('previous ring is still visible when the next spawns (T >= 1.5*I)', () {
      final engine = makeEnabled();
      final beatMs = 60000.0 / 70.0; // slow 70 BPM (857 ms)
      var lastBeatNum = -1;
      var checked = 0;
      for (var t = 0; t < 10000; t += 16) {
        final beatNum = (t / beatMs).floor();
        final beatEdge = beatNum != lastBeatNum;
        lastBeatNum = beatNum;
        final beatPhase = ((t - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
        final prevCount = engine.activeRingCount;
        final emitted = engine.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: 70.0,
          beatEdge: beatEdge,
          downbeatEdge: beatEdge && beatNum % 4 == 0,
          dropEdge: false,
          isAccentBeat: beatEdge && beatNum % 4 == 0,
          isSecondaryAccent: false,
          beatIdx: beatNum,
          beatPhase: beatPhase,
          section: DynRate.normal,
          energy: 0.5,
        );
        if (emitted && t > 2000) {
          // Previous ring must still be alive when the new one spawns.
          expect(prevCount, greaterThanOrEqualTo(1));
          expect(engine.activeRingCount, greaterThanOrEqualTo(2));
          checked++;
        }
      }
      expect(checked, greaterThanOrEqualTo(4));
    });

    test('rings never exceed R_max = 0.47 * S', () {
      final ring = PulseV2Ring(
        emitMs: 0,
        lifeMs: 1000,
        ease: 2.5,
        w0: 0.09,
        alpha0: 0.9,
        rStart: 0.12,
        accent: true,
      );
      for (var t = 0; t <= 1200; t += 20) {
        final u = ring.progress(t.toDouble());
        expect(ring.radiusNorm(u), lessThanOrEqualTo(PulseV2Ring.rMax + 1e-9));
      }
      expect(ring.alpha(1.0), 0.0);
    });
  });

  group('PulseV2Engine — mandatory invariant (e): smooth transitions', () {
    test('normal -> drop, stride 2 -> 1, and BPM step never jump or evict mid-flight rings', () {
      final engine = makeEnabled();
      // Track every ring object identity & its monotonically increasing radius.
      final lastRadiusByRing = <PulseV2Ring, double>{};
      final activeSet = <PulseV2Ring>{};

      var t = 0;
      var beatIdx = 0;
      var nextBeatMs = 0.0;

      for (var step = 0; step < 900; step++) {
        t = step * 16;
        // Phase 0..4s: 150 BPM normal (stride 2)
        // Phase 4..8s: 120 BPM drop (stride 1 + dropEdge at 4s)
        // Phase 8..14.4s: 80 BPM quiet (stride 1)
        final double bpm;
        final DynRate section;
        var dropEdge = false;
        if (t < 4000) {
          bpm = 150.0;
          section = DynRate.normal;
        } else if (t < 8000) {
          bpm = 120.0;
          section = DynRate.drop;
          dropEdge = t >= 4000 && t < 4016;
        } else {
          bpm = 80.0;
          section = DynRate.quiet;
        }

        final beatMs = 60000.0 / bpm;
        var beatEdge = false;
        if (t >= nextBeatMs) {
          beatEdge = true;
          beatIdx++;
          nextBeatMs = t + beatMs;
        }
        final beatPhase =
            (1.0 - ((nextBeatMs - t) / beatMs)).clamp(0.0, 1.0);

        engine.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: bpm,
          beatEdge: beatEdge,
          downbeatEdge: beatEdge && beatIdx % 4 == 0,
          dropEdge: dropEdge,
          isAccentBeat: beatEdge && beatIdx % 4 == 0,
          isSecondaryAccent: beatEdge && beatIdx % 4 == 2,
          beatIdx: beatIdx,
          beatPhase: beatPhase,
          section: section,
          energy: 0.52,
        );

        // Check no live ring disappeared prematurely (before progress >= 1.0).
        for (final prev in activeSet.toList()) {
          if (!engine.rings.contains(prev)) {
            expect(
              prev.progress(t.toDouble()),
              greaterThanOrEqualTo(1.0),
              reason: 'Mid-flight ring evicted prematurely at t=$t ms',
            );
            activeSet.remove(prev);
          }
        }

        // Check every active ring moved smoothly outward without jumping.
        for (final ring in engine.rings) {
          activeSet.add(ring);
          final u = ring.progress(t.toDouble());
          final r = ring.radiusNorm(u);
          final prevR = lastRadiusByRing[ring];
          if (prevR != null) {
            expect(r, greaterThanOrEqualTo(prevR - 1e-9),
                reason: 'Ring jumped backward at t=$t ms');
            expect(r - prevR, lessThan(0.08),
                reason: 'Ring jumped forward by ${r - prevR} in 16 ms');
          }
          lastRadiusByRing[ring] = r;
        }
        expect(engine.activeRingCount, lessThanOrEqualTo(3));
      }
    });

    test('loss of pulse transitions pulse -> coast (2 bars) -> breathing -> recovery on downbeat', () {
      final engine = makeEnabled();
      final beatMs = 500.0; // 120 BPM
      var lastBeatNum = -1;
      var sawCoast = false;
      var sawBreathing = false;
      var coastOrBreathPu = 0;

      for (var t = 0; t < 24000; t += 20) {
        final beatNum = (t / beatMs).floor();
        final beatEdge = beatNum != lastBeatNum;
        lastBeatNum = beatNum;
        final beatPhase = ((t - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
        final downbeat = beatEdge && beatNum % 4 == 0;

        // 0..4s: confident pulse
        // 4..16s: low confidence (loss after 2s -> 6s coast -> 10s breathing)
        // 16..24s: recovery (conf 0.85)
        final confident = t < 4000 || t >= 16000;
        final emitted = engine.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: confident,
          bpmConfidence: confident ? 0.85 : 0.20,
          bpm: 120.0,
          beatEdge: beatEdge,
          downbeatEdge: downbeat,
          dropEdge: false,
          isAccentBeat: downbeat,
          isSecondaryAccent: false,
          beatIdx: beatNum,
          beatPhase: beatPhase,
          section: DynRate.normal,
          energy: 0.50,
        );
        if (engine.mode == PulseV2Mode.coast) sawCoast = true;
        if (engine.mode == PulseV2Mode.breathing) sawBreathing = true;
        if (!confident && emitted) coastOrBreathPu++;
        expect(engine.coreRadiusNorm,
            greaterThanOrEqualTo(PulseV2Engine.minCoreRadiusNorm));
      }

      expect(sawCoast, isTrue);
      expect(sawBreathing, isTrue);
      expect(coastOrBreathPu, 0);
      expect(engine.mode, PulseV2Mode.pulse);
    });
  });

  group('PulseV2Engine — AccentProfile & WCAG bg luminance', () {
    test('AccentProfile accent beat produces thicker ring than non-accent beat', () {
      final engine = makeEnabled();
      // Beat 0: accent = false (e.g. 3-cycle where accent is on beat 1)
      engine.onFrame(
        nowMs: 0,
        isSilent: false,
        isConfidentPulse: true,
        bpmConfidence: 0.9,
        bpm: 120,
        beatEdge: true,
        downbeatEdge: false,
        dropEdge: false,
        isAccentBeat: false,
        isSecondaryAccent: false,
        beatIdx: 0,
        beatPhase: 0.0,
        section: DynRate.normal,
        energy: 0.5,
      );
      final normalW0 = engine.rings.last.w0;

      // Beat 1 (500 ms later): AccentProfile marks accent = true
      engine.onFrame(
        nowMs: 500,
        isSilent: false,
        isConfidentPulse: true,
        bpmConfidence: 0.9,
        bpm: 120,
        beatEdge: true,
        downbeatEdge: false,
        dropEdge: false,
        isAccentBeat: true,
        isSecondaryAccent: false,
        beatIdx: 1,
        beatPhase: 0.0,
        section: DynRate.normal,
        energy: 0.5,
      );
      final accentW0 = engine.rings.last.w0;
      expect(accentW0, greaterThan(normalW0 * 1.3));
    });

    test('WCAG maxSafeBgMix guarantees |L(mix) - L(A)| < 0.08 across extreme palettes', () {
      const palettes = [
        (0xFF000000, 0xFFFFFFFF), // black -> white
        (0xFF808080, 0xFFFFFFFF), // mid-gray -> white (high sRGB luminance slope)
        (0xFFFFFFFF, 0xFF000000), // white -> black
        (0xFF101828, 0xFFC4472F), // Crowd navy -> terracotta
        (0xFFF5EFE6, 0xFF4C875A), // warm sand -> sage green
      ];
      for (final (a, b) in palettes) {
        final safeMax = PulseV2Engine.maxSafeBgMix(a, b);
        final lumA = PulseV2Engine.relativeLuminance(a);
        final lumMixed = PulseV2Engine.relativeLuminance(
          PulseV2Engine.lerpArgb(a, b, safeMax),
        );
        expect(
          (lumMixed - lumA).abs(),
          lessThan(PulseV2Engine.maxBgLuminanceDelta + 1e-6),
          reason:
              'Palette ${a.toRadixString(16)}->${b.toRadixString(16)} exceeded 0.08 delta L',
        );
      }
    });
  });

  group('PulseV2Engine — Group Mode host/client parity', () {
    test('host and client receiving same ShowClock beatIdx/phase/section render identical frames', () {
      final host = makeEnabled();
      final client = makeEnabled();
      final beatMs = 60000.0 / 128.0; // 468.75 ms
      var lastBeatNum = -1;

      for (var t = 0; t < 10000; t += 20) {
        final beatNum = (t / beatMs).floor();
        final beatEdge = beatNum != lastBeatNum;
        lastBeatNum = beatNum;
        final beatPhase = ((t - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
        final downbeat = beatEdge && beatNum % 4 == 0;
        final section = t < 5000 ? DynRate.normal : DynRate.drop;

        host.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: 128.0,
          beatEdge: beatEdge,
          downbeatEdge: downbeat,
          dropEdge: false,
          isAccentBeat: downbeat,
          isSecondaryAccent: beatEdge && beatNum % 4 == 2,
          beatIdx: beatNum,
          beatPhase: beatPhase,
          section: section,
          energy: 0.5,
        );

        // Client receives identical syncTick beatIdx/beatPhase/section.
        client.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: 128.0,
          beatEdge: beatEdge,
          downbeatEdge: downbeat,
          dropEdge: false,
          isAccentBeat: downbeat,
          isSecondaryAccent: beatEdge && beatNum % 4 == 2,
          beatIdx: beatNum,
          beatPhase: beatPhase,
          section: section,
          energy: 0.5,
        );

        expect(client.mode, host.mode);
        expect(client.stride, host.stride);
        expect(client.activeRingCount, host.activeRingCount);
        expect(client.coreRadiusNorm, closeTo(host.coreRadiusNorm, 1e-9));
        expect(
          client.coverageAt(t.toDouble()),
          closeTo(host.coverageAt(t.toDouble()), 1e-9),
        );
      }
    });

    test('client recovers stride parity via beatIdx even when an isBeat=1 packet is dropped', () {
      final host = makeEnabled();
      final client = makeEnabled();
      final beatMs = 500.0; // 120 BPM
      var lastBeatNum = -1;

      for (var t = 0; t < 6000; t += 20) {
        final beatNum = (t / beatMs).floor();
        final beatEdge = beatNum != lastBeatNum;
        lastBeatNum = beatNum;
        final beatPhase = ((t - beatNum * beatMs) / beatMs).clamp(0.0, 1.0);
        final downbeat = beatEdge && beatNum % 4 == 0;

        host.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: true,
          bpmConfidence: 0.9,
          bpm: 120.0,
          beatEdge: beatEdge,
          downbeatEdge: downbeat,
          dropEdge: false,
          isAccentBeat: downbeat,
          isSecondaryAccent: false,
          beatIdx: beatNum,
          beatPhase: beatPhase,
          section: DynRate.normal,
          energy: 0.5,
        );

        // Simulate dropping the exact packet where beatEdge == true on beat 4.
        final droppedBeatPacket = beatNum == 4 && beatEdge;
        if (!droppedBeatPacket) {
          client.onFrame(
            nowMs: t,
            isSilent: false,
            isConfidentPulse: true,
            bpmConfidence: 0.9,
            bpm: 120.0,
            beatEdge: beatEdge,
            downbeatEdge: downbeat,
            dropEdge: false,
            isAccentBeat: downbeat,
            isSecondaryAccent: false,
            beatIdx: beatNum,
            beatPhase: beatPhase,
            section: DynRate.normal,
            energy: 0.5,
            allowBeatIdxStep: true,
          );
        }
      }

      // After recovery, client still matches host's ring count and stride.
      expect(client.stride, host.stride);
      expect(client.activeRingCount, host.activeRingCount);
      expect(math.min(client.activeRingCount, 3), greaterThanOrEqualTo(1));
    });

    test('QA regression: interleaved 30 Hz jittered audio + 120 Hz render never jumps rings backwards', () {
      final engine = makeEnabled();
      final lastRadius = <PulseV2Ring, double>{};
      var audioMs = 0;

      for (var frame = 0; frame < 600; frame++) {
        // 120 Hz paint step (8.33 ms)
        engine.advanceRender(8.33);

        // Every 4 paint frames (~33.3 ms), deliver a jittered audio frame
        // whose timestamp is up to 10 ms behind renderNowMs.
        if (frame % 4 == 0) {
          audioMs = (frame * 8.33).round() - (frame % 8 == 0 ? 10 : 0);
          final beatNum = audioMs >= 0 ? (audioMs / 500.0).floor() : 0;
          final beatEdge = frame % 60 == 0;
          engine.onFrame(
            nowMs: math.max(0, audioMs),
            isSilent: false,
            isConfidentPulse: true,
            bpmConfidence: 0.9,
            bpm: 120.0,
            beatEdge: beatEdge,
            downbeatEdge: beatEdge && beatNum % 4 == 0,
            dropEdge: false,
            isAccentBeat: beatEdge && beatNum % 4 == 0,
            isSecondaryAccent: false,
            beatIdx: beatNum,
            beatPhase: ((math.max(0, audioMs) % 500) / 500.0),
            section: DynRate.normal,
            energy: 0.5,
          );
        }

        final now = engine.renderNowMs;
        for (final ring in engine.rings) {
          final r = ring.radiusNorm(ring.progress(now));
          final prev = lastRadius[ring];
          if (prev != null) {
            expect(r, greaterThanOrEqualTo(prev - 1e-9),
                reason: 'Ring moved backwards at render frame $frame');
          }
          lastRadius[ring] = r;
        }
      }
      expect(lastRadius, isNotEmpty);
    });

    test('QA regression: spawn spacing >= 400 ms holds across coast -> breathing -> pulse', () {
      final engine = makeEnabled();
      final allSpawns = <double>[];
      final seenRings = <PulseV2Ring>{};

      for (var t = 0; t < 26000; t += 16) {
        final beatNum = (t / 500.0).floor();
        final prevBeat = ((t - 16) / 500.0).floor();
        final beatEdge = t == 0 || beatNum != prevBeat;
        final confident = t < 3000 || t >= 18000;

        engine.onFrame(
          nowMs: t,
          isSilent: false,
          isConfidentPulse: confident,
          bpmConfidence: confident ? 0.85 : 0.15,
          bpm: 120.0,
          beatEdge: beatEdge,
          downbeatEdge: beatEdge && beatNum % 4 == 0,
          dropEdge: false,
          isAccentBeat: beatEdge && beatNum % 4 == 0,
          isSecondaryAccent: false,
          beatIdx: beatNum,
          beatPhase: ((t % 500) / 500.0),
          section: DynRate.normal,
          energy: 0.5,
        );

        for (final r in engine.rings) {
          if (seenRings.add(r)) {
            allSpawns.add(r.emitMs);
          }
        }
      }

      expect(allSpawns.length, greaterThanOrEqualTo(6));
      for (var i = 1; i < allSpawns.length; i++) {
        expect(
          allSpawns[i] - allSpawns[i - 1],
          greaterThanOrEqualTo(PulseV2Engine.minSpawnGapMs - 1e-6),
          reason:
              'Transition spawn gap ${allSpawns[i] - allSpawns[i - 1]} ms < 400 ms',
        );
      }
    });
  });
}
