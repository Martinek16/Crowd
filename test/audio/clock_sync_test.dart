import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/clock_sync.dart';

void main() {
  test('not ready before first sample', () {
    expect(ClockSync().ready, isFalse);
  });

  test('hostTime converts a local timestamp by subtracting offset', () {
    final cs = ClockSync();
    // client clock = host + 1000; one-way delay 15 ms → offset ~1015.
    cs.addOneWaySample(2000, 3015);
    expect(cs.hostTime(5000), closeTo(3985, 2.0));
  });

  test('one-way: first sample is ready and seeds the offset', () {
    final cs = ClockSync();
    // client clock = host + 1000; one-way delay 15 ms → delta = 1015.
    cs.addOneWaySample(2000, 3015);
    expect(cs.ready, isTrue);
    expect(cs.offsetMs, closeTo(1015, 0.1)); // offset + one-way floor
  });

  test('one-way: minimum-delay packet wins (offset snaps DOWN to the floor)', () {
    final cs = ClockSync();
    // host=1000 → client send-relative deltas: true offset 1000, varying delay.
    cs.addOneWaySample(1000, 2080); // delay 80 → delta 1080
    cs.addOneWaySample(2000, 3040); // delay 40 → delta 1040
    cs.addOneWaySample(3000, 4012); // delay 12 → delta 1012 (best)
    cs.addOneWaySample(4000, 5090); // delay 90 → delta 1090 (jitter, ignored)
    expect(cs.offsetMs, closeTo(1012, 0.5)); // tracks the lowest one-way delay
  });

  test('one-way: a lone low outlier expires out of the sliding window', () {
    final cs = ClockSync();
    cs.addOneWaySample(0, 900);        // bogus low delta 900 (would mis-seed)
    expect(cs.offsetMs, closeTo(900, 0.1));
    // A run of consistent real samples at delta ~1010 ages the outlier past the
    // ~4 s window, after which the floor settles on the true minimum.
    for (var i = 1; i <= 100; i++) {
      cs.addOneWaySample(i * 100, i * 100 + 1010);
    }
    expect(cs.offsetMs, closeTo(1010, 0.1));
  });

  test('one-way: recovers when the true floor drifts UP after the window', () {
    final cs = ClockSync();
    // Early low-delay packets establish a ~1010 floor.
    for (var i = 0; i < 50; i++) {
      cs.addOneWaySample(i * 100, i * 100 + 1010);
    }
    expect(cs.offsetMs, closeTo(1010, 0.1));
    // Offset genuinely drifts up to ~1040; after the old samples age out the
    // window, the floor follows instead of being pinned to the stale minimum.
    for (var i = 50; i < 150; i++) {
      cs.addOneWaySample(i * 100, i * 100 + 1040);
    }
    expect(cs.offsetMs, closeTo(1040, 0.1));
  });
}
