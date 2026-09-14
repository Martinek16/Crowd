import 'dart:math';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter_test/flutter_test.dart';

/// §6.5-g — the tempo source changes on EVIDENCE, never on its absence.
///
/// The owner hears the stopping as the show "waiting", and it is not a bad
/// source but a CHANGING one: on session 56c7ab48 the measure was the source in
/// 63 % of frames and the old arbiter in the rest, and the fused tempo averaged
/// 149.3 while both estimators sat near 128.
void main() {
  test('holding the last accepted tempo removes the jumps', () {
    ({int jumps, int frames, double share}) run(bool on) {
      final a = AudioAnalyzer();
      a.applyRemoteConfig(<String, dynamic>{
        'bex_enabled': 1,
        'bex_tempo_src': on ? 1 : 0,
      });
      final rng = Random(11);
      var nextBeatUs = 0;
      var prev = 0.0;
      var jumps = 0;
      var frames = 0;
      var src = 0;
      // 128 BPM rock, a third of the beats weak, and a native bank that flaps
      // between 140 and 200 the way the field session did.
      for (var tMs = 0; tMs < 180000; tMs += 21) {
        final tUs = tMs * 1000;
        var isBeat = false;
        if (tUs >= nextBeatUs) {
          isBeat = true;
          nextBeatUs += 468750; // 128 BPM
        }
        final weak = isBeat && rng.nextDouble() < 0.33;
        final nativeBpm = (tMs ~/ 7000) % 2 == 0 ? 140.0 : 200.0;
        final r = a.analyze(AudioFeatures(
          env: 0.5,
          onset: isBeat ? (weak ? 0.30 : 0.95) : 0.05,
          bands: const <double>[0.3, 0.25, 0.2, 0.1, 0.05, 0.02],
          rms: 0.25,
          peak: 0.6,
          timestamp: tMs,
          spectralCentroid: 0.4,
          nativeTempoBpm: nativeBpm,
          nativeTempoConf: 0.85,
          nativeOsf: isBeat ? (weak ? 0.30 : 0.95) : 0.05,
        ));
        frames++;
        if (a.bexIsTempoSource) src++;
        if (prev > 0 && r.bpm > 0 && (r.bpm - prev).abs() / prev > 0.10) {
          jumps++;
        }
        prev = r.bpm;
      }
      return (jumps: jumps, frames: frames, share: src / frames);
    }

    final off = run(false);
    final on = run(true);
    // Measured: 25 jumps against 1, on 8572 frames, with the measure as the
    // source 98 % of the time BECAUSE it holds rather than hands back.
    expect(off.jumps, greaterThan(10),
        reason: 'the old arbiter jumped ${off.jumps} times — if it stops '
            'jumping, this test is measuring the wrong thing');
    expect(on.jumps, lessThanOrEqualTo(3),
        reason: 'with the hold: ${on.jumps} jumps');
    expect(on.share, greaterThan(0.9), reason: 'source share ${on.share}');
  });
}
