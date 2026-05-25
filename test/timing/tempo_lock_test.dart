import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/timing/tempo_lock.dart';

void main() {
  group('TempoLock', () {
    test('first confident estimate locks immediately', () {
      final lock = TempoLock();
      final switched = lock.update(bpm: 124, confidence: 0.8, nowMs: 0);
      expect(switched, true);
      expect(lock.isLocked, true);
      expect(lock.bpm, 124);
    });

    test('rejects low-confidence first estimate', () {
      final lock = TempoLock();
      final switched = lock.update(bpm: 124, confidence: 0.2, nowMs: 0);
      expect(switched, false);
      expect(lock.isLocked, false);
      expect(lock.bpm, 0);
    });

    test('small jitter inside band does NOT switch', () {
      final lock = TempoLock();
      lock.update(bpm: 120, confidence: 0.8, nowMs: 0);
      // 5% jump — well inside 15% band
      final switched = lock.update(bpm: 126, confidence: 0.8, nowMs: 3000);
      expect(switched, false);
      expect(lock.bpm, 120);
    });

    test('sustained out-of-band candidate eventually switches', () {
      final lock = TempoLock();
      lock.update(bpm: 120, confidence: 0.8, nowMs: 0);

      // Candidate at 150 BPM (25% jump) starts at t=1000
      lock.update(bpm: 150, confidence: 0.8, nowMs: 1000);
      expect(lock.bpm, 120, reason: 'should not switch immediately');

      // Still candidate at t=2500 — only 1500 ms held, below 2000 ms
      lock.update(bpm: 150, confidence: 0.8, nowMs: 2500);
      expect(lock.bpm, 120, reason: 'hold time not yet met');

      // t=3100 — 2100 ms held → switch
      final switched = lock.update(bpm: 150, confidence: 0.8, nowMs: 3100);
      expect(switched, true);
      expect(lock.bpm, 150);
    });

    test('brief out-of-band spike does NOT switch (hysteresis)', () {
      final lock = TempoLock();
      lock.update(bpm: 120, confidence: 0.8, nowMs: 0);

      // Spike to 150 for 500 ms
      lock.update(bpm: 150, confidence: 0.8, nowMs: 1000);
      // Back to 120 before hold elapsed
      lock.update(bpm: 120, confidence: 0.8, nowMs: 1500);

      expect(lock.bpm, 120);
    });

    test('low-confidence reading resets candidate timer', () {
      final lock = TempoLock();
      lock.update(bpm: 120, confidence: 0.8, nowMs: 0);

      lock.update(bpm: 150, confidence: 0.8, nowMs: 1000);
      // Confidence collapses mid-hold
      lock.update(bpm: 150, confidence: 0.1, nowMs: 2000);
      // Confidence back high — timer should have restarted, no switch
      final switched = lock.update(bpm: 150, confidence: 0.8, nowMs: 3500);

      expect(switched, false);
      expect(lock.bpm, 120);
    });

    test('reset clears all state', () {
      final lock = TempoLock();
      lock.update(bpm: 120, confidence: 0.8, nowMs: 0);
      lock.reset();
      expect(lock.isLocked, false);
      expect(lock.bpm, 0);
    });
  });
}
