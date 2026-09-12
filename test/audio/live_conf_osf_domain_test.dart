// test/audio/live_conf_osf_domain_test.dart
//
// Two observational fields added 2026-09-12 (plan step 1), plus the pure
// helper that consumes the second one:
//
//   * AnalyzedAudio.liveConf — the RAW tempo-estimator confidence, kept apart
//     from the state-fused `bpmConfidence`. Every threshold placed on
//     `bpmConfidence` between 0.20 and 0.55 only asks "is the clock not
//     searching?"; consumers that want the real measurement need this field.
//   * AnalyzedAudio.gatedOsf — the gated onset in the SAME domain
//     `onsetThreshold` is learned in, so the two can legitimately be compared.
//
// Pure-logic tests: no music, no device (CLAUDE.md rule 8). The analyzer is
// driven with synthetic frames whose timestamps are monotonic, so no wall clock
// is involved.

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

/// One synthetic native frame. [osf] drives both the onset detector and the
/// beat clock; [nativeConf] is the native PLL's own tempo confidence, which is
/// what the arbiter hands to `liveConf` once the native source wins.
AudioFeatures frame({
  required int tMs,
  double osf = 0.0,
  double rms = 0.30,
  double? nativeBpm,
  double? nativeConf,
  double? nativePhase,
  bool nativeBeat = false,
}) {
  return AudioFeatures(
    env: 0.5,
    onset: osf,
    bands: [0.5, 0.4, 0.3, 0.2, 0.1, 0.1],
    rms: rms,
    peak: rms * 2,
    timestamp: tMs,
    spectralCentroid: 0.5,
    spectralFlux: osf,
    nativeTempoBpm: nativeBpm,
    nativeTempoConf: nativeConf,
    nativeBeatPhase: nativePhase,
    nativeIsBeat: nativeBeat,
    nativeOsf: osf,
  );
}

