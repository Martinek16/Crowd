// test/audio/phase_resolver_pll_test.dart — issue-127: bl_pr_pll & shc_nat_phase_bias_ms.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/phase_resolver.dart';
import 'package:crowd/audio/show_clock.dart';
import 'package:crowd/audio/swap_hearing_probe.dart';
import 'package:flutter_test/flutter_test.dart';

AnalyzedAudio _frame(
  int t, {
  double bpm = 120,
  double phaseOff = 0,
  double kickOff = 0,
  bool nativeSrc = true,
  bool pllOnly = false,
  double conf = 0.9,
}) {
  final beatMs = 60000.0 / bpm;
  final ph = (((t / beatMs) + phaseOff) % 1.0 + 1.0) % 1.0;
  final kp = (((t / beatMs) - kickOff) % 1.0 + 1.0) % 1.0;
  final kick = kp < 0.08;
  final beatIdx = (t / beatMs + phaseOff).floor();
  return AnalyzedAudio(
    raw: AudioFeatures(
      env: 0.5,
      onset: kick ? 1.0 : 0.05,
      bands: [
        0.1,
        pllOnly ? 0.1 : (kick ? 0.9 : 0.05),
        kick ? 0.9 : 0.05,
        kick ? 0.8 : 0.05,
        kick ? 0.7 : 0.05,
        0.05,
      ],
      rms: 0.08,
      peak: 0.2,
      timestamp: t,
      nativeIsBeat: false,
      nativeBassRaw: 0.0,
      nativePllBpm: bpm,
      nativeTempoConf: conf,
      nativeBeatPhase: ph,
    ),
    normalizedEnv: 0.5,
    normalizedOnset: kick ? 1.0 : 0.0,
    normalizedRms: 0.5,
    spectralCentroid: 0.5,
    energyLevel: 0.6,
    energyProfile: EnergyProfile.intense,
    gainFactor: 1.0,
    bpm: bpm,
    bpmConfidence: conf,
    bpmSourceIsNative: nativeSrc,
    beatPhase: ph,
    flywheelPhase: ph,
    beatClockState: BeatConfidence.locked,
    beatInBar: beatIdx % 4,
    beatsPerBar: 4,
    msToNextBeat: ((1.0 - ph) * beatMs).roundToDouble(),
    gatedOnset: kick ? 1.0 : 0.0,
    gatedOsf: pllOnly ? 0.1 : (kick ? 1.0 : 0.0),
    isBeat: kick,
  );
}

