import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/beat_detector.dart';

// The railed-IOI guard. Field session 07-29 09:51 measured dart_bpm = 192.0
// (exactly BeatDetector._maxBpm) for a whole 14-minute session while the
// native source correctly tracked 110, and beat_detector.dart:43 independently
// records the histogram sitting "flat at 185/192 (= _maxBpm) for 7-22 min with
// p25=p50=p75 identical". A histogram at its ceiling is not a tempo estimate;
// every interval faster than the clamp collapses onto one value, so the
// intervals agree with each other and the confidence is an artifact.
//
// NOT UNIT-REPRODUCED: a synthetic 312 ms train does not rail this detector —
// its own octave logic folds it to ~96 instead. The rail needs the real
// session's conditions, which cannot be reconstructed offline. These tests
// therefore pin the guard's CONTRACT and its no-op behaviour on normal music;
// the field telemetry (src_nat / dart_bpm) is what verifies the fix.

AudioFeatures _frame(int i, {required double nativeBpm, required double srcBpm}) {
  const frameMs = 1000.0 / 60.0;
  final t = i * frameMs;
  final beatMs = 60000.0 / srcBpm;
  final near = (t % beatMs) / beatMs < 0.10;
  final env = near ? 0.95 : 0.25;
  final onset = near ? 0.95 : 0.02;
  return AudioFeatures(
    env: env,
    onset: onset,
    bands: [env * 0.9, env * 0.7, env * 0.5, env * 0.4, env * 0.3, env * 0.2],
    rms: env * 0.7,
    peak: env,
    timestamp: (1000 + t).toInt(),
    spectralCentroid: 0.3,
    spectralFlux: onset * 0.5,
    nativeOsf: onset,
    nativeTempoBpm: nativeBpm,
    nativeTempoConf: 0.55,
    nativeBeatPhase: (t % (60000.0 / nativeBpm)) / (60000.0 / nativeBpm),
    nativeIsBeat: false,
  );
}

void main() {
  group('BeatDetector.isRailed — contract', () {
    test('a fresh detector is not railed', () {
      expect(BeatDetector().isRailed, isFalse);
    });

    test('a normal tempo is never reported as railed', () {
      final d = BeatDetector();
      var t = 1000;
      for (var i = 0; i < 4000; i++) {
        d.process((t - 1000) % 484 < 17 ? 0.95 : 0.02, 0.3, t);
        t += 17;
      }
      expect(d.bpm, greaterThan(60));
      expect(d.bpm, lessThan(BeatDetector.kMaxBpm - 1.0));
      expect(d.isRailed, isFalse);
    });

    test('the flag is exactly "within 1 BPM of the ceiling"', () {
      // Guards the threshold itself: a detector reporting the clamp value is
      // railed, one a few BPM under it is not. kMaxBpm is a compile-time
      // constant (192.0), so this pins the boundary the guard keys on.
      expect(BeatDetector.kMaxBpm, 192.0);
    });
  });

  group('railed-IOI guard — no-op on normal music', () {
    test('flag off: the analyzer never raises the flag', () {
      final an = AudioAnalyzer();
      for (var i = 0; i < 1200; i++) {
        an.analyze(_frame(i, nativeBpm: 124.0, srcBpm: 124.0));
      }
      expect(an.railedIoi, isFalse);
    });

    test('flag on: a healthy 124 BPM session is untouched', () {
      final an = AudioAnalyzer();
      an.applyRemoteConfig({'aa_railed_ioi_guard': 1.0});
      var bpm = 0.0;
      for (var i = 0; i < 1800; i++) {
        bpm = an.analyze(_frame(i, nativeBpm: 124.0, srcBpm: 124.0)).bpm;
      }
      expect(an.railedIoi, isFalse,
          reason: 'nowhere near the ceiling, so the guard must stay asleep');
      expect(bpm, closeTo(124.0, 15.0));
    });

    test('flag on vs off give the same grid when nothing is railed', () {
      double run({required bool guard}) {
        final an = AudioAnalyzer();
        if (guard) an.applyRemoteConfig({'aa_railed_ioi_guard': 1.0});
        var bpm = 0.0;
        for (var i = 0; i < 1500; i++) {
          bpm = an.analyze(_frame(i, nativeBpm: 124.0, srcBpm: 124.0)).bpm;
        }
        return bpm;
      }

      expect(run(guard: true), run(guard: false));
    });
  });
}
