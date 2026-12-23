import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'show_clock_test.dart' show basic, frame, live;

/// `fe_start_calm_s` (issue-171): held until the model and the published
/// tempo first agree, or the cap.
void main() {
  /// Frames at [bpm]; the model says [model] with [conf] from [modelAt] ms.
  int? releasedAt(
    Map<String, dynamic> cfg, {
    double bpm = 130,
    double model = 130,
    double conf = 0.9,
    int modelAt = 2000,
  }) {
    final c = ShowClock()
      ..applyRemoteConfig({...live, 'btl_tempo_src': 1, ...cfg});
    for (var t = 0; t < 20000; t += 21) {
      final has = t >= modelAt;
      final f = frame(t, bpm: bpm);
      final a = f.copyWith(
        btlActive: has,
        raw: AudioFeatures(
          env: f.raw.env,
          onset: f.raw.onset,
          bands: f.raw.bands,
          rms: f.raw.rms,
          peak: f.raw.peak,
          timestamp: t,
          btlBpm: has ? model : null,
          btlConf: has ? conf : null,
        ),
      );
      c.startFrame(a, t);
      basic(c, t, a);
      if (t > 0 && !c.startHolding) return t;
    }
    return null;
  }

  const on = {'fe_start_calm_s': 8};

  test('off by default', () {
    expect(releasedAt(const {}), 21);
  });

  test('released once sure readings have agreed for a second', () {
    expect(releasedAt(on), closeTo(3000, 60));
  });

  test('half and double of the model tempo agree', () {
    expect(releasedAt(on, model: 65), closeTo(3000, 60));
    expect(releasedAt(on, model: 260), closeTo(3000, 60));
  });

  test('one sure reading does not release', () {
    final c = ShowClock()
      ..applyRemoteConfig({'btl_tempo_src': 1, ...on});
    for (var t = 0; t < 7000; t += 21) {
      final f = frame(t, bpm: 130);
      c.startFrame(
          f.copyWith(
              btlActive: true,
              raw: AudioFeatures(
                env: 0,
                onset: 0,
                bands: f.raw.bands,
                rms: f.raw.rms,
                peak: f.raw.peak,
                timestamp: t,
                btlBpm: 130,
                btlConf: t >= 2000 && t < 2040 ? 0.9 : 0.2,
              )),
          t);
      expect(c.startHolding, isTrue, reason: 't=$t');
    }
  });

  test('the cap runs without a beat ever in scope', () {
    final c = ShowClock()..applyRemoteConfig({'btl_tempo_src': 1, ...on});
    for (var t = 0; t <= 8000; t += 20) {
      c.startFrame(frame(t), t);
    }
    expect(c.startHolding, isFalse);
  });

  test('an unsure or different reading waits for the cap', () {
    expect(releasedAt(on, conf: 0.3), closeTo(8000, 100));
    expect(releasedAt(on, bpm: 175), closeTo(8000, 100));
    expect(releasedAt(on, modelAt: 1 << 30), closeTo(8000, 100));
  });
}
