import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

/// 120 BPM, kick every 500 ms; the model hears eighths (240 BPM) and its last
/// beat is whichever eighth came last.
void main() {
  BeatThisLiveTracker make(bool fix) => BeatThisLiveTracker()
    ..applyRemoteConfig({'btl_tempo_src': 1, 'btl_half_fix': fix ? 1 : 0});

  /// Returns the share of frames whose phase is within 0.15 beat of the truth,
  /// after [skipMs].
  double run(BeatThisLiveTracker t,
      {double kickAt = 0, double secs = 12, double skipMs = 3000, double kick = 0.7}) {
    var good = 0, all = 0;
    var seen = 0.0;
    for (var i = 1; i * 20 <= secs * 1000; i++) {
      final now = i * 20.0;
      if (i % 12 == 0) seen = now; // the model runs every 240 ms
      final age = seen == 0 ? 0.0 : now - (seen - seen % 250);
      final since = (now - kickAt) % 500;
      t.onFrame(
        nowMs: now,
        btlBpm: 240,
        btlConf: 0.9,
        btlBeatAgeMs: age,
        bass: since < 100 ? kick : 0.1,
      );
      if (now < skipMs) continue;
      var e = (t.phase - (since + 15) / 500) % 1.0;
      if (e > 0.5) e = 1.0 - e;
      all++;
      if (e.abs() < 0.15) good++;
    }
    return good / all;
  }

  test('without the fix a 240 reading is ignored, as before', () {
    final t = make(false);
    run(t);
    expect(t.hasFreshData, isFalse);
  });

  test('with the fix the beat stays on the kick', () {
    for (final at in [0.0, 250.0]) {
      expect(run(make(true), kickAt: at), greaterThan(0.95), reason: '$at');
    }
  });

  test('one stray hit does not move a settled beat', () {
    final t = make(true);
    run(t);
    final before = t.phase;
    t.onFrame(
        nowMs: 12020,
        btlBpm: 240,
        btlConf: 0.9,
        btlBeatAgeMs: 12020 - 12000,
        bass: 0.9);
    expect((t.phase - before - 0.04).abs(), lessThan(0.1));
  });

  test('no bass: the phase holds instead of alternating', () {
    final t = make(true);
    var last = -1.0;
    var jumps = 0;
    var seen = 0.0;
    for (var i = 1; i <= 500; i++) {
      final now = i * 20.0;
      if (i % 12 == 0) seen = now;
      t.onFrame(
          nowMs: now,
          btlBpm: 240,
          btlConf: 0.9,
          btlBeatAgeMs: seen == 0 ? 0 : now - (seen - seen % 250));
      var d = last < 0 ? 0.0 : (t.phase - last) % 1.0;
      if (d > 0.5) d -= 1.0;
      if (i > 50 && d.abs() > 0.2) jumps++;
      last = t.phase;
    }
    expect(jumps, 0);
  });
}
