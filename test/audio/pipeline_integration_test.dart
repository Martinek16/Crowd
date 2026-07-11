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

  group('AudioAnalyzer distance regime — adaptive noise floor', () {
    // Phone ~1m from the speaker: rms swings 0.003 (trough) to 0.008 (peak)
    // at 155 BPM while the NATIVE layer still reports a confident tempo.
    // With the fixed 0.015 fallback floor the SNR gate pins gatingMask to 0,
    // the detector reads permanent silence and BeatClock (which only adopts
    // IOI bpm while searching) can never lock. The adaptive floor tracks the
    // live rms minimum so the gate opens on the peaks.
    const double bpm = 155.0;
    const double fps = 30.0;
    const double beatIntervalMs = 60000.0 / bpm;
    const double frameDurationMs = 1000.0 / fps;

    List<AudioFeatures> buildDistanceFrames(int totalFrames) {
      final frames = <AudioFeatures>[];
      for (int i = 0; i < totalFrames; i++) {
        final timeMs = i * frameDurationMs;
        final phase = (timeMs % beatIntervalMs) / beatIntervalMs;
        final isNearBeat = phase < 0.08 || phase > 0.92;
        final rms = isNearBeat ? 0.008 : 0.003;
        final env = isNearBeat ? 0.10 : 0.04;
        frames.add(AudioFeatures(
          env: env,
          onset: isNearBeat ? 0.6 : 0.0,
          bands: [env, env * 0.8, env * 0.5, env * 0.3, env * 0.2, env * 0.1],
          rms: rms,
          peak: env,
          timestamp: (1000 + timeMs).toInt(),
          spectralCentroid: 0.3,
          spectralFlux: isNearBeat ? 0.4 : 0.0,
          nativeOsf: isNearBeat ? 0.8 : 0.05,
          nativeTempoBpm: bpm,
          nativeTempoConf: 0.9,
        ));
      }
      return frames;
    }

    test('quiet periodic music un-silences the detector and locks', () {
      final analyzer = AudioAnalyzer();
      // ~13s: floor settles near the 0.003 troughs, then lock has time to form.
      final frames = buildDistanceFrames(400);

      // Aggregate over the tail: the clock oscillates drifting↔searching at
      // this SNR, so single-frame assertions would be flaky. What matters for
      // the chain is that the MAJORITY of frames carry a usable lock.
      var nonSearchingTail = 0;
      var maxClarity = 0.0;
      var sawGatedOnset = false;
      for (var i = 0; i < frames.length; i++) {
        final r = analyzer.analyze(frames[i]);
        if (i >= 200 && r.beatClockState != BeatConfidence.searching) {
          nonSearchingTail++;
        }
        if (r.clarity > maxClarity) maxClarity = r.clarity;
        if (r.gatedOnset > 0.1) sawGatedOnset = true;
      }

      expect(sawGatedOnset, isTrue,
          reason: 'SNR gate must open on peaks at 1m distance');
      expect(nonSearchingTail, greaterThan(120),
          reason: 'BeatClock must hold drifting/locked for the majority of '
              'the last 200 frames, got $nonSearchingTail/200');
      expect(maxClarity, greaterThan(0.2),
          reason: 'Clarity must recover once the gate opens, '
              'got max $maxClarity');
    });

    test('true silence still reads silent', () {
      final analyzer = AudioAnalyzer();
      var maxGatedOnset = 0.0;
      var lastState = BeatConfidence.searching;
      for (int i = 0; i < 400; i++) {
        final timeMs = i * frameDurationMs;
        final r = analyzer.analyze(AudioFeatures(
          env: 0.001,
          onset: 0.0,
          bands: const [0.001, 0.001, 0.0, 0.0, 0.0, 0.0],
          rms: 0.0008,
          peak: 0.001,
          timestamp: (1000 + timeMs).toInt(),
          spectralCentroid: 0.3,
          spectralFlux: 0.0,
        ));
        if (r.gatedOnset > maxGatedOnset) maxGatedOnset = r.gatedOnset;
        lastState = r.beatClockState;
      }
      expect(maxGatedOnset, lessThan(0.05),
          reason: 'True silence must keep the SNR gate shut');
      expect(lastState, BeatConfidence.searching);
    });
  });
}
