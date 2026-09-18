// test/features/visualizer/uc_locked_only_test.dart
//
// se_uc_locked_only — the chain's COLOUR waits for the lock the metronome
// already waits for.
//
// Two gates in visualizer_effects.dart answer different questions with one
// variable name. UnifiedBeatChain gets `locked: state != searching`, which
// inside the chain means "not the textural path's frame" — a routing boundary.
// ColorMetronome gets `state == locked`, a question about trust. Drifting sits
// between them, and there the chain fires on every due beat while the
// metronome, the phase guard, the colour fold and the downbeat anchor are all
// off.
//
// Measured on 1.6.2+61, 2026-09-18 (03f2af9a / 1b81af0b / 2a06c6ef / b88ff1eb):
// the pre-lock window is mostly DRIFTING (median 3.9 s vs 1.3 s searching), and
// there `uc` is 79.3 % of commits at 51.6/min — ABOVE the locked 44.2/min —
// with cv 0.618 vs 0.210 and 24.9 % of swaps mid-beat vs 2.0 %.
//
// These tests try to break the gate rather than confirm it: the default must be
// byte-identical to today in EVERY state, an explicit 0 must be the same as
// never setting it, the flag must not touch the locked path, and when it does
// withhold a colour it must land in the brightness-pulse branch that already
// exists rather than in a new one — a FIRE that produced neither a swap nor a
// pulse would be a freeze, which is what the watchdog exists to prevent.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

SwapEffect _effect({required bool lockedOnly}) => SwapEffect()
  ..applyRemoteConfig(<String, dynamic>{
    'se_uc_locked_only': lockedOnly ? 1.0 : 0.0,
    // Keep the rest of the gauntlet out of the way of what is measured: the
    // metronome must stay inactive so the chain path is the one under test,
    // and the dampers that are locked-only anyway must not confuse the
    // locked-state comparison.
    'cm_enabled': 0.0,
    'se_rms_gate_enabled': 0.0,
    'se_color_min_gap_enabled': 0.0,
    'se_color_anchor_downbeat': 0.0,
    'se_phase_guard_enabled': 0.0,
  });

class _Counts {
  int swaps = 0;
  int pulses = 0;
  final List<String> paths = <String>[];
}

/// Plays [beats] beat intervals at 100 BPM with the PLL ticking on the grid and
/// the clock reporting [state] throughout. Returns what reached the screen.
///
/// The watchdog is the one producer that can fire without the chain, so the run
/// is kept under its 4.5 s hold and its `wd` commits are reported separately
/// via the path tags rather than silently counted as chain colour.
_Counts _play(
  SwapEffect eff, {
  required BeatConfidence state,
  int beats = 6,
}) {
  final c = _Counts();
  eff.onSwapPath = (p) {
    c.swaps++;
    c.paths.add(p);
  };
  eff.onBeatPulse = () => c.pulses++;

  const beatMs = 600.0; // 100 BPM
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var prevPhase = 0.0;
  while (t < beats * beatMs) {
    final phase = (t % beatMs) / beatMs;
    final onGrid = phase < prevPhase;
    prevPhase = phase;
    final onset = onGrid ? 0.9 : 0.0;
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
        beatClockState: state,
        clarity: 0.9,
        gridTrust: 0.9,
      ),
      t.round(),
      _settings,
    );
    t += frameMs;
  }
  return c;
}

