import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/core/dsp_params.dart';

/// One synthetic 120 BPM kick frame (30 fps grid) with native tempo fields.
AudioFeatures _frame(
  int i, {
  required double nativeConf,
  double nativeBpm = 190.0,
  bool? stale,
}) {
  const beatIntervalMs = 500.0;
  const frameDurationMs = 1000.0 / 30.0;
  final timeMs = i * frameDurationMs;
  final phase = (timeMs % beatIntervalMs) / beatIntervalMs;
  final sineVal = sin(phase * 2 * pi);
  final isNearBeat = phase < 0.05 || phase > 0.95;
  final env = isNearBeat ? 0.9 : (sineVal * 0.5 + 0.3).clamp(0.0, 0.8);
  final onset = isNearBeat ? 0.95 : 0.0;
  return AudioFeatures(
    env: env,
    onset: onset,
    bands: [env * 0.9, env * 0.7, env * 0.5, env * 0.4, env * 0.3, env * 0.2],
    rms: env * 0.7,
    peak: env,
    timestamp: (1000 + timeMs).toInt(),
    spectralCentroid: 0.3,
    spectralFlux: onset * 0.5,
    nativeTempoBpm: nativeBpm,
    nativeTempoConf: nativeConf,
    nativeTempoStale: stale,
  );
}

/// Drives the analyzer onto the native BPM source (conf 0.5 warm-up), then
/// runs [limboFrames] limbo frames (conf 0.10, frozen BPM) carrying [stale].
/// Returns whether the arbiter is still on the native source at the end.
bool _stillNativeAfterLimbo({required bool? stale, int limboFrames = 450}) {
  final analyzer = AudioAnalyzer();
  var i = 0;
  for (; i < 200; i++) {
    analyzer.analyze(_frame(i, nativeConf: 0.5, stale: stale == null ? null : false));
  }
  expect(analyzer.bpmSourceIsNative, isTrue,
      reason: 'warm-up must put the arbiter on the native source');
  for (final end = i + limboFrames; i < end; i++) {
    analyzer.analyze(_frame(i, nativeConf: 0.10, stale: stale));
  }
  return analyzer.bpmSourceIsNative;
}

void main() {
  group('AudioFeatures.nativeTempoStale parsing', () {
    final base = {
      'env': 0.5, 'onset': 0.2, 'rms': 0.3, 'peak': 0.6, 't': 1234,
      'bands': [0.1, 0.2, 0.3, 0.1, 0.1, 0.1],
    };
    test('absent key → null (old builds / dark launch)', () {
      expect(AudioFeatures.fromMap(base).nativeTempoStale, isNull);
    });
    test('explicit null → null, true/false pass through', () {
      expect(
          AudioFeatures.fromMap({...base, 'nativeTempoStale': null})
              .nativeTempoStale,
          isNull);
      expect(
          AudioFeatures.fromMap({...base, 'nativeTempoStale': true})
              .nativeTempoStale,
          isTrue);
      expect(
          AudioFeatures.fromMap({...base, 'nativeTempoStale': false})
              .nativeTempoStale,
          isFalse);
    });
  });

  group('DspParams native_stale_* registration', () {
    test('keys registered with dark defaults and reach the native subset', () {
      expect(DspParams.byKey('native_stale_enabled')?.defaultValue, 0);
      expect(DspParams.byKey('native_reblend_conf')?.defaultValue, 0.30);
      final native = DspParams.nativeConfigMap();
      expect(native.containsKey('native_stale_enabled'), isTrue);
      expect(native.containsKey('native_reblend_conf'), isTrue);
    });
  });

  group('BPM source arbiter consumes the native staleness bit', () {
    test('bit=false (native says FRESH): limbo escape must NOT fire', () {
      // The local heuristic would call this stale (conf 0.10 < 0.3, frozen
      // BPM for 15 s) — the published ground truth overrides it.
      expect(_stillNativeAfterLimbo(stale: false), isTrue);
    });

    test('bit=true (native says STALE): arbiter demotes the source', () {
      expect(_stillNativeAfterLimbo(stale: true), isFalse);
    });

    test('bit absent (old build): local heuristic still escapes', () {
      expect(_stillNativeAfterLimbo(stale: null), isFalse);
    });
  });
}
