// test/features/visualizer/pg_drifting_test.dart
//
// se_pg_drifting — the mid-beat phase guard judges a DRIFTING grid too.
//
// The pre-lock defect is the phase, not the rate. Measured on 1.6.2+61
// (03f2af9a / 1b81af0b / 2a06c6ef / b88ff1eb, 2026-09-18): the unlocked cadence
// runs at 51.6 commits/min against the locked 44.2 — not fast — while 24.9 % of
// drifting swaps land in the middle half of the beat against 2.0 % locked.
// se_uc_locked_only attacked the rate instead and produced a dead screen
// (d09df513: watchdog-only for 29 s, sgap_ms_p50 = 4500). This moves the colour
// to the next grid edge instead of removing it.
//
// These tests try to break the scope rather than confirm it. The one error that
// would repeat the previous mistake in a new form is engaging while SEARCHING,
// whose swap phase is statistically indistinguishable from uniform (29.3 % in
// the two on-grid buckets against 25 % chance, n = 75) — withholding there is
// withholding on noise. That is asserted directly, and again through the effect.
import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

final _settings = VisualizerSettings(
  palette: ColorPalette.energy,
  style: EffectStyle.basic,
);

SwapEffect _effect({required bool drifting}) => SwapEffect()
  ..applyRemoteConfig(<String, dynamic>{
    'se_pg_drifting': drifting ? 1.0 : 0.0,
    'se_phase_guard_enabled': 1.0,
    // Keep the rest of the gauntlet out of the way of what is measured.
    'cm_enabled': 0.0,
    'se_rms_gate_enabled': 0.0,
    'se_color_min_gap_enabled': 0.0,
    'se_color_anchor_downbeat': 0.0,
  });

class _Counts {
  final List<String> paths = <String>[];
  final List<String> blocks = <String>[];
  int pulses = 0;
}

/// Plays [beats] beat intervals at 100 BPM in clock state [state].
///
/// [phaseOffset] shifts the GRID (`beatPhase` and the PLL edge) against the
/// chain's schedule (`msToNextBeat`), which is the defect being measured: the
/// chain fires on its own schedule while the grid says that instant is mid-beat.
/// At 0 the two agree and nothing is ever mid-beat, so nothing is parked — a
/// perfect grid cannot exercise this guard, which is why the drifting cases
/// below pass 0.5.
_Counts _play(
  SwapEffect eff, {
  required BeatConfidence state,
  int beats = 8,
  double phaseOffset = 0.0,
}) {
  final c = _Counts();
  eff.onSwapPath = c.paths.add;
  eff.onSwapBlocked = c.blocks.add;
  eff.onBeatPulse = () => c.pulses++;

  const beatMs = 600.0; // 100 BPM
  const frameMs = 1000.0 / 60.0;
  var t = 0.0;
  var prevPhase = 0.0;
  while (t < beats * beatMs) {
    final phase = ((t % beatMs) / beatMs + phaseOffset) % 1.0;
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
  group('scope — the pure decision', () {
    test('off: only a locked grid is judged, exactly as today', () {
      for (final s in BeatConfidence.values) {
        expect(pgGuardScope(state: s, driftingEnabled: false),
            s == BeatConfidence.locked,
            reason: '$s changed with the flag off');
      }
    });

    test('on: locked and drifting are judged', () {
      expect(
          pgGuardScope(
              state: BeatConfidence.locked, driftingEnabled: true), isTrue);
      expect(
          pgGuardScope(
              state: BeatConfidence.drifting, driftingEnabled: true), isTrue);
    });

    test('SEARCHING is never judged, at any setting', () {
      // The one scope error that would repeat se_uc_locked_only's mistake:
      // searching phase is indistinguishable from uniform, so withholding
      // there withholds on noise rather than on a grid.
      for (final on in <bool>[false, true]) {
        expect(
            pgGuardScope(
                state: BeatConfidence.searching, driftingEnabled: on),
            isFalse,
            reason: 'searching was judged with driftingEnabled=$on');
      }
    });

    test('a value below the 0.5 knee does not arm it', () {
      final eff = SwapEffect()
        ..applyRemoteConfig(<String, dynamic>{'se_pg_drifting': 0.49});
      final c = _play(eff,
          state: BeatConfidence.drifting, phaseOffset: 0.5);
      expect(c.blocks.where((b) => b == 'pg'), isEmpty);
    });
  });

  group('the locked path does not move — asserted BOTH ways', () {
    // The guard is already enabled while locked, so the flag must be a no-op
    // there at 0 and at 1. Byte-identity is checked on what reached the screen.
    for (final beats in <int>[6, 10]) {
      test('locked run of $beats beats: same paths, blocks and pulses', () {
        final off = _play(_effect(drifting: false),
            state: BeatConfidence.locked, beats: beats);
        final on = _play(_effect(drifting: true),
            state: BeatConfidence.locked, beats: beats);
        expect(on.paths, off.paths);
        expect(on.blocks, off.blocks);
        expect(on.pulses, off.pulses);
      });
    }
  });

  group('drifting — the colour is moved, not removed', () {
    test('off: a drifting FIRE commits with no guard at all', () {
      final off = _play(_effect(drifting: false),
          state: BeatConfidence.drifting, phaseOffset: 0.5);
      expect(off.paths, isNotEmpty,
          reason: 'nothing to guard — the drifting regime changed upstream');
      expect(off.blocks.where((b) => b == 'pg'), isEmpty,
          reason: 'the guard must be locked-only with the flag off');
    });

    test('on: mid-beat FIREs are parked, and the parks are logged', () {
      final on = _play(_effect(drifting: true),
          state: BeatConfidence.drifting, phaseOffset: 0.5);
      expect(on.blocks.where((b) => b == 'pg'), isNotEmpty,
          reason: 'the guard never engaged while drifting');
    });

    test('the colour is NOT lost: parked swaps still reach the screen', () {
      // The whole point against se_uc_locked_only. A park commits at the grid
      // edge or at the bounded expiry; it never becomes a pulse and vanishes.
      final on = _play(_effect(drifting: true),
          state: BeatConfidence.drifting, beats: 12, phaseOffset: 0.5);
      expect(on.paths, isNotEmpty,
          reason: 'drifting went silent — this is the previous failure again');
    });

    test('searching is untouched with the flag on', () {
      final off = _play(_effect(drifting: false),
          state: BeatConfidence.searching, phaseOffset: 0.5);
      final on = _play(_effect(drifting: true),
          state: BeatConfidence.searching, phaseOffset: 0.5);
      expect(on.paths, off.paths);
      expect(on.blocks, off.blocks);
    });
  });

  group('expiry runs from the FIRST park', () {
    test('a re-arm while drifting does not push the expiry out', () {
      // A mid-beat run re-arms the branch on every FIRE. If each re-arm reset
      // the clock, the never-freeze expiry would never be reached for as long
      // as the run lasted. Measured as: the run still commits colour.
      final on = _play(_effect(drifting: true),
          state: BeatConfidence.drifting, beats: 16, phaseOffset: 0.5);
      expect(on.paths, isNotEmpty,
          reason: 'a re-arming run starved the expiry');
    });
  });
}
