import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/beat_ml_tracker.dart';
import 'package:crowd/core/dsp_params.dart';

void main() {
  group('BeatMlTracker', () {
    // issue-173: 40 s on 130, then the model says 4:3 for [wrongMs].
    double afterMisread(Map<String, dynamic> cfg, int wrongMs) {
      final t = BeatMlTracker()
        ..applyRemoteConfig({'bml_jump_dwell_ms': 1800, ...cfg});
      for (var ms = 0; ms < 40000 + wrongMs; ms += 20) {
        t.onFrame(
          nowMs: ms.toDouble(),
          bmlBpm: ms < 40000 ? 130 : 173,
          bmlConf: 0.9,
          bmlBeatAgeMs: 100,
        );
      }
      return t.bpm;
    }

    test('a long-held tempo waits longer before it is left', () {
      const on = {'bml_hold_dwell_ms': 4000};
      expect(afterMisread(const {}, 2500), 173);
      expect(afterMisread(on, 2500), 130);
      // A change that lasts is still taken.
      expect(afterMisread(on, 4500), 173);
    });

    test('dark launch: inactive by default even when native sends valid BeatML', () {
      final t = BeatMlTracker();
      t.onFrame(
        nowMs: 1000,
        bmlBpm: 128.0,
        bmlConf: 0.90,
        bmlBeatAgeMs: 50.0,
        bmlDownAgeMs: 50.0,
        bmlRunMs: 28.5,
      );
      expect(t.tempoSrc, isFalse);
      expect(t.active, isFalse);
      expect(t.hasFreshData, isTrue);
      expect(t.bpm, 128.0);
      expect(t.lastRunMs, 28.5);
    });

    test('bml_tempo_src=1 activates and computes wrapped phase + beatInBar', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_phase_lead_ms': 15.0,
        });
      // 120 BPM => period = 500 ms. beatAge=235 + lead=15 => 250 ms => phase 0.5
      // downAge=735 + lead=15 => 750 ms => floor(1.5) = beat 1 in bar
      t.onFrame(
        nowMs: 2000,
        bmlBpm: 120.0,
        bmlConf: 0.85,
        bmlBeatAgeMs: 235.0,
        bmlDownAgeMs: 735.0,
        bmlRunMs: 31.0,
      );
      expect(t.active, isTrue);
      expect(t.bpm, 120.0);
      expect(t.phase, closeTo(0.5, 1e-6));
      expect(t.beatInBar, 1);
    });

    test('negative phase lead wraps cleanly into [0, 1)', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_phase_lead_ms': -50.0,
        });
      t.onFrame(
        nowMs: 1000,
        bmlBpm: 120.0,
        bmlConf: 0.90,
        bmlBeatAgeMs: 10.0,
      );
      expect(t.phase, greaterThanOrEqualTo(0.0));
      expect(t.phase, lessThan(1.0));
      expect(t.phase, closeTo(0.92, 1e-6));
    });

    test('stale timeout deactivates when native stops delivering fresh beats', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_stale_ms': 1500,
        });
      t.onFrame(
        nowMs: 1000,
        bmlBpm: 124.0,
        bmlConf: 0.88,
        bmlBeatAgeMs: 20.0,
      );
      expect(t.active, isTrue);

      // Still within stale window with null BeatML fields -> stays active and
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
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_min_conf': 0.5,
          'bml_stale_ms': double.nan,
          'bml_phase_lead_ms': double.infinity,
        });
      // Out-of-range BPM
      t.onFrame(nowMs: 1000, bmlBpm: 30.0, bmlConf: 0.9, bmlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      t.onFrame(nowMs: 1020, bmlBpm: 260.0, bmlConf: 0.9, bmlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      // Low conf
      t.onFrame(nowMs: 1040, bmlBpm: 120.0, bmlConf: 0.3, bmlBeatAgeMs: 10.0);
      expect(t.active, isFalse);
      // Negative beat age (-1 = no beat)
      t.onFrame(nowMs: 1060, bmlBpm: 120.0, bmlConf: 0.9, bmlBeatAgeMs: -1.0);
      expect(t.active, isFalse);
      // NaN values
      t.onFrame(
        nowMs: 1080,
        bmlBpm: double.nan,
        bmlConf: 0.9,
        bmlBeatAgeMs: 10.0,
      );
      expect(t.active, isFalse);
    });

    test('reset() and turning bml_tempo_src off clear active state', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({'bml_tempo_src': 1});
      t.onFrame(nowMs: 1000, bmlBpm: 128.0, bmlConf: 0.9, bmlBeatAgeMs: 20.0);
      expect(t.active, isTrue);

      t.applyRemoteConfig({'bml_tempo_src': 0});
      expect(t.active, isFalse);

      t.applyRemoteConfig({'bml_tempo_src': 1});
      t.onFrame(nowMs: 1100, bmlBpm: 128.0, bmlConf: 0.9, bmlBeatAgeMs: 20.0);
      expect(t.active, isTrue);

      t.reset();
      expect(t.active, isFalse);
      expect(t.hasFreshData, isFalse);
      expect(t.bpm, 0.0);
    });

    test('DspParams exposes native_bml_enabled and native_bml_thresh in nativeConfigMap', () {
      final m = DspParams.nativeConfigMap();
      expect(m.containsKey('native_bml_enabled'), isTrue);
      expect(m['native_bml_enabled'], 0.0);
      expect(m.containsKey('native_bml_thresh'), isTrue);
      expect(m['native_bml_thresh'], 0.0);
    });

    test('folds half-tempo (< 80 BPM) up by octave into [80, 192]', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bpm_range_min': 80,
          'bpm_range_max': 192,
        });
      // Missed beat at 136.4 BPM produces raw 68.2 BPM -> folded to 136.4 BPM!
      t.onFrame(nowMs: 1000, bmlBpm: 68.2, bmlConf: 0.90, bmlBeatAgeMs: 20.0);
      expect(t.bpm, closeTo(136.4, 0.01));
      expect(t.rawBpm, closeTo(68.2, 0.01));

      // Too fast (> 192 BPM) folds down by half
      t.reset();
      t.onFrame(nowMs: 2000, bmlBpm: 210.0, bmlConf: 0.90, bmlBeatAgeMs: 20.0);
      expect(t.bpm, closeTo(105.0, 0.01));
    });

    test('jump dwell rejects single-window 3:2 glitch but accepts sustained song change', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_jump_dwell_ms': 700,
          'bml_smooth_tau_ms': 0,
        });
      // Lock onto 136 BPM
      t.onFrame(nowMs: 1000, bmlBpm: 136.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Transient 3:2 glitch (90.9 BPM) for 480 ms (< 700 ms dwell) -> IGNORED!
      t.onFrame(nowMs: 1240, bmlBpm: 90.9, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 1480, bmlBpm: 90.9, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Returns to 136 BPM -> pending cleared
      t.onFrame(nowMs: 1720, bmlBpm: 136.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Real song change to 105 BPM held for >= 700 ms -> COMMITTED!
      t.onFrame(nowMs: 2000, bmlBpm: 105.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 2350, bmlBpm: 105.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01)); // still dwelling
      t.onFrame(nowMs: 2720, bmlBpm: 105.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(105.0, 0.01)); // committed after >= 700 ms
    });

    test('EMA smooths +-20 ms quantization wobble within 6%', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bml_smooth_tau_ms': 600,
        });
      t.onFrame(nowMs: 1000, bmlBpm: 136.4, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      // Single 20 ms frame step quantization: 440 ms -> 460 ms (130.4 BPM, -4.4%)
      t.onFrame(nowMs: 1020, bmlBpm: 130.4, bmlConf: 0.95, bmlBeatAgeMs: 30.0);
      // Must NOT snap straight to 130.4 on one 20 ms frame!
      expect(t.bpm, greaterThan(135.5));
      expect(t.bpm, lessThan(136.4));
    });

    test('octave stickiness eliminates 172<->86 and 90<->180 mid-song flapping', () {
      final t = BeatMlTracker()
        ..applyRemoteConfig({
          'bml_tempo_src': 1,
          'bpm_range_min': 80,
          'bpm_range_max': 192,
          'bml_jump_dwell_ms': 700,
          'bml_smooth_tau_ms': 0,
        });
      // Lock onto 172 BPM, then replay 4a6acf12's 85.7/88.2 half-time flips for >3 s.
      t.onFrame(nowMs: 1000, bmlBpm: 172.0, bmlConf: 0.98, bmlBeatAgeMs: 10.0);
      for (int i = 1; i <= 15; i++) {
        final raw = i.isOdd ? 85.7 : 88.2;
        t.onFrame(
            nowMs: 1000.0 + i * 240.0,
            bmlBpm: raw,
            bmlConf: 0.98,
            bmlBeatAgeMs: 10.0);
        expect(t.bpm, inInclusiveRange(170.0, 177.0));
      }

      // Same in reverse: locked at 90 BPM, incoming 179.3 BPM stays at ~90 BPM.
      t.reset();
      t.onFrame(nowMs: 1000, bmlBpm: 90.0, bmlConf: 0.98, bmlBeatAgeMs: 10.0);
      for (int i = 1; i <= 10; i++) {
        t.onFrame(
            nowMs: 1000.0 + i * 240.0,
            bmlBpm: 179.3,
            bmlConf: 0.98,
            bmlBeatAgeMs: 10.0);
        expect(t.bpm, closeTo(89.65, 0.5));
      }

      // Genuine song change (90 -> 118 BPM, non-octave) still commits after dwell.
      t.onFrame(nowMs: 5000, bmlBpm: 118.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 5750, bmlBpm: 118.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(118.0, 0.01));

      // After >3 s silence (stale expiry), new song can lock onto its natural octave.
      t.onFrame(nowMs: 9500, bmlBpm: null, bmlConf: null, bmlBeatAgeMs: null);
      expect(t.hasFreshData, isFalse);
      t.onFrame(nowMs: 9600, bmlBpm: 86.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(86.0, 0.01));

      // Remote kill switch bml_octave_stick=0 allows octave jump after dwell.
      t.applyRemoteConfig({'bml_octave_stick': 0});
      t.onFrame(nowMs: 10000, bmlBpm: 172.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 10750, bmlBpm: 172.0, bmlConf: 0.95, bmlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(172.0, 0.01));
    });

    test('AudioAnalyzer uses BeatML BPM/phase only when bml_tempo_src=1', () {
      final off = AudioAnalyzer();
      final on = AudioAnalyzer()
        ..applyRemoteConfig({'bml_tempo_src': 1, 'bml_phase_lead_ms': 0});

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
        'bmlBpm': 128.0,
        'bmlConf': 0.92,
        'bmlBeatAgeMs': 234.375, // half of 468.75 ms => phase 0.5
        'bmlDownAgeMs': 234.375,
        'bmlRunMs': 25.0,
      });

      final resOff = off.analyze(f);
      final resOn = on.analyze(f);
      expect(resOff.bpm, isNot(closeTo(128.0, 0.5)));
      expect(resOn.bpm, closeTo(128.0, 0.01));
      expect(resOn.beatPhase, closeTo(0.5, 0.02));
    });
  });
}
