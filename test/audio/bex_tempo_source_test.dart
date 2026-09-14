import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:flutter_test/flutter_test.dart';

/// Session `f7101a34`, 2026-09-14, turned into an assertion.
///
/// The owner played Hold the Line — 97.5 BPM. The Dart IOI detector said 97.5
/// for four minutes. The native resonant bank said **200.0**, which is the last
/// cell of a 5 BPM lattice and where anything running away upward lands, and
/// the arbiter took it. At 200 BPM a beat is 300 ms, the floor is 334, so every
/// second swap was thrown away and what reached the screen was a 600 ms cadence
/// against a real beat of 615 ms.
///
/// The measure cannot make that mistake by construction: a period only wins if
/// it EXPLAINS the attacks, and there are no attacks at 200 BPM in this music.
AudioFeatures _frame({
  required int tMs,
  required double osf,
  required double nativeBpm,
}) =>
    AudioFeatures(
      env: 0.5,
      onset: osf,
      bands: const <double>[0.30, 0.25, 0.20, 0.10, 0.05, 0.02],
      rms: 0.25,
      peak: 0.6,
      timestamp: tMs,
      spectralCentroid: 0.4,
      nativeTempoBpm: nativeBpm,
      nativeTempoConf: 0.9,
      nativeOsf: osf,
      nativeIsBeat: false,
    );

/// 97.5 BPM of kicks, one 21 ms frame apart, with the native bank insisting on
/// 200.0 the whole way.
double _run({required bool bexTempoSrc, int seconds = 40}) {
  final a = AudioAnalyzer();
  a.applyRemoteConfig(<String, dynamic>{
    'bex_enabled': 1,
    'bex_tempo_src': bexTempoSrc ? 1 : 0,
  });
  const frameMs = 21;
  const beatUs = 615384; // 97.5 BPM
  var lastBpm = 0.0;
  var nextBeatUs = 0;
  for (var tMs = 0; tMs < seconds * 1000; tMs += frameMs) {
    final tUs = tMs * 1000;
    final isBeat = tUs >= nextBeatUs;
    if (isBeat) nextBeatUs += beatUs;
    // A kick is one loud frame; the frames between it are quiet. That shape is
    // what §4.3 confirms as an attack.
    final analyzed = a.analyze(_frame(
      tMs: tMs,
      osf: isBeat ? 0.95 : 0.05,
      nativeBpm: 200.0,
    ));
    lastBpm = analyzed.bpm;
  }
  return lastBpm;
}

void main() {
  group('bex_tempo_src — the measure decides the tempo (§6.5, OPEN 0c)', () {
    test('a 97.5 BPM stream is read as 97.5, not as the bank 200', () {
      final withMeasure = _run(bexTempoSrc: true);
      expect(withMeasure, closeTo(97.5, 97.5 * 0.01),
          reason: 'fused tempo ${withMeasure.toStringAsFixed(2)}');
    });

    test('with the flag off the old arbiter still decides — the flag IS the '
        'switch', () {
      // Not a claim that the old answer is good; a claim that the flag is the
      // only thing that changed. This is what makes the revert one switch.
      final without = _run(bexTempoSrc: false);
      expect((without - 97.5).abs() / 97.5, greaterThan(0.01),
          reason: 'without the flag the tempo was already right — then the '
              'test proves nothing about the flag');
    });
  });
}
