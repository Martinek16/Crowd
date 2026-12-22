import 'package:crowd/audio/buildup_drop_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Strict unarmed mode (`bdd_strict`): false drops on hard kicks must go,
/// a real drop after a bass gap must stay.
int _runKicks(BuildupDropDetector d, {int seconds = 40}) {
  var drops = 0;
  var t = 0.0;
  const beatMs = 469.0; // 128 BPM
  for (int i = 0; i < seconds * 50; i++) {
    t += 20.0;
    final ph = (t % beatMs);
    final kick = ph < 60.0;
    final r = d.process(
      nowMs: t,
      rawRms: kick ? 0.45 : 0.16,
      subBass: kick ? 0.85 : 0.08,
      highEnergy: 0.2,
      spectralCentroid: 0.3,
    );
    if (r.dropEdge) drops++;
  }
  return drops;
}

void main() {
  test('kick train: plain bdd fires false drops, strict fires none', () {
    final plain = BuildupDropDetector()..applyRemoteConfig({'bdd_enabled': 1});
    final strict = BuildupDropDetector()
      ..applyRemoteConfig({'bdd_enabled': 1, 'bdd_strict': 1});
    expect(_runKicks(plain), greaterThan(3));
    expect(_runKicks(strict), 0);
  });

  test('strict: real drop after a 2 s bass gap past warm-up still fires', () {
    final d = BuildupDropDetector()
      ..applyRemoteConfig({'bdd_enabled': 1, 'bdd_strict': 1});
    var t = 0.0;
    var drops = 0;
    void frame(double rms, double sub) {
      t += 20.0;
      if (d.process(
              nowMs: t,
              rawRms: rms,
              subBass: sub,
              highEnergy: 0.2,
              spectralCentroid: 0.3)
          .dropEdge) {
        drops++;
      }
    }

    for (int i = 0; i < 20 * 50; i++) {
      final kick = (i * 20) % 469 < 60;
      frame(kick ? 0.3 : 0.16, kick ? 0.5 : 0.25);
    }
    expect(drops, 0);
    for (int i = 0; i < 100; i++) {
      frame(0.06, 0.03); // 2 s without bass
    }
    for (int i = 0; i < 10; i++) {
      frame(0.55, 0.95); // the hit
    }
    expect(drops, 1);
  });

  test('strict: hit during warm-up never fires', () {
    final d = BuildupDropDetector()
      ..applyRemoteConfig({'bdd_enabled': 1, 'bdd_strict': 1});
    var t = 0.0;
    var drops = 0;
    for (int i = 0; i < 100; i++) {
      t += 20.0;
      d.process(
          nowMs: t, rawRms: 0.05, subBass: 0.02, highEnergy: 0.1,
          spectralCentroid: 0.3);
    }
    for (int i = 0; i < 10; i++) {
      t += 20.0;
      if (d.process(
              nowMs: t, rawRms: 0.6, subBass: 0.95, highEnergy: 0.2,
              spectralCentroid: 0.3)
          .dropEdge) {
        drops++;
      }
    }
    expect(drops, 0);
  });

  test('strict flag off by default and keys are clamped', () {
    final d = BuildupDropDetector()
      ..applyRemoteConfig({
        'bdd_enabled': 1,
        'bdd_strict_warmup_ms': -5,
        'bdd_strict_gap_ms': 1e9,
      });
    expect(_runKicks(d), greaterThan(3));
  });
}
