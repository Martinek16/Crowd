// `ms_break_strict` — the break test must need a real energy drop.
//
// Measured 2026-08-16: `break_pct` averages 0.7 in every 1.4.7 session
// (7cd2357c, f0f6aee0, c3de9c15), i.e. the classifier believed 70 % of ordinary
// music was a breakdown. The legacy predicate `rms < slowRms * 1.5` is true
// except on a big transient, so `breakSection` was effectively the resting
// state. It went unnoticed until ColorMetronome started folding the colour to
// `cm_break_stride` beats on it.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_section.dart';
import 'package:crowd/core/dsp_params.dart';

AnalyzedAudio _frame({
  required double rms,
  required double energy,
  required int barIndex,
  required int t,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: energy,
      onset: 0.0,
      bands: const [0.2, 0.2, 0.1, 0.1, 0.1, 0.1],
      rms: rms,
      peak: rms * 2,
      timestamp: t,
    ),
    normalizedEnv: energy,
    normalizedOnset: 0.0,
    normalizedRms: rms,
    bpm: 120,
    bpmConfidence: 0.85,
    beatPhase: 0.0,
    isBeat: false,
    spectralCentroid: 0.5,
    energyLevel: energy,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    gatedOnset: 0.0,
    barIndex: barIndex,
    beatClockState: BeatConfidence.locked,
  );
}

/// Plays [bars] bars of material whose RMS oscillates around [meanRms] by
/// +/-[swingFrac] — ordinary music, never a breakdown.
MusicalSection _play(
  MusicalSectionDetector d, {
  required int bars,
  required double meanRms,
  double swingFrac = 0.25,
  double energy = 0.6,
}) {
  const framesPerBar = 120; // 2 s bar at 60 Hz
  var t = 0;
  for (var i = 0; i < bars * framesPerBar; i++) {
    // A slow swing so consecutive bar boundaries do not all land on one phase.
    final swing = 1 + swingFrac * ((i % 17) / 8.0 - 1.0);
    d.onAnalyzedAudio(
      _frame(
        rms: meanRms * swing,
        energy: energy,
        barIndex: i ~/ framesPerBar,
        t: t,
      ),
      t,
    );
    t += 17;
  }
  return d.state;
}

void main() {
  tearDown(DspParams.resetAll);

  group('MusicalSectionDetector break classification', () {
    test('legacy mode calls ordinary music a breakdown', () {
      final d = MusicalSectionDetector();
      expect(_play(d, bars: 8, meanRms: 0.10), MusicalSection.breakSection);
    });

    test('strict mode leaves ordinary music steady', () {
      DspParams.applyMap({'ms_break_strict': 1.0});
      final d = MusicalSectionDetector();
      expect(_play(d, bars: 8, meanRms: 0.10), MusicalSection.steady);
    });

    test('strict mode still catches a real energy drop', () {
      DspParams.applyMap({'ms_break_strict': 1.0});
      final d = MusicalSectionDetector();
      expect(_play(d, bars: 8, meanRms: 0.10), MusicalSection.steady);
      // The long EMA still sits near 0.10; a quarter-level passage is a break.
      expect(
        _play(d, bars: 6, meanRms: 0.02, swingFrac: 0.05, energy: 0.15),
        MusicalSection.breakSection,
      );
    });

    test('strict mode recovers when the energy returns', () {
      DspParams.applyMap({'ms_break_strict': 1.0});
      final d = MusicalSectionDetector();
      _play(d, bars: 8, meanRms: 0.10);
      _play(d, bars: 6, meanRms: 0.02, swingFrac: 0.05, energy: 0.15);
      expect(_play(d, bars: 8, meanRms: 0.10), isNot(MusicalSection.breakSection));
    });

    test('near-silence is not classified as a break', () {
      DspParams.applyMap({'ms_break_strict': 1.0});
      final d = MusicalSectionDetector();
      expect(
        _play(d, bars: 8, meanRms: 0.001, swingFrac: 0.05, energy: 0.01),
        MusicalSection.steady,
      );
    });
  });
}
