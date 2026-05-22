import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';

void main() {
  group('AudioAnalyzer pipeline integration — 120 BPM synthetic signal', () {
    // 120 BPM = 500ms beat interval. At 30fps (33.3ms/frame) that's 15 frames/beat.
    // Over 300 frames (10 seconds) there are exactly 20 beats expected.
    // We allow a generous window (12–22) to account for pipeline warm-up and
    // phase-lock latency in the first 2–3 beats.

    const double bpm = 120.0;
    const double fps = 30.0;
    const int totalFrames = 300;
    const double beatIntervalMs = 60000.0 / bpm; // 500ms
    const double frameDurationMs = 1000.0 / fps;  // 33.3ms

    // Simulate AudioFeatures at 120 BPM with clean kick-like onsets.
    // onset=1.0 spikes for 2 frames around the beat boundary; env trails behind.
    List<AudioFeatures> buildFrames() {
      final frames = <AudioFeatures>[];
      for (int i = 0; i < totalFrames; i++) {
        final timeMs = i * frameDurationMs;
        final phase = (timeMs % beatIntervalMs) / beatIntervalMs;
        final sineVal = sin(phase * 2 * pi);

        // Sharp kick onset: spike env and onset within 3 frames of beat boundary
        final isNearBeat = phase < 0.05 || phase > 0.95;
        final env = isNearBeat ? 0.9 : (sineVal * 0.5 + 0.3).clamp(0.0, 0.8);
        final onset = isNearBeat ? 0.95 : 0.0;
        final rms = env * 0.7;

        frames.add(AudioFeatures(
          env: env,
          onset: onset,
          bands: [env * 0.9, env * 0.7, env * 0.5, env * 0.4, env * 0.3, env * 0.2],
          rms: rms,
          peak: env,
          timestamp: (1000 + timeMs).toInt(),
          spectralCentroid: 0.3,
          spectralFlux: onset * 0.5,
        ));
      }
      return frames;
    }

    test('isBeat fires 12–22 times over 300 frames at 120 BPM', () {
      final analyzer = AudioAnalyzer();
      final frames = buildFrames();

      int beatCount = 0;
      for (final frame in frames) {
        final result = analyzer.analyze(frame);
        if (result.isBeat) beatCount++;
      }

      // After warm-up the pipeline should fire close to 20 beats (20 expected).
      // Lower bound 12 accounts for lock-on latency; upper bound 22 for phase jitter.
      expect(
        beatCount,
        inInclusiveRange(12, 22),
        reason: 'Expected 12–22 isBeat events over 300 frames at 120 BPM, got $beatCount',
      );
    });

    test('BPM converges to 115–125 within 300 frames', () {
      final analyzer = AudioAnalyzer();
      final frames = buildFrames();

      double finalBpm = 0;
      for (final frame in frames) {
        final result = analyzer.analyze(frame);
        finalBpm = result.bpm;
      }

      expect(
        finalBpm,
        inInclusiveRange(115.0, 125.0),
        reason: 'Expected BPM near 120, got $finalBpm',
      );
    });

    test('BPM confidence exceeds 0.40 by end of sequence', () {
      final analyzer = AudioAnalyzer();
      final frames = buildFrames();

      double finalConf = 0;
      for (final frame in frames) {
        final result = analyzer.analyze(frame);
        finalConf = result.bpmConfidence;
      }

      expect(
        finalConf,
        greaterThan(0.40),
        reason: 'Expected bpmConfidence > 0.40, got $finalConf',
      );
    });
  });
}
