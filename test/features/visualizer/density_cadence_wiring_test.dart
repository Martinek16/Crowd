// Wiring for se_density_cadence: the stride measured by OnsetDensityCadence
// must actually reach the colour decision inside SwapEffect.
//
// Owner report 2026-08-15 (Für Elise remix): the solo-piano intro changed
// colour on every beat and read as flicker. Session cbaf02cf measured 2.9–6.4
// gated onsets per beat there against 0.4–1.6 in the drum sections.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

SwapEffect _effect({required bool density}) {
  return SwapEffect()
    ..applyRemoteConfig({
      'se_live_onset_real': 1.0,
      'se_sustained_grace': 3.0,
      'se_weak_grace_beats': 6.0,
      // Keep the rest of the gauntlet out of the way of what is measured.
      'se_rms_gate_enabled': 0.0,
      'se_color_min_gap_enabled': 0.0,
      'se_color_anchor_downbeat': 0.0,
      'se_density_cadence': density ? 1.0 : 0.0,
      'se_density_dwell_ms': 1000.0,
    });
}

/// Plays [beats] beat intervals at 100 BPM with [onsetsPerBeat] onsets spread
/// evenly and the PLL ticking on the grid. Returns the colour swap count.
int _play(
  SwapEffect eff, {
  required int beats,
  required double onsetsPerBeat,
}) {
  var swaps = 0;
  eff.onSwapPath = (_) => swaps++;
  const beatMs = 600.0; // 100 BPM
  const frameMs = 1000.0 / 60.0;
  final onsetGap = beatMs / onsetsPerBeat;
  var nextOnset = onsetGap;
  var t = 0.0;
  var prevPhase = 0.0;
  var onsetHigh = false;
  while (t < beats * beatMs) {
    final phase = (t % beatMs) / beatMs;
    final onGrid = phase < prevPhase;
    prevPhase = phase;
    if (t >= nextOnset) {
      onsetHigh = true;
      nextOnset += onsetGap;
    } else {
      onsetHigh = false;
    }
    final onset = onsetHigh ? 0.9 : 0.0;
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.6,
          onset: onset,
          bands: const [0.4, 0.3, 0.2, 0.1, 0.1, 0.1],
          rms: 0.08,
          peak: 0.3,
          timestamp: t.round(),
        ),
        normalizedEnv: 0.6,
        normalizedOnset: onset,
        normalizedRms: 0.5,
        bpm: 100,
        bpmConfidence: 0.85,
        beatPhase: phase,
        isBeat: onGrid,
        spectralCentroid: 0.5,
        energyLevel: 0.6,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        gatedOnset: onset,
        msToNextBeat: beatMs - (t % beatMs),
        beatClockState: BeatConfidence.locked,
        clarity: 0.9,
        gridTrust: 0.9,
      ),
      t.round(),
      _settings,
    );
    t += frameMs;
  }
  return swaps;
}

void main() {
  group('density-driven colour cadence reaches the swap decision', () {
    test('dense piano material: the cadence widens', () {
      final off = _play(_effect(density: false), beats: 60, onsetsPerBeat: 5);
      final on = _play(_effect(density: true), beats: 60, onsetsPerBeat: 5);
      expect(off, greaterThan(40), reason: 'legacy: about one swap per beat');
      expect(on, lessThan(off * 0.6));
    });

    test('sparse backbeat material is untouched', () {
      final off = _play(_effect(density: false), beats: 60, onsetsPerBeat: 1);
      final on = _play(_effect(density: true), beats: 60, onsetsPerBeat: 1);
      expect(on, closeTo(off, 3));
    });
  });
}
