import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/session_event_logger.dart';

void main() {
  group('swapGapMsHistogram — the metric that survives a wrong tempo', () {
    test('the owner session of 2026-09-14, in absolute time', () {
      // The app ran at 200 BPM on a 97.5 BPM song; the 334 ms floor threw away
      // every second swap, so what reached the screen was a 600 ms cadence
      // against a real beat of 615 ms. In BEATS that reads as a clean 2, which
      // is what made it look like the good song. In milliseconds it is 600, and
      // 600 against a record the owner knows is 97.5 BPM is the whole finding.
      final h = swapGapMsHistogram(<int>[600, 600, 600, 600]);
      expect(h, <int>[0, 0, 0, 4, 0, 0, 0]); // the 500-700 ms bin
    });

    test('bins by edge, and nothing lands in two of them', () {
      expect(swapGapMsHistogram(<int>[249]), <int>[1, 0, 0, 0, 0, 0, 0]);
      expect(swapGapMsHistogram(<int>[250]), <int>[0, 1, 0, 0, 0, 0, 0]);
      expect(swapGapMsHistogram(<int>[349]), <int>[0, 1, 0, 0, 0, 0, 0]);
      expect(swapGapMsHistogram(<int>[350]), <int>[0, 0, 1, 0, 0, 0, 0]);
      expect(swapGapMsHistogram(<int>[1500]), <int>[0, 0, 0, 0, 0, 0, 1]);
      expect(swapGapMsHistogram(<int>[9999]), <int>[0, 0, 0, 0, 0, 0, 1]);
      final many = swapGapMsHistogram(<int>[100, 300, 400, 600, 800, 1200, 2000]);
      expect(many, <int>[1, 1, 1, 1, 1, 1, 1]);
      expect(many.fold<int>(0, (a, b) => a + b), 7);
    });

    test('needs no tempo at all — the same gaps, two different beliefs', () {
      // Identical material, two wrong tempos: the beat histogram moves, the
      // millisecond one does not. That is the point of having it.
      final gaps = <int>[600, 600, 600, 600];
      expect(swapGapBeatHistogram(gaps, 300).toString(),
          isNot(swapGapBeatHistogram(gaps, 615).toString()));
      expect(swapGapMsHistogram(gaps), swapGapMsHistogram(gaps));
    });
  });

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
