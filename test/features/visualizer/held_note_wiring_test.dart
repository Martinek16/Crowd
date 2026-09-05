// test/features/visualizer/held_note_wiring_test.dart
//
// The held-note guard lives in UnifiedBeatChain and is covered by
// test/audio/sustained_tone_test.dart. This file covers the WIRING, which is
// where it was broken: SwapEffect fed the chain `a.isBeat` as `liveOnset`, and
// `a.isBeat` is a native-PLL / flywheel tick gated on tempo confidence or
// clarity. Both stay high through a long held note, so the tick kept arriving
// on the grid, kept refreshing the guard's onset clock, and the colour kept
// changing mid-tone — exactly the owner report, with the guard enabled.
//
// The held note here is loud (rms/clarity high) with an on-grid PLL tick and
// NO spectral onset anywhere: gatedOnset stays 0.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

SwapEffect _effect({required bool liveOnsetReal}) {
  return SwapEffect()
    ..applyRemoteConfig({
      // Fleet 1.4.7 values for the guard itself.
      'se_sustained_grace': 3.0,
      'se_weak_grace_beats': 3.0,
      'se_wd_respect_hold': 1.0,
      'se_onset_refresh_frac': 0.2,
      // Keep the rest of the gauntlet out of the way of what is measured.
      'se_rms_gate_enabled': 0.0,
      'se_color_min_gap_enabled': 0.0,
      'se_color_anchor_downbeat': 0.0,
      'se_live_onset_real': liveOnsetReal ? 1.0 : 0.0,
    });
}

/// Plays [beats] beat intervals of LOUD audio at [bpm] and returns how many
/// colour swaps the effect committed. [onsets] false = held note.
int _play(
  SwapEffect eff, {
  required int beats,
  required bool onsets,
  double bpm = 120,
}) {
  var swaps = 0;
  eff.onSwapPath = (_) => swaps++;
  final beatMs = 60000.0 / bpm;
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var prevPhase = 0.0;
  while (t < beats * beatMs) {
    final phase = (t % beatMs) / beatMs;
    final onGrid = phase < prevPhase;
    prevPhase = phase;
    eff.onAnalyzedAudio(
      AnalyzedAudio(
        raw: AudioFeatures(
          env: 0.6,
          onset: onsets && onGrid ? 0.9 : 0.0,
          bands: const [0.4, 0.3, 0.2, 0.1, 0.1, 0.1],
          rms: 0.08,
          peak: 0.3,
          timestamp: t.round(),
        ),
        normalizedEnv: 0.6,
        normalizedOnset: onsets && onGrid ? 0.9 : 0.0,
        normalizedRms: 0.5,
        bpm: bpm,
        bpmConfidence: 0.85,
        beatPhase: phase,
        // The PLL keeps ticking on the grid through the held note — the trap.
        isBeat: onGrid,
        spectralCentroid: 0.5,
        energyLevel: 0.6,
        energyProfile: EnergyProfile.intense,
        gainFactor: 1.0,
        gatedOnset: onsets && onGrid ? 0.9 : 0.0,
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
  group('held note reaches the chain as a held note', () {
    test('LEGACY WIRING: the grid tick masks the held note, colour keeps moving',
        () {
      final swaps = _play(_effect(liveOnsetReal: false),
          beats: 24, onsets: false);
      expect(swaps, greaterThan(10),
          reason: 'documents the leak: a.isBeat kept the onset clock alive');
    });

    test('real-onset wiring: the same held note holds the colour', () {
      final swaps =
          _play(_effect(liveOnsetReal: true), beats: 24, onsets: false);
      expect(swaps, lessThan(10));
    });

    test('real music is untouched — onsets on the grid keep swapping', () {
      final swaps =
          _play(_effect(liveOnsetReal: true), beats: 24, onsets: true);
      expect(swaps, greaterThan(10));
    });
  });
}