void main() {
  group('AnalyzedAudio.liveConf', () {
    test('stays low while the flywheel state lifts bpmConfidence', () {
      // 120 BPM kicks for 30 s at a deliberately WEAK native confidence. The
      // beat clock should reach locked/drifting (so bpmConfidence is fused up
      // to 0.55/0.85) while the estimator itself never claims more than 0.14.
      final a = AudioAnalyzer();
      const weakConf = 0.14;
      const beatMs = 500;
      AnalyzedAudio? last;
      for (int t = 0; t < 30000; t += 20) {
        final intoBeat = t % beatMs;
        final onBeat = intoBeat < 20;
        last = a.analyze(frame(
          tMs: t,
          osf: onBeat ? 0.95 : 0.05,
          nativeBpm: 120,
          nativeConf: weakConf,
          nativePhase: intoBeat / beatMs,
          nativeBeat: onBeat,
        ));
      }
      final r = last!;
      // The fused field is the state machine talking, not a measurement.
      expect(r.bpmConfidence, greaterThanOrEqualTo(0.55));
      // The raw estimator never rose anywhere near it.
      expect(r.liveConf, lessThan(0.30));
      expect(r.liveConf, greaterThan(0.0));
      // This is the whole point: the two must be able to disagree.
      expect(r.bpmConfidence, greaterThan(r.liveConf));
    });

    test('is zero before any tempo evidence exists', () {
      final a = AudioAnalyzer();
      final r = a.analyze(frame(tMs: 0, osf: 0.0, rms: 0.0));
      expect(r.liveConf, 0.0);
    });
  });

  group('AnalyzedAudio.gatedOsf', () {
    test('carries the native OSF, not the AutoGain-normalized onset', () {
      // Feed a frame whose native OSF is present. gatedOsf must track it (times
      // the noise-floor mask), while gatedOnset is the AutoGain path — the two
      // are different numbers, which is exactly why comparing gatedOnset
      // against onsetThreshold was wrong.
      final a = AudioAnalyzer();
      AnalyzedAudio? last;
      for (int t = 0; t < 4000; t += 25) {
        last = a.analyze(frame(tMs: t, osf: t % 500 < 25 ? 0.9 : 0.1));
      }
      // Loud frame with a strong native OSF.
      final r = a.analyze(frame(tMs: 4000, osf: 0.9));
      expect(r.gatedOsf, greaterThan(0.5),
          reason: 'gate is fully open at rms 0.30, so OSF passes through');
      expect((r.gatedOsf - 0.9).abs(), lessThan(0.15));
      // The legacy field is a different signal; assert only that the two are
      // not silently the same number.
      expect((r.gatedOsf - r.gatedOnset).abs(), greaterThan(0.05));
      expect(last, isNotNull);
    });

    test('is suppressed together with the onset when the gate shuts', () {
      final a = AudioAnalyzer();
      // Near-silence: rms far below the tracked floor, so the mask closes.
      AnalyzedAudio? r;
      for (int t = 0; t < 2000; t += 25) {
        r = a.analyze(frame(tMs: t, osf: 0.9, rms: 0.0005));
      }
      expect(r!.gatingMask, lessThan(0.5));
      expect(r.gatedOsf, lessThan(0.9));
    });
  });

  group('onsetConfirmedFor', () {
    // The threshold is a median of gated OSF; gatedOnset lives on the AutoGain
    // scale. These are the numbers a real quiet-room frame produces.
    const threshold = 0.42;

    test('legacy path compares the AutoGain onset (flag off)', () {
      // OSF clears the bar, the AutoGain onset does not → legacy says "no".
      expect(
        onsetConfirmedFor(
          gatedOsf: 0.60,
          gatedOnset: 0.20,
          threshold: threshold,
          domainFix: false,
        ),
        isFalse,
      );
      // And the mirror case: AutoGain onset clears it while the OSF does not →
      // legacy says "yes" on evidence the detector itself rejected.
      expect(
        onsetConfirmedFor(
          gatedOsf: 0.10,
          gatedOnset: 0.80,
          threshold: threshold,
          domainFix: false,
        ),
        isTrue,
      );
    });

    test('fixed path compares in the threshold own domain', () {
      expect(
        onsetConfirmedFor(
          gatedOsf: 0.60,
          gatedOnset: 0.20,
          threshold: threshold,
          domainFix: true,
        ),
        isTrue,
      );
      expect(
        onsetConfirmedFor(
          gatedOsf: 0.10,
          gatedOnset: 0.80,
          threshold: threshold,
          domainFix: true,
        ),
        isFalse,
      );
    });

    test('exact equality counts as confirmed in both modes', () {
      for (final fix in [false, true]) {
        expect(
          onsetConfirmedFor(
            gatedOsf: threshold,
            gatedOnset: threshold,
            threshold: threshold,
            domainFix: fix,
          ),
          isTrue,
        );
      }
    });

    test('a zero threshold confirms everything — including a zeroed frame', () {
      // Regression guard for the noise-gate bug fixed the same day: a rebuilt
      // AnalyzedAudio that dropped onsetThreshold defaulted it to 0.0, which
      // made "0 >= 0" report a confirmed onset on a silent frame. Nothing in
      // the helper can prevent that; the test documents the trap so the
      // passthrough in _applyNoiseGate is not "simplified" away again.
      expect(
        onsetConfirmedFor(
          gatedOsf: 0.0,
          gatedOnset: 0.0,
          threshold: 0.0,
          domainFix: true,
        ),
        isTrue,
      );
    });
  });

  group('field plumbing survives the whole analyze() path', () {
    test('both fields are present on the re-emitted (final) frame', () {
      // analyze() builds AnalyzedAudio twice — a provisional one for the
      // section detector, then a final re-emit that copies every field by hand.
      // A field forgotten in the second copy silently reverts to its default,
      // which is how the noise-gate bug happened. Drive enough frames for the
      // section detector to be live and assert the final frame still carries
      // non-default values.
      final a = AudioAnalyzer();
      AnalyzedAudio? r;
      for (int t = 0; t < 20000; t += 20) {
        final intoBeat = t % 500;
        r = a.analyze(frame(
          tMs: t,
          osf: intoBeat < 20 ? 0.95 : 0.05,
          nativeBpm: 120,
          nativeConf: 0.35,
          nativePhase: intoBeat / 500,
          nativeBeat: intoBeat < 20,
        ));
      }
      expect(r!.liveConf, greaterThan(0.0),
          reason: 'liveConf must not fall back to its 0.0 default');
      expect(r.gatedOsf, greaterThan(0.0),
          reason: 'gatedOsf must not fall back to its 0.0 default');
      expect(r.liveConf, lessThanOrEqualTo(1.0));
      expect(r.gatedOsf, lessThanOrEqualTo(1.0));
      expect(r.gatedOsf.isFinite && r.liveConf.isFinite, isTrue);
      expect(max(r.liveConf, r.gatedOsf), isNot(double.nan));
    });
  });
}
