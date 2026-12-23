import 'package:crowd/audio/gap_tempo_hold.dart';
import 'package:flutter_test/flutter_test.dart';

/// `fe_gap_keep_tempo` (issue-172).
void main() {
  GapTempoHold on() => GapTempoHold()..applyRemoteConfig({'fe_gap_keep_tempo': 1});

  /// 130 BPM for 10 s, a hole of [gapMs], then the trackers say 194 and the
  /// model says [model] from [modelAt] ms after the hole. Returns the time
  /// after the hole at which the hold ends, or null if there is none.
  int? heldFor(GapTempoHold h,
      {int gapMs = 4900, double? model, int modelAt = 8000}) {
    for (var t = 0; t < 10000; t += 21) {
      expect(h.onFrame(nowMs: t + 0.0, bpm: 130, sure: true), isNull);
    }
    final from = 10000 + gapMs;
    var held = false;
    for (var t = 0; t < 60000; t += 21) {
      final has = model != null && t >= modelAt;
      final out = h.onFrame(
          nowMs: from + t + 0.0,
          bpm: 194,
          sure: true,
          modelBpm: has ? model : null,
          modelConf: has ? 0.9 : null);
      if (out == null) return held ? t : null;
      expect(out, 130);
      held = true;
    }
    return 60000;
  }

  test('off by default', () {
    expect(heldFor(GapTempoHold()), isNull);
  });

  test('no hole, a short one or a long one: nothing is held', () {
    expect(heldFor(on(), gapMs: 500), isNull);
    expect(heldFor(on(), gapMs: 40000), isNull);
  });

  test('ends when the model is back on the same tempo', () {
    expect(heldFor(on(), model: 130), closeTo(9000, 60));
  });

  test('another tempo has to stay five seconds', () {
    expect(heldFor(on(), model: 105), closeTo(13000, 60));
  });

  test('without a model it ends after 30 s', () {
    expect(heldFor(on()), closeTo(30000, 60));
  });
}
