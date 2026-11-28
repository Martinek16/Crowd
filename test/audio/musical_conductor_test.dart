// Pure-Dart unit tests for MS-07 MusicalConductor (adaptive silence,
// NO PULSE composure, bar phase, brt_env smoothness, and dark-launch gating).

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/musical_conductor.dart';
import 'package:flutter_test/flutter_test.dart';

AnalyzedAudio _frame({
  required int nowMs,
  double rms = 0.08,
  List<double> bands = const [0.4, 0.3, 0.2, 0.2, 0.1, 0.1],
  double bpm = 124.0,
  double bpmConf = 0.80,
  BeatConfidence clock = BeatConfidence.locked,
  bool isBeat = false,
  bool isDownbeat = false,
  bool isDropEdge = false,
  bool isFallback = false,
  int beatInBar = 0,
  double beatPhase = 0.0,
  double energyLevel = 0.70,
}) =>
    AnalyzedAudio(
      raw: AudioFeatures(
        env: energyLevel,
        onset: isBeat ? 0.8 : 0.1,
        bands: bands,
        rms: rms,
        peak: rms * 2.0,
        timestamp: nowMs,
      ),
      normalizedEnv: energyLevel,
      normalizedOnset: isBeat ? 0.8 : 0.1,
      normalizedRms: energyLevel,
      bpm: bpm,
      bpmConfidence: bpmConf,
      beatPhase: beatPhase,
      isBeat: isBeat,
      beatIntensity: isBeat ? 0.85 : 0.0,
      isDownbeat: isDownbeat,
      isDropEdge: isDropEdge,
      isFallbackPulse: isFallback,
      spectralCentroid: 0.4,
      energyLevel: energyLevel,
      energyProfile: EnergyProfile.moderate,
      gainFactor: 1.0,
      beatClockState: clock,
      beatInBar: beatInBar,
      beatsPerBar: 4,
      clarity: 0.8,
    );

void main() {
  group('MusicalConductor', () {
    test('defaults OFF (dark launch mc_enabled=0) and clamps remote config',
        () {
      final mc = MusicalConductor();
      expect(mc.enabled, isFalse);
      expect(mc.update(_frame(nowMs: 100, isBeat: true), 100), isNull);

      mc.applyRemoteConfig(<String, dynamic>{
        'mc_enabled': 1,
        'mc_silence_abs_floor': 0.5,
        'mc_silence_open_k': 20.0,
        'mc_silence_hold_ms': 99999.0,
        'mc_calm_conf_min': 2.0,
      });
      expect(mc.enabled, isTrue);
      expect(mc.noiseGate.absFloor, closeTo(0.02, 1e-9));
      expect(mc.noiseGate.openK, closeTo(5.0, 1e-9));
      expect(mc.noiseGate.holdMs, closeTo(5000.0, 1e-9));
      expect(mc.calmConfMin, closeTo(0.80, 1e-9));
    });

    test('steady ambient noise stays silent while dynamic music opens gate',
        () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});

      // Steady flat noise at rms=0.008 raises noise floor so gate stays shut.
      for (var t = 0; t <= 3000; t += 25) {
        final mf = mc.update(
          _frame(nowMs: t, rms: 0.008, isBeat: true),
          t,
        )!;
        expect(mf.isSilent, isTrue, reason: 'flat noise at t=$t');
        expect(mf.beatEdge, isFalse);
      }

      // Now establish quiet baseline then introduce dynamic beat peaks.
      mc.reset();
      for (var t = 0; t < 300; t += 25) {
        mc.update(_frame(nowMs: t, rms: 0.001, isBeat: false), t);
      }
      final music = mc.update(
        _frame(nowMs: 325, rms: 0.007, isBeat: true, isDownbeat: true),
        325,
      )!;
      expect(music.isSilent, isFalse);
      expect(music.isConfidentPulse, isTrue);
      expect(music.beatEdge, isTrue);
      expect(music.downbeatEdge, isTrue);
    });

    test('NO PULSE composure suppresses beat/drop edges and synthetic fallbacks',
        () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});

      // Prime adaptive noise gate cleanly.
      mc.update(_frame(nowMs: 0, rms: 0.001), 0);
      final open = mc.update(
        _frame(
          nowMs: 25,
          rms: 0.05,
          clock: BeatConfidence.searching,
          bpmConf: 0.15,
          isBeat: true,
          isDownbeat: true,
          isDropEdge: true,
        ),
        25,
      )!;
      expect(open.isSilent, isFalse);
      expect(open.isConfidentPulse, isFalse);
      expect(open.beatEdge, isFalse);
      expect(open.downbeatEdge, isFalse);
      expect(open.dropEdge, isFalse);

      // Even with a locked clock, synthetic fallback pulses must NOT fire edges.
      final fb = mc.update(
        _frame(
          nowMs: 50,
          rms: 0.05,
          clock: BeatConfidence.locked,
          bpmConf: 0.85,
          isBeat: true,
          isFallback: true,
        ),
        50,
      )!;
      expect(fb.isConfidentPulse, isTrue);
      expect(fb.beatEdge, isFalse);
    });

    test('computes barPhase and asymmetric brt_env envelope cleanly', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{'mc_enabled': 1});
      mc.update(_frame(nowMs: 0, rms: 0.001, energyLevel: 0.2), 0);

      // Beat 2 with beatPhase 0.5 out of 4 beats => 2.5 / 4 = 0.625.
      final high = mc.update(
        _frame(
          nowMs: 400,
          rms: 0.12,
          beatInBar: 2,
          beatPhase: 0.5,
          energyLevel: 0.95,
        ),
        400,
      )!;
      expect(high.barPhase, closeTo(0.625, 1e-6));
      final peakBrt = high.brightnessEnv;

      // Silence targets low brightness slowly (~4000 ms release).
      final quiet = mc.update(
        _frame(nowMs: 450, rms: 0.12, energyLevel: 0.2, bpmConf: 0.1),
        450,
      )!;
      expect(quiet.brightnessEnv, lessThan(peakBrt));
      expect(quiet.brightnessEnv, greaterThan(0.5));
    });

    test('reset clears dynamic history while preserving mc_enabled config', () {
      final mc = MusicalConductor()
        ..applyRemoteConfig(<String, dynamic>{
          'mc_enabled': 1,
          'mc_calm_conf_min': 0.55,
        });
      mc.update(_frame(nowMs: 100, rms: 0.05), 100);
      expect(mc.lastFrame, isNotNull);

      mc.reset();
      expect(mc.enabled, isTrue);
      expect(mc.calmConfMin, closeTo(0.55, 1e-9));
      expect(mc.lastFrame, isNull);
    });
  });
}
