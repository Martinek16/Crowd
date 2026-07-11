import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/swap_scheduler.dart';

void main() {
  test('next swap is the first stride-aligned beat after now (host time)', () {
    final s = SwapScheduler();
    // 120 BPM => 500 ms/beat. anchor (beat 1) at host 1000. stride 4 => swap every 2000 ms.
    s.updateGrid(bpm: 120, anchorHostMs: 1000, swapStride: 4, epoch: 1);
    expect(s.nextSwapHostMs(nowHostMs: 1000), 3000); // 1000 + 4*500
    expect(s.nextSwapHostMs(nowHostMs: 3100), 5000);
  });

  test('exact boundary returns the following swap (strictly after now)', () {
    final s = SwapScheduler();
    s.updateGrid(bpm: 120, anchorHostMs: 1000, swapStride: 4, epoch: 1);
    expect(s.nextSwapHostMs(nowHostMs: 3000), 5000);
  });

  test('epoch change re-anchors', () {
    final s = SwapScheduler();
    s.updateGrid(bpm: 120, anchorHostMs: 1000, swapStride: 4, epoch: 1);
    s.updateGrid(bpm: 120, anchorHostMs: 1250, swapStride: 4, epoch: 2);
    expect(s.nextSwapHostMs(nowHostMs: 1300), 3250);
  });

  test('palette index is deterministic from seed + swap count', () {
    final s = SwapScheduler();
    s.updateGrid(bpm: 120, anchorHostMs: 0, swapStride: 4, epoch: 1, paletteSeed: 7);
    final a = s.paletteIndexForSwapAt(2000); // 1st swap
    final b = s.paletteIndexForSwapAt(4000); // 2nd swap
    expect(a, isNot(equals(b)));
    // Deterministic: same swap time → same index.
    expect(s.paletteIndexForSwapAt(2000), equals(a));
  });

  test('not ready before a grid is supplied', () {
    expect(SwapScheduler().ready, isFalse);
  });

  test('currentSwapIndex floors to the interval containing host time', () {
    final s = SwapScheduler();
    // stride 4 @ 120 BPM => 2000 ms per swap, anchor at 1000.
    s.updateGrid(bpm: 120, anchorHostMs: 1000, swapStride: 4, epoch: 1);
    expect(s.currentSwapIndex(1000), 0); // exactly on anchor
    expect(s.currentSwapIndex(2999), 0); // just before first boundary
    expect(s.currentSwapIndex(3000), 1); // on first boundary
    expect(s.currentSwapIndex(5000), 2);
  });

  test('currentSwapIndex increments by one per boundary crossed', () {
    final s = SwapScheduler();
    s.updateGrid(bpm: 120, anchorHostMs: 1000, swapStride: 4, epoch: 1);
    // Walking forward across two boundaries advances the index by exactly two,
    // which is what drives one A/B toggle per boundary on the follower.
    final before = s.currentSwapIndex(2900);
    final after = s.currentSwapIndex(2900 + 2 * 2000);
    expect(after - before, 2);
  });
}