void main() {
  group('PhaseResolver bl_pr_pll', () {
    test('off by default: appliesTo(pll) is false, nb/osf unchanged', () {
      final pr = PhaseResolver();
      expect(pr.includePll, isFalse);
      expect(pr.appliesTo('nb'), isTrue);
      expect(pr.appliesTo('osf'), isTrue);
      expect(pr.appliesTo('pll'), isFalse);
      expect(pr.appliesTo('bass'), isFalse);
      expect(pr.appliesTo('b01'), isFalse);
    });

    test('bl_pr_pll=1 enables pll while keeping bass/b01 excluded and handles NaN', () {
      final pr = PhaseResolver()
        ..applyRemoteConfig({'bl_pr': 1, 'bl_pr_pll': 1});
      expect(pr.enabled, isTrue);
      expect(pr.includePll, isTrue);
      expect(pr.appliesTo('pll'), isTrue);
      expect(pr.appliesTo('bass'), isFalse);
      expect(pr.appliesTo('b01'), isFalse);

      pr.applyRemoteConfig({'bl_pr_pll': double.nan});
      expect(pr.includePll, isTrue);

      pr.applyRemoteConfig({'bl_pr_pll': 0});
      expect(pr.includePll, isFalse);
      expect(pr.appliesTo('pll'), isFalse);
    });

    test('ShowClock with bc_antiphase=1 and bl_pr_pll=1 resolves 180-deg anti-phase without double-flip after gap', () {
      final clockOff = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_phase_live': 1,
          'bl_pr': 1,
          'bl_pr_pll': 0,
          'bc_antiphase': 1,
          'bl_op_warm': 1,
        });
      final clockOn = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_phase_live': 1,
          'bl_pr': 1,
          'bl_pr_pll': 1,
          'bc_antiphase': 1,
          'bl_op_warm': 1,
        });

      // Kick is at phase 0.5 relative to the PLL (exact 180-deg anti-phase).
      for (var t = 0; t <= 20000; t += 20) {
        final a = _frame(t, bpm: 120, phaseOff: 0.0, kickOff: 0.5, pllOnly: true);
        clockOff.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
        clockOn.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
      }

      expect(clockOn.liveSrc, 'pll');
      expect(clockOff.phaseResolver.flips, 0);
      expect(clockOff.phaseResolver.k, 0);
      expect(clockOn.phaseResolver.flips, greaterThanOrEqualTo(1));
      expect(clockOn.phaseResolver.k, 2);

      // Simulate a 1.5 s silence gap that re-arms _antiphase.
      // Because PhaseResolver has sole ownership of 'pll', k stays 2 and never double-flips.
      for (var t = 21500; t <= 30000; t += 20) {
        final a = _frame(t, bpm: 120, phaseOff: 0.0, kickOff: 0.5, pllOnly: true);
        clockOn.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
      }
      expect(clockOn.phaseResolver.k, 2);

      // Mid-session disable bl_pr_pll: 1 -> 0 clears side back to 0.
      clockOn.applyRemoteConfig({'bl_pr_pll': 0});
      expect(clockOn.phaseResolver.k, 0);
      expect(clockOn.phaseResolver.includePll, isFalse);

      // Re-enable and reset(): config survives reset(), dynamic side clears.
      clockOn.applyRemoteConfig({'bl_pr_pll': 1});
      clockOn.reset();
      expect(clockOn.phaseResolver.includePll, isTrue);
      expect(clockOn.phaseResolver.k, 0);
    });

    test('bl_pr=0 with bl_pr_pll=1 stays completely inactive', () {
      final clock = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_phase_live': 1,
          'bl_pr': 0,
          'bl_pr_pll': 1,
          'bc_antiphase': 0,
        });
      for (var t = 0; t <= 15000; t += 20) {
        final a = _frame(t, bpm: 120, phaseOff: 0.0, kickOff: 0.5, pllOnly: true);
        clock.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
      }
      expect(clock.phaseResolver.flips, 0);
      expect(clock.phaseResolver.k, 0);
    });
  });

  group('ShowClock shc_nat_phase_bias_ms', () {
    test('default 0.0 clamps [-60, 60] safely and survives reset()', () {
      final c = ShowClock();
      expect(c.natPhaseBiasMs, 0.0);

      c.applyRemoteConfig({'shc_nat_phase_bias_ms': -999});
      expect(c.natPhaseBiasMs, -60.0);

      c.applyRemoteConfig({'shc_nat_phase_bias_ms': 999});
      expect(c.natPhaseBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_phase_bias_ms': double.nan});
      expect(c.natPhaseBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_phase_bias_ms': double.infinity});
      expect(c.natPhaseBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_phase_bias_ms': 30.0});
      c.reset();
      expect(c.natPhaseBiasMs, 30.0);
    });

    test('end-to-end SwapHearingProbe: +30 ms phase bias shifts native hoffr from -30 ms to ~0 ms, leaves Dart untouched', () {
      double runProbe({required double biasMs, required bool nativeSrc}) {
        final clock = ShowClock()
          ..applyRemoteConfig({
            'shc_enabled': 1,
            'bl_phase_live': 1,
            'bc_antiphase': 0,
            'bl_pr': 0,
            'shc_nat_phase_bias_ms': biasMs,
          });
        final probe = SwapHearingProbe();
        // 120 BPM = 500 ms/beat. Onsets arrive at t = 0, 500, 1000...
        // PLL grid is 30 ms LATE (phaseOff = -30 / 500 = -0.06 -> grid beats at 30, 530, 1030...).
        // So hoffr = t_onset - beatMs = -30 ms when biasMs == 0.
        const bpm = 120.0;
        const beatMs = 500.0;
        const leadMs = 40.0;
        final offsets = <double>[];
        for (var t = 0; t <= 16000; t += 10) {
          final isOnset = t % 500 == 0;
          final a = _frame(
            t,
            bpm: bpm,
            phaseOff: -30.0 / beatMs,
            kickOff: 0.0,
            nativeSrc: nativeSrc,
            pllOnly: true,
          );
          final fired = clock.tickStandalone(
            nowMs: t,
            a: a,
            silent: false,
            leadMs: leadMs,
          );
          if (fired && t >= 4000) {
            probe.noteSwap(beatMs: t + clock.leadMs, path: 'pu');
          }
          for (final h in probe.onFrame(
            nowMs: t.toDouble(),
            onset: isOnset,
            regular: isOnset,
          )) {
            if (!h.regularOffsetMs.isNaN) offsets.add(h.regularOffsetMs);
          }
        }
        offsets.sort();
        return offsets[offsets.length ~/ 2];
      }

      final natOff = runProbe(biasMs: 0.0, nativeSrc: true);
      final natOn = runProbe(biasMs: 30.0, nativeSrc: true);
      final dartOn = runProbe(biasMs: 30.0, nativeSrc: false);

      // Without bias, native grid is ~30 ms late -> hoffr ~ -30 ms.
      expect(natOff, closeTo(-30.0, 12.0));
      // With +30 ms phase bias on native source, hoffr shifts to ~0 ms.
      expect(natOn, closeTo(0.0, 12.0));
      expect(natOn - natOff, greaterThan(18.0));
      // When bpmSourceIsNative == false, bias is NOT applied -> still ~ -30 ms.
      expect(dartOn, closeTo(natOff, 5.0));
    });
  });
}
