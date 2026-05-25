import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/timing/beat_scheduler.dart';
import 'package:crowd/features/visualizer/timing/timing_telemetry.dart';

/// Integration tests for [BeatScheduler] that simulate a real paint
/// loop fed with synthetic BPM estimates and onset events.  These prove
/// end-to-end behaviour rather than per-method correctness:
///
///  • Equal-distance ticks under clean conditions.
///  • PLL phase stability under bounded onset drift.
///  • Hysteresis on a true tempo switch (120 → 140 BPM).
///  • Robustness to off-beat noise.
///  • Lock-loss + recovery cycle.

/// 60 fps paint loop simulator.  Calls [body] every 16 ms from 0 to
/// [durationMs] inclusive, providing the current frame timestamp.
void _runPaintLoop(int durationMs, void Function(int nowMs) body) {
  for (var t = 0; t <= durationMs; t += 16) {
    body(t);
  }
}

void main() {
  group('BeatScheduler integration', () {
    test('clean 120 BPM emits ticks at equal distances (std-dev < 8 ms)',
        () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.9, nowMs: 0);

      final ticks = <BeatTick>[];
      _runPaintLoop(30000, (nowMs) {
        // Provide a perfect onset at every predicted beat (500, 1000, …)
        final int onBeat = (nowMs ~/ 500) * 500;
        final int? onset = (nowMs - onBeat).abs() < 16 ? onBeat : null;
        final tick = s.poll(nowMs: nowMs, confirmingOnsetMs: onset);
        if (tick != null) ticks.add(tick);
      });

      expect(ticks.length, greaterThan(55),
          reason: 'expected ~60 ticks over 30 s @ 120 BPM');

      // Inter-tick intervals
      final gaps = <int>[];
      for (var i = 1; i < ticks.length; i++) {
        gaps.add(ticks[i].nowMs - ticks[i - 1].nowMs);
      }
      final mean = gaps.reduce((a, b) => a + b) / gaps.length;
      final variance = gaps
              .map((g) => (g - mean) * (g - mean))
              .reduce((a, b) => a + b) /
          gaps.length;
      final stdDev = sqrt(variance);

      expect(mean, closeTo(500, 16),
          reason: 'mean gap should be one beat (±1 frame)');
      expect(stdDev, lessThan(8),
          reason: 'inter-tick variance must be small for equal-distance feel');
    });

    test('PLL holds phase under bounded onset drift (±20 ms jitter)', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.9, nowMs: 0);
      final rng = Random(42);

      // Pre-compute the jittered onset timestamps for each beat, then
      // deliver each onset on the first frame whose nowMs ≥ onset time.
      // This mirrors how a real onset detector dispatches events.
      final onsetTimes = <int>[
        for (var i = 1; i <= 40; i++) i * 500 + (rng.nextInt(41) - 20),
      ];
      var nextOnsetIdx = 0;

      final ticks = <BeatTick>[];
      _runPaintLoop(20000, (nowMs) {
        int? onset;
        if (nextOnsetIdx < onsetTimes.length &&
            nowMs >= onsetTimes[nextOnsetIdx]) {
          onset = onsetTimes[nextOnsetIdx];
          nextOnsetIdx++;
        }
        final tick = s.poll(nowMs: nowMs, confirmingOnsetMs: onset);
        if (tick != null) ticks.add(tick);
      });

      // Despite jitter, ticks should still be close to 500 ms apart.
      final gaps = <int>[];
      for (var i = 1; i < ticks.length; i++) {
        gaps.add(ticks[i].nowMs - ticks[i - 1].nowMs);
      }
      final mean = gaps.reduce((a, b) => a + b) / gaps.length;
      expect(mean, closeTo(500, 25),
          reason: 'PLL must absorb jitter without long-term drift');

      // Most ticks should be live-confirmed, not predicted.
      final confirmedRatio =
          ticks.where((t) => !t.predicted).length / ticks.length;
      expect(confirmedRatio, greaterThan(0.7),
          reason: 'with onsets inside window most ticks must confirm live');
    });

    test('sustained tempo switch 120→140 happens within 2.0–2.6 s', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.9, nowMs: 0);

      int? switchedAtMs;
      var lastBpm = 120.0;

      _runPaintLoop(8000, (nowMs) {
        // Switch upstream BPM at t=2000 — pretend BeatClock found 140.
        final upstreamBpm = nowMs < 2000 ? 120.0 : 140.0;
        s.onBpmEstimate(bpm: upstreamBpm, confidence: 0.85, nowMs: nowMs);
        if (s.bpm != lastBpm && switchedAtMs == null && s.bpm > 130) {
          switchedAtMs = nowMs;
        }
        lastBpm = s.bpm;
      });

      expect(switchedAtMs, isNotNull,
          reason: 'scheduler should eventually adopt new tempo');
      expect(switchedAtMs! - 2000, inInclusiveRange(2000, 2600),
          reason: 'hysteresis hold of 2000 ms with small slack');
    });

    test('off-beat noise does not produce extra ticks or pull phase', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.9, nowMs: 0);
      final rng = Random(7);

      final ticks = <BeatTick>[];
      _runPaintLoop(15000, (nowMs) {
        // Random off-beat noise: 1-in-6 frames pretends an onset arrives.
        int? noise;
        if (rng.nextInt(6) == 0) {
          // Place noise deliberately between beats (offset by 200 ms).
          final int onBeat = (nowMs ~/ 500) * 500;
          noise = onBeat + 200; // 200 ms after beat → far outside ±75 ms window
        }
        final tick = s.poll(nowMs: nowMs, confirmingOnsetMs: noise);
        if (tick != null) ticks.add(tick);
      });

      // Tick rate must remain ~2 Hz regardless of noise.
      expect(ticks.length, inInclusiveRange(27, 32),
          reason: '15 s @ 120 BPM ≈ 30 ticks; noise must not add extras');
      // All ticks should be predicted (no confirming onset inside window).
      final confirmed = ticks.where((t) => !t.predicted).length;
      expect(confirmed, 0,
          reason: 'noise outside window must never count as confirming');
    });

    test('lock-loss and recovery: ticks resume after confidence returns', () {
      final s = BeatScheduler();
      // Establish lock.
      s.onBpmEstimate(bpm: 120, confidence: 0.9, nowMs: 0);
      _runPaintLoop(2000, (nowMs) => s.poll(nowMs: nowMs));
      expect(s.isLocked, true);

      // Simulate lock loss — reset to mimic BeatClock notifyLockLost.
      s.reset();
      expect(s.isLocked, false);

      var ticksAfterRecovery = 0;
      // Recovery: confidence returns, fresh BPM estimate.
      _runPaintLoop(5000, (nowMs) {
        final absoluteMs = 5000 + nowMs;
        s.onBpmEstimate(bpm: 120, confidence: 0.85, nowMs: absoluteMs);
        if (s.poll(nowMs: absoluteMs) != null) ticksAfterRecovery++;
      });

      expect(s.isLocked, true);
      expect(ticksAfterRecovery, greaterThanOrEqualTo(8),
          reason: '5 s of recovery should yield ~10 ticks');
    });
  });
}
