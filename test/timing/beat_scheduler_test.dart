import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/timing/beat_scheduler.dart';
import 'package:crowd/features/visualizer/timing/timing_telemetry.dart';

void main() {
  group('BeatScheduler', () {
    test('does not emit before tempo lock', () {
      final s = BeatScheduler();
      expect(s.poll(nowMs: 1000), isNull);
    });

    test('emits predicted tick after grace window once locked', () {
      // graceWaitMs=0 → fires immediately on isBeatDue with no confirm.
      final s = BeatScheduler(graceWaitMs: 0);
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);

      expect(s.poll(nowMs: 100), isNull);

      final tick = s.poll(nowMs: 500);
      expect(tick, isNotNull);
      expect(tick!.predicted, true);
      expect(tick.bpm, 120);
    });

    test('default grace window delays predicted tick by ~40 ms', () {
      final s = BeatScheduler(); // default graceWaitMs = 40
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);

      expect(s.poll(nowMs: 510), isNull,
          reason: 'still inside grace window after due');
      final tick = s.poll(nowMs: 545);
      expect(tick, isNotNull,
          reason: 'past grace window — predicted tick fires');
      expect(tick!.predicted, true);
    });

    test('confirming onset within window marks tick non-predicted', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);

      final tick = s.poll(nowMs: 510, confirmingOnsetMs: 510);
      expect(tick, isNotNull);
      expect(tick!.predicted, false);
    });

    test('out-of-window onset still emits predicted tick', () {
      final s = BeatScheduler(graceWaitMs: 0);
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);

      // Tick due at 500 ms; onset 220 ms later (well outside ±15 % window).
      // With graceWaitMs=0 the tick fires immediately, marked predicted.
      final tick = s.poll(nowMs: 510, confirmingOnsetMs: 720);
      expect(tick, isNotNull);
      expect(tick!.predicted, true,
          reason: 'off-beat onset must not mark tick confirmed');
    });

    test('beat index advances monotonically', () {
      final s = BeatScheduler(graceWaitMs: 0);
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);

      final t1 = s.poll(nowMs: 500);
      final t2 = s.poll(nowMs: 1000);
      final t3 = s.poll(nowMs: 1500);

      expect(t1!.beatIndex, 0);
      expect(t2!.beatIndex, 1);
      expect(t3!.beatIndex, 2);
    });

    test('min-tick-gap protects against duplicate emit in same frame', () {
      final s = BeatScheduler(minTickGapMs: 200, graceWaitMs: 0);
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);
      final t1 = s.poll(nowMs: 500);
      final t2 = s.poll(nowMs: 510);
      expect(t1, isNotNull);
      expect(t2, isNull);
    });

    test('reset returns scheduler to unlocked state', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 120, confidence: 0.8, nowMs: 0);
      s.reset();
      expect(s.isLocked, false);
      expect(s.poll(nowMs: 1000), isNull);
    });

    test('tempo snapshot exposes lock state for debug', () {
      final s = BeatScheduler();
      s.onBpmEstimate(bpm: 124, confidence: 0.8, nowMs: 0);
      final TempoLockSnapshot snap = s.tempoSnapshot(0);
      expect(snap.locked, true);
      expect(snap.stickyBpm, 124);
    });

    test('sustained tempo down-switch re-anchors phase and lengthens the beat', () {
      // Exercises the switch→re-anchor path (onBpmEstimate → _phase.anchor):
      // a confirmed 140→110 down-switch must change both the reported BPM and
      // the predicted tick spacing (140 BPM = 428 ms beat, 110 BPM = 545 ms).
      final s = BeatScheduler(graceWaitMs: 0);
      s.onBpmEstimate(bpm: 140, confidence: 0.8, nowMs: 0);
      expect(s.bpm, 140);

      // First beat at the 140 BPM interval (~428 ms).
      final fast = s.poll(nowMs: 429);
      expect(fast, isNotNull);
      expect(fast!.bpm, 140);

      // Sustain 110 BPM past the 2000 ms hold so TempoLock switches and the
      // scheduler re-anchors the predictor at the switch instant (t=3100).
      s.onBpmEstimate(bpm: 110, confidence: 0.8, nowMs: 1000);
      s.onBpmEstimate(bpm: 110, confidence: 0.8, nowMs: 2000);
      s.onBpmEstimate(bpm: 110, confidence: 0.8, nowMs: 3100);
      expect(s.bpm, 110, reason: 'sustained 110 must displace the sticky 140');

      // Re-anchored at 3100 → next beat ~545 ms later. Nothing should fire
      // before that interval elapses…
      expect(s.poll(nowMs: 3100 + 500), isNull,
          reason: 'beat now spaced at the slower 110 BPM interval');
      // …and the tick that does fire carries the new tempo.
      final slow = s.poll(nowMs: 3100 + 560);
      expect(slow, isNotNull);
      expect(slow!.bpm, 110);
    });
  });
}
