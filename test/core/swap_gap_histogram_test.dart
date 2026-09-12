import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/session_event_logger.dart';

void main() {
  group('swapGapBeatHistogram', () {
    // 120 BPM — the owner's reference material ("Survivor", one beat per half
    // second). Buckets: [sub-beat, 1, 2, 3, 4, 5+].
    const beatMs = 500.0;

    test('a clean stride-2 cadence is one bar at index 2', () {
      final h = swapGapBeatHistogram([1000, 1000, 1000, 1000], beatMs);
      expect(h, [0, 0, 4, 0, 0, 0]);
    });

    test('"zadene, dva izpusti, zadene" lands in bucket 3', () {
      // Hit, skip two, hit = a three-beat gap.
      final h = swapGapBeatHistogram([1000, 1500, 1000, 1500], beatMs);
      expect(h[2], 2);
      expect(h[3], 2);
    });

    test('the mean hides what the shape shows', () {
      // 1-, 2- and 3-beat gaps average to exactly 2 beats, so swaps/beat reads
      // like a clean stride 2 while the screen is visibly irregular.
      final ragged = swapGapBeatHistogram([500, 1000, 1500], beatMs);
      final clean = swapGapBeatHistogram([1000, 1000, 1000], beatMs);
      final meanRagged = (500 + 1000 + 1500) / 3;
      final meanClean = (1000 + 1000 + 1000) / 3;
      expect(meanRagged, meanClean);
      expect(ragged, isNot(clean));
      expect(ragged, [0, 1, 1, 1, 0, 0]);
    });

    test('jitter inside a beat still counts as that many beats', () {
      // +/- 20 % of a beat must not move a gap to the neighbouring bucket.
      final h = swapGapBeatHistogram([900, 1100, 1400, 1600], beatMs);
      expect(h[2], 2);
      expect(h[3], 2);
    });

    test('a swap inside the same beat is bucket 0, not bucket 1', () {
      final h = swapGapBeatHistogram([20, 120, 370], beatMs);
      expect(h[0], 3);
      expect(h.sublist(1), [0, 0, 0, 0, 0]);
      // 0.75 beat is the cut: at it, the gap counts as one beat.
      expect(swapGapBeatHistogram([375], beatMs), [0, 1, 0, 0, 0, 0]);
      expect(swapGapBeatHistogram([374], beatMs), [1, 0, 0, 0, 0, 0]);
    });

    test('anything five beats or longer piles into the last bucket', () {
      final h = swapGapBeatHistogram([2500, 4000, 20000], beatMs);
      expect(h[5], 3);
    });

    test('an unusable beat length reports nothing rather than guessing', () {
      expect(swapGapBeatHistogram([1000], 0), [0, 0, 0, 0, 0, 0]);
      expect(swapGapBeatHistogram([1000], -1), [0, 0, 0, 0, 0, 0]);
      expect(swapGapBeatHistogram([1000], double.nan), [0, 0, 0, 0, 0, 0]);
      expect(swapGapBeatHistogram([], beatMs), [0, 0, 0, 0, 0, 0]);
    });

    test('the histogram totals every gap it was given', () {
      final gaps = [20, 500, 1000, 1000, 1500, 2000, 9000];
      final h = swapGapBeatHistogram(gaps, beatMs);
      expect(h.reduce((a, b) => a + b), gaps.length);
    });
  });
}
