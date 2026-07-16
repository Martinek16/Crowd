// Effective native OSF gate observability (v1.3.0, 2026-07-12).
//
// The Android adaptive path can lower the direct-onset gate from 0.70 down to
// 0.35 in quiet rooms — a suspected ghost-beat source. This chain makes the
// effective gate visible fleet-side: native telemetry `dspAdaptiveOsfThresh`
// → TelemetryData → logger beat_sample `osf_gate` → report
// `beat.osf_gate_eff_p50`. These tests pin every hop plus the new dark-launch
// key `native_adaptive_osf_ios` (clamp + native routing).
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/core/session_event_logger.dart';
import 'package:crowd/core/session_report.dart';
import 'package:crowd/performance/performance_metrics.dart';

Map<String, dynamic> snap({double? osfGateEff}) => {
      'searching_pct': 0.0,
      'freeze_pct': 0.0,
      'silent_pct': 0.0,
      'bpm': 120.0,
      'bpm_conf': 0.8,
      'locked_pct': 1.0,
      'swap_count': 2,
      'rms': 0.1,
      'rms_db': -20.0,
      'energy': 0.5,
      'osf_gate_eff': ?osfGateEff,
    };

Map<String, dynamic> beatSection(List<Map<String, dynamic>> snapshots) {
  final report = SessionReport.compute(
    snapshots: snapshots,
    beatEvents: const [],
    durationS: snapshots.length * 2,
    appVersion: '1.3.0',
    role: 'solo',
  );
  return Map<String, dynamic>.from(report.data['beat'] as Map);
}

void main() {
  tearDown(DspParams.resetAll);

  group('native_adaptive_osf_ios param', () {
    test('defaults to 0 (iOS adaptive path dark)', () {
      expect(DspParams.nativeAdaptiveOsfIos.value, 0.0);
    });

    test('applyMap clamps to [0, 1]', () {
      DspParams.applyMap({'native_adaptive_osf_ios': 5});
      expect(DspParams.nativeAdaptiveOsfIos.value, 1.0);
      DspParams.applyMap({'native_adaptive_osf_ios': -3});
      expect(DspParams.nativeAdaptiveOsfIos.value, 0.0);
    });

    test('is routed to the native plugin via nativeConfigMap', () {
      final m = DspParams.nativeConfigMap();
      expect(m.containsKey('native_adaptive_osf_ios'), isTrue);
      expect(m.containsKey('native_adaptive_osf_enabled'), isTrue,
          reason: 'iOS needs BOTH keys to activate the adaptive path');
    });
  });

  group('TelemetryData.dspAdaptiveOsfThresh', () {
    test('parses the native field when present', () {
      final t = TelemetryData.fromMap({
        'sampleRate': 48000,
        'dspAdaptiveOsfThresh': 0.55,
      });
      expect(t.dspAdaptiveOsfThresh, 0.55);
    });

    test('defaults to 0.0 on old native builds that omit it', () {
      final t = TelemetryData.fromMap({'sampleRate': 48000});
      expect(t.dspAdaptiveOsfThresh, 0.0);
    });
  });

  group('SessionEventLogger beat_sample osf_gate', () {
    test('emits the window average of osfGateEff', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      for (int i = 0; i < 10; i++) {
        logger.sampleBeat(
          bpm: 128,
          isBeat: true,
          bpmConf: 0.8,
          clockState: 'locked',
          rms: 0.4,
          osfGateEff: i < 5 ? 0.40 : 0.60, // avg = 0.50
        );
      }
      final out = logger.finish();
      final sample = out.firstWhere((e) => e['e'] == 'beat_sample');
      expect(sample['osf_gate'], closeTo(0.50, 0.001));
    });

    test('omits osf_gate when the native build never reports it (0.0)', () {
      final logger = SessionEventLogger();
      logger.start(effect: 'pulse', palette: 'neon', role: 'solo');
      for (int i = 0; i < 5; i++) {
        logger.sampleBeat(
            bpm: 120, isBeat: true, bpmConf: 0.7, clockState: 'locked', rms: 0.4);
      }
      final out = logger.finish();
      final sample = out.firstWhere((e) => e['e'] == 'beat_sample');
      expect(sample.containsKey('osf_gate'), isFalse,
          reason: '0.0 means "not reported" — must not pollute the timeline');
    });
  });

  group('SessionReport beat.osf_gate_eff_p50', () {
    test('is the median over snapshots that report osf_gate_eff', () {
      final snapshots = [
        for (int i = 0; i < 10; i++) snap(osfGateEff: 0.40),
        for (int i = 0; i < 10; i++) snap(osfGateEff: 0.50),
        for (int i = 0; i < 10; i++) snap(osfGateEff: 0.70),
      ];
      expect(beatSection(snapshots)['osf_gate_eff_p50'], 0.50);
    });

    test('ignores snapshots without the field (mixed-build session)', () {
      final snapshots = [
        for (int i = 0; i < 20; i++) snap(), // pre-v1.3 rows: no field
        for (int i = 0; i < 10; i++) snap(osfGateEff: 0.65),
      ];
      expect(beatSection(snapshots)['osf_gate_eff_p50'], 0.65);
    });

    test('is 0.0 when no snapshot reports the field', () {
      final snapshots = [for (int i = 0; i < 30; i++) snap()];
      expect(beatSection(snapshots)['osf_gate_eff_p50'], 0.0);
    });
  });
}
