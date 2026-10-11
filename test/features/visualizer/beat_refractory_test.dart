// test/features/visualizer/beat_refractory_test.dart
//
// se_beat_refractory (2026-09-07): one visual event per grid beat, shared by
// the colour-swap and brightness-pulse paths. Pure logic, no music, no device.

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

void main() {
  // 120 BPM = 500 ms per beat; frac 0.9 → a 450 ms floor.
  bool blocks(int nowMs, int lastMs,
          {double frac = 0.9, bool locked = true, double bpm = 120}) =>
      beatRefractoryBlocks(
          frac: frac,
          nowMs: nowMs,
          lastEventMs: lastMs,
          locked: locked,
          bpm: bpm);

  test('a second event inside the same beat is suppressed', () {
    expect(blocks(1200, 1000), isTrue); // 200 ms later — same beat
    expect(blocks(1449, 1000), isTrue); // still inside the 450 ms floor
  });

  test('the next beat passes', () {
    expect(blocks(1450, 1000), isFalse);
    expect(blocks(1500, 1000), isFalse); // the real beat edge
  });

  test('frac 0 is the kill switch: nothing is ever blocked', () {
    expect(blocks(1001, 1000, frac: 0.0), isFalse);
  });

  test('an unlocked grid is never judged', () {
    expect(blocks(1200, 1000, locked: false), isFalse);
  });

  test('no previous event and no tempo are inert', () {
    expect(blocks(1200, 0), isFalse);
    expect(blocks(1200, 1000, bpm: 0), isFalse);
  });

  test('the floor scales with tempo, not with wall clock', () {
    // 60 BPM = 1000 ms per beat → the same 200 ms gap is still one beat.
    expect(blocks(1200, 1000, bpm: 60), isTrue);
    expect(blocks(1901, 1000, bpm: 60), isFalse);
    // 200 BPM = 300 ms per beat → 200 ms is already most of a beat.
    expect(blocks(1271, 1000, bpm: 200), isFalse);
  });

  test('maxMs caps the refractory window for micro-gap double-beat debounce', () {
    // 120 BPM, frac 0.9 = 450 ms window, but maxMs = 140 ms caps it
    expect(
        beatRefractoryBlocks(
            frac: 0.9,
            nowMs: 1100,
            lastEventMs: 1000,
            locked: true,
            bpm: 120,
            maxMs: 140.0),
        isTrue); // 100 ms <= 140 ms -> merged
    expect(
        beatRefractoryBlocks(
            frac: 0.9,
            nowMs: 1200,
            lastEventMs: 1000,
            locked: true,
            bpm: 120,
            maxMs: 140.0),
        isFalse); // 200 ms > 140 ms -> not blocked
  });
}