void main() {
  group('se_uc_locked_only — the default cannot change anything', () {
    test('flag absent: every state allows the colour, as today', () {
      final eff = SwapEffect();
      for (final s in BeatConfidence.values) {
        expect(eff.ucColourAllowed(s), isTrue,
            reason: '$s was gated with the flag never set');
      }
    });

    test('an explicit 0 is the same as never setting it', () {
      final eff = _effect(lockedOnly: false);
      for (final s in BeatConfidence.values) {
        expect(eff.ucColourAllowed(s), isTrue, reason: '$s gated at 0');
      }
    });

    test('a value below the 0.5 enable knee does not arm it', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_uc_locked_only': 0.49});
      expect(eff.ucColourAllowed(BeatConfidence.drifting), isTrue);
    });

    test('the flag is reversible — 1 then 0 restores today', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_uc_locked_only': 1.0});
      expect(eff.ucColourAllowed(BeatConfidence.drifting), isFalse);
      eff.applyRemoteConfig(<String, dynamic>{'se_uc_locked_only': 0.0});
      expect(eff.ucColourAllowed(BeatConfidence.drifting), isTrue,
          reason: 'the revert line in the migration must actually revert');
    });
  });

  group('se_uc_locked_only — on, it gates only the unlocked states', () {
    test('locked still commits colour', () {
      final eff = _effect(lockedOnly: true);
      expect(eff.ucColourAllowed(BeatConfidence.locked), isTrue);
    });

    test('drifting and searching do not', () {
      final eff = _effect(lockedOnly: true);
      expect(eff.ucColourAllowed(BeatConfidence.drifting), isFalse);
      expect(eff.ucColourAllowed(BeatConfidence.searching), isFalse);
    });
  });

  group('the locked path is byte-identical with the flag off', () {
    // The whole cut is worthless if it moves the section the owner accepts.
    for (final beats in <int>[4, 6]) {
      test('locked run of $beats beats: same swaps, same paths, same pulses',
          () {
        final off = _play(_effect(lockedOnly: false),
            state: BeatConfidence.locked, beats: beats);
        final on = _play(_effect(lockedOnly: true),
            state: BeatConfidence.locked, beats: beats);
        expect(on.swaps, off.swaps, reason: 'colour count moved while locked');
        expect(on.paths, off.paths, reason: 'a commit changed producer');
        expect(on.pulses, off.pulses, reason: 'brightness moved while locked');
      });
    }

    test('drifting with the flag OFF is also unchanged from today', () {
      // Guards the short circuit itself: `!_ucLockedOnly` must be evaluated
      // before the state test, so a null column cannot reach the new branch.
      final plain = _play(SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{
          'cm_enabled': 0.0,
          'se_rms_gate_enabled': 0.0,
          'se_color_min_gap_enabled': 0.0,
          'se_color_anchor_downbeat': 0.0,
          'se_phase_guard_enabled': 0.0,
        }), state: BeatConfidence.drifting);
      final explicitOff =
          _play(_effect(lockedOnly: false), state: BeatConfidence.drifting);
      expect(explicitOff.swaps, plain.swaps);
      expect(explicitOff.paths, plain.paths);
    });
  });

  group('a withheld colour lands in the existing pulse branch', () {
    test('drifting: chain colour stops, brightness does not', () {
      final off = _play(_effect(lockedOnly: false),
          state: BeatConfidence.drifting);
      final on =
          _play(_effect(lockedOnly: true), state: BeatConfidence.drifting);

      // The premise: with the flag off the chain really is committing colour
      // while drifting. If this ever stops being true the rest of the group
      // proves nothing.
      expect(off.paths.where((p) => p == 'uc' || p == 'ucm').length,
          greaterThan(0),
          reason: 'nothing to gate — the drifting regime changed upstream');

      expect(on.paths.where((p) => p == 'uc' || p == 'ucm'), isEmpty,
          reason: 'a chain colour still committed while drifting');
      expect(on.pulses, greaterThan(off.pulses),
          reason: 'the withheld colours did not become pulses — a FIRE that '
              'produces neither is a freeze, not a hold');
    });

    test('no new producer appears: only wd may remain', () {
      // The cut must not invent a path. Anything the run still commits has to
      // be the never-freeze watchdog, which is deliberately untouched here.
      final on =
          _play(_effect(lockedOnly: true), state: BeatConfidence.drifting);
      for (final p in on.paths) {
        expect(p, 'wd', reason: 'unexpected producer "$p" after the gate');
      }
    });

    test('searching is gated the same way', () {
      final on =
          _play(_effect(lockedOnly: true), state: BeatConfidence.searching);
      expect(on.paths.where((p) => p == 'uc' || p == 'ucm'), isEmpty);
    });
  });
}
