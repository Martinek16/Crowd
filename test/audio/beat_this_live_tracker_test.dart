import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:crowd/core/dsp_params.dart';

void main() {
  group('BeatThisLiveTracker', () {
    test('dark launch: inactive by default even when native sends valid BTL', () {
      final t = BeatThisLiveTracker();
      t.onFrame(
        nowMs: 1000,
        btlBpm: 128.0,
        btlConf: 0.90,
        btlBeatAgeMs: 50.0,
        btlDownAgeMs: 50.0,
        btlRunMs: 28.5,
      );
      expect(t.tempoSrc, isFalse);
      expect(t.active, isFalse);
      expect(t.hasFreshData, isTrue);
      expect(t.bpm, 128.0);
      expect(t.lastRunMs, 28.5);
    });

    test('btl_tempo_src=1 activates and computes wrapped phase + beatInBar', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_phase_lead_ms': 15.0,
        });
      // 120 BPM => period = 500 ms. beatAge=235 + lead=15 => 250 ms => phase 0.5
      // downAge=735 + lead=15 => 750 ms => floor(1.5) = beat 1 in bar
      t.onFrame(
        nowMs: 2000,
        btlBpm: 120.0,
        btlConf: 0.85,
        btlBeatAgeMs: 235.0,
        btlDownAgeMs: 735.0,
        btlRunMs: 31.0,
      );
      expect(t.active, isTrue);
      expect(t.bpm, 120.0);
      expect(t.phase, closeTo(0.5, 1e-6));
      expect(t.beatInBar, 1);
    });

    test('negative phase lead wraps cleanly into [0, 1)', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_phase_lead_ms': -50.0,
        });
      t.onFrame(
        nowMs: 1000,
        btlBpm: 120.0,
        btlConf: 0.90,
        btlBeatAgeMs: 10.0,
      );
      expect(t.phase, greaterThanOrEqualTo(0.0));
      expect(t.phase, lessThan(1.0));
      expect(t.phase, closeTo(0.92, 1e-6));
    });

    test('stale timeout deactivates when native stops delivering fresh beats', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_stale_ms': 1500,
        });
      t.onFrame(
        nowMs: 1000,
        btlBpm: 124.0,
        btlConf: 0.88,
        btlBeatAgeMs: 20.0,
      );
      expect(t.active, isTrue);

      // Still within stale window with null BTL fields -> stays active and
      // extrapolates phase smoothly instead of freezing.
      final phaseAt1000 = t.phase;
      t.onFrame(nowMs: 1125); // +125 ms at 124 BPM (~0.258 beat)
      expect(t.active, isTrue);
      expect(t.phase, isNot(closeTo(phaseAt1000, 0.05)));

      // Past stale window -> deactivates cleanly
      t.onFrame(nowMs: 3000);
      expect(t.active, isFalse);
      expect(t.hasFreshData, isFalse);
    });

    test('rejects out-of-range BPM, low confidence, negative age, and NaN', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_min_conf': 0.5,
          'btl_stale_ms': double.nan,
          'btl_phase_lead_ms': double.infinity,
        });
      // Out-of-range BPM
      t.onFrame(nowMs: 1000, btlBpm: 30.0, btlConf: 0.9, btlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      t.onFrame(nowMs: 1020, btlBpm: 260.0, btlConf: 0.9, btlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      // Low conf
      t.onFrame(nowMs: 1040, btlBpm: 120.0, btlConf: 0.3, btlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      // Negative beat age (-1 = no beat)
      t.onFrame(nowMs: 1060, btlBpm: 120.0, btlConf: 0.9, btlBeatAgeMs: -1.0);
      expect(t.active, isFalse);
      // NaN values
      t.onFrame(
        nowMs: 1080,
        btlBpm: double.nan,
        btlConf: 0.9,
        btlBeatAgeMs: 10.0,
      );
      expect(t.active, isFalse);
    });

    test('reset() and turning btl_tempo_src off clear active state', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({'btl_tempo_src': 1});
      t.onFrame(nowMs: 1000, btlBpm: 128.0, btlConf: 0.9, btlBeatAgeMs: 20.0);
      expect(t.active, isTrue);

      t.applyRemoteConfig({'btl_tempo_src': 0});
      expect(t.active, isFalse);

      t.applyRemoteConfig({'btl_tempo_src': 1});
      t.onFrame(nowMs: 1100, btlBpm: 128.0, btlConf: 0.9, btlBeatAgeMs: 20.0);
      expect(t.active, isTrue);

      t.reset();
      expect(t.active, isFalse);
      expect(t.hasFreshData, isFalse);
      expect(t.bpm, 0.0);
    });

    test('DspParams exposes native_btl_enabled in nativeConfigMap (default 0)', () {
      final m = DspParams.nativeConfigMap();
      expect(m.containsKey('native_btl_enabled'), isTrue);
      expect(m['native_btl_enabled'], 0.0);
    });

    test('AudioAnalyzer uses BTL BPM/phase only when btl_tempo_src=1', () {
      final off = AudioAnalyzer();
      final on = AudioAnalyzer()
        ..applyRemoteConfig({'btl_tempo_src': 1, 'btl_phase_lead_ms': 0});

      final f = AudioFeatures.fromMap({
        't': 5000,
        'env': 0.5,
        'onset': 0.2,
        'bands': [0.5, 0.5, 0.3, 0.2, 0.2, 0.1],
        'rms': 0.15,
        'peak': 0.4,
        'nativeTempoBpm': 100.0,
        'nativeTempoConf': 0.6,
        'nativeBeatPhase': 0.1,
        'nativeIsBeat': false,
        'nativeOsf': 0.2,
        'btlBpm': 128.0,
        'btlConf': 0.92,
        'btlBeatAgeMs': 234.375, // half of 468.75 ms => phase 0.5
        'btlDownAgeMs': 234.375,
        'btlRunMs': 25.0,
      });

      final resOff = off.analyze(f);
      final resOn = on.analyze(f);
      expect(resOff.bpm, isNot(closeTo(128.0, 0.5)));
      expect(resOn.bpm, closeTo(128.0, 0.01));
      expect(resOn.beatPhase, closeTo(0.5, 0.02));
    });
  });
}
