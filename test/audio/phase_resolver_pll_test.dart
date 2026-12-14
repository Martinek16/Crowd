// test/audio/phase_resolver_pll_test.dart — issue-127: bl_pr_pll & shc_nat_lead_bias_ms.
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/phase_resolver.dart';
import 'package:crowd/audio/show_clock.dart';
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
  final ph = ((t / beatMs) + phaseOff) % 1.0;
  final kp = ((t / beatMs) - kickOff) % 1.0;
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

      // NaN must not clobber existing state.
      pr.applyRemoteConfig({'bl_pr_pll': double.nan});
      expect(pr.includePll, isTrue);

      pr.applyRemoteConfig({'bl_pr_pll': 0});
      expect(pr.includePll, isFalse);
      expect(pr.appliesTo('pll'), isFalse);
    });

    test('ShowClock with bl_pr=1 and bl_pr_pll=1 resolves 180-deg anti-phase on pll leader', () {
      final clockOff = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_phase_live': 1,
          'bl_pr': 1,
          'bl_pr_pll': 0,
          'bc_antiphase': 0,
          'bl_op_warm': 1,
        });
      final clockOn = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'bl_phase_live': 1,
          'bl_pr': 1,
          'bl_pr_pll': 1,
          'bc_antiphase': 0,
          'bl_op_warm': 1,
        });

      // Kick is at phase 0.5 relative to the PLL (exact 180-deg anti-phase).
      // Run 25 s at 120 BPM (50 beats, 20 ms frames) with only PLL live.
      for (var t = 0; t <= 25000; t += 20) {
        final a = _frame(t, bpm: 120, phaseOff: 0.0, kickOff: 0.5, pllOnly: true);
        clockOff.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
        clockOn.tickStandalone(nowMs: t, a: a, silent: false, leadMs: 40);
      }

      expect(clockOn.liveSrc, 'pll');
      expect(clockOff.phaseResolver.flips, 0);
      expect(clockOff.phaseResolver.k, 0);
      expect(clockOn.phaseResolver.flips, greaterThanOrEqualTo(1));
      expect(clockOn.phaseResolver.k, 2);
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

  group('ShowClock shc_nat_lead_bias_ms', () {
    test('default 0.0 is bit-identical and clamps [-60, 60] safely', () {
      final c = ShowClock();
      expect(c.natLeadBiasMs, 0.0);

      c.applyRemoteConfig({'shc_nat_lead_bias_ms': -999});
      expect(c.natLeadBiasMs, -60.0);

      c.applyRemoteConfig({'shc_nat_lead_bias_ms': 999});
      expect(c.natLeadBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_lead_bias_ms': double.nan});
      expect(c.natLeadBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_lead_bias_ms': double.infinity});
      expect(c.natLeadBiasMs, 60.0);

      c.applyRemoteConfig({'shc_nat_lead_bias_ms': -25.0});
      expect(c.natLeadBiasMs, -25.0);
    });

    test('applies lead bias ONLY when bpmSourceIsNative is true (standalone and basic)', () {
      final clock = ShowClock()
        ..applyRemoteConfig({
          'shc_enabled': 1,
          'shc_nat_lead_bias_ms': -25.0,
          'afl_min_lead_ms': -80.0,
        });

      // Standalone + native source -> lead shifted 40 - 25 = 15 ms.
      clock.tickStandalone(
        nowMs: 1000,
        a: _frame(1000, nativeSrc: true),
        silent: false,
        leadMs: 40.0,
      );
      expect(clock.leadMs, closeTo(15.0, 1e-6));

      // Standalone + Dart source -> lead unchanged at 40 ms.
      clock.tickStandalone(
        nowMs: 1020,
        a: _frame(1020, nativeSrc: false),
        silent: false,
        leadMs: 40.0,
      );
      expect(clock.leadMs, closeTo(40.0, 1e-6));

      // Basic + native source -> lead shifted 50 - 25 = 25 ms.
      clock.tickBasic(
        a: _frame(1040, nativeSrc: true),
        nowMs: 1040,
        inScope: true,
        pllOk: true,
        leadMs: 50.0,
        calm: false,
      );
      expect(clock.leadMs, closeTo(25.0, 1e-6));

      // Basic + Dart source -> lead unchanged at 50 ms.
      clock.tickBasic(
        a: _frame(1060, nativeSrc: false),
        nowMs: 1060,
        inScope: true,
        pllOk: true,
        leadMs: 50.0,
        calm: false,
      );
      expect(clock.leadMs, closeTo(50.0, 1e-6));

      // Clamped to [minLeadMs, maxLeadMs] even on extreme base lead.
      clock.applyRemoteConfig({'shc_nat_lead_bias_ms': 60.0});
      clock.tickStandalone(
        nowMs: 1080,
        a: _frame(1080, nativeSrc: true),
        silent: false,
        leadMs: 100.0,
      );
      expect(clock.leadMs, lessThanOrEqualTo(clock.adaptiveLead.maxLeadMs));
    });
  });
}
