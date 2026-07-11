// test/features/visualizer/swap_low_snr_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/device_threshold_normalizer.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';

AnalyzedAudio frame({
  required double bpmConf,
  required BeatConfidence state,
  double clarity = 0.0,
  double gridTrust = 0.0,
  bool isPulse = false,
  bool isBeat = false,
}) {
  return AnalyzedAudio(
    raw: AudioFeatures.zero(),
    normalizedEnv: 0, normalizedOnset: 0, normalizedRms: 0,
    bpm: 120, bpmConfidence: bpmConf, beatPhase: 0, isBeat: isBeat,
    spectralCentroid: 0.5, energyLevel: 0.3, energyProfile: EnergyProfile.calm,
    gainFactor: 1.0,
    beatClockState: state, clarity: clarity, gridTrust: gridTrust,
    isPulse: isPulse,
  );
}

void main() {
  // `clarEnabled` is a module-level global in visualizer_effects.dart. The
  // clar_enabled=0.0 case below flips it, and any other test file that touches
  // it could leave it dirty. Pin it to the default before EVERY test so this
  // file is hermetic regardless of execution order, and restore after the file.
  setUp(() => clarEnabled = true);
  tearDownAll(() => clarEnabled = true);

  test('device-normalized P0 thresholds default to the legacy absolute floors', () {
    // Task 4 safety invariant: an unseeded normalizer yields exactly the old
    // constants, so _dtnEnabled=true is behavior-preserving on fresh/quiet
    // devices and only tightens on consistently-loud mics.
    final n = DeviceThresholdNormalizer();
    expect(n.osfTrigger, 0.78);
    expect(n.subBassTrigger, 0.30);
  });

  group('beatTrigger low tier (bpmConf < 0.28)', () {
    test('low clarity + low gridTrust -> HOLD (no trigger) even with a pulse', () {
      final a = frame(bpmConf: 0.15, state: BeatConfidence.searching,
          clarity: 0.1, gridTrust: 0.1, isPulse: true);
      expect(beatTrigger(a, beatEdge: false, isKick: true), isFalse);
    });

    test('low clarity + high gridTrust -> grid-driven fires on predicted edge', () {
      final a = frame(bpmConf: 0.2, state: BeatConfidence.drifting,
          clarity: 0.1, gridTrust: 0.8);
      expect(beatTrigger(a, beatEdge: true, isKick: false), isTrue);
    });

    test('low clarity + high gridTrust but no predicted edge -> no trigger', () {
      final a = frame(bpmConf: 0.2, state: BeatConfidence.drifting,
          clarity: 0.1, gridTrust: 0.8);
      expect(beatTrigger(a, beatEdge: false, isKick: false), isFalse);
    });

    test('high clarity -> onset sources still fire (preserve ~70%)', () {
      final a = frame(bpmConf: 0.2, state: BeatConfidence.drifting,
          clarity: 0.7, gridTrust: 0.0, isPulse: true);
      expect(beatTrigger(a, beatEdge: false, isKick: false), isTrue);
    });

    test('medium tier (bpmConf 0.28-0.52) is unchanged by clarity gating', () {
      // clarity/gridTrust are both low; medium tier must still use its own
      // onset sources, NOT the low-tier HOLD path.
      final a = frame(bpmConf: 0.40, state: BeatConfidence.drifting,
          clarity: 0.0, gridTrust: 0.0, isBeat: true);
      expect(beatTrigger(a, beatEdge: false, isKick: false), isTrue);
    });

    test('clar_enabled=0.0 via applyRemoteConfig restores legacy low-tier behaviour', () {
      // setUp/tearDownAll above keep clarEnabled hermetic across tests.
      final swap = SwapEffect();
      swap.applyRemoteConfig({'clar_enabled': 0.0});
      expect(clarEnabled, isFalse);
      // Same low-confidence pulse frame that HOLDs when clarity-gating is ON must
      // now FIRE (legacy fallback path) when clarity-gating is disabled.
      final a = frame(bpmConf: 0.15, state: BeatConfidence.searching,
          clarity: 0.1, gridTrust: 0.1, isPulse: true);
      expect(beatTrigger(a), isTrue);
    });
  });
}
