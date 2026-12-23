import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/audio_features.dart';
import 'package:crowd/audio/beat_this_live_tracker.dart';
import 'package:crowd/core/dsp_params.dart';

void main() {
  group('BeatThisLiveTracker', () {
    // issue-173: 40 s on 130, then the model says 4:3 for [wrongMs].
    double afterMisread(Map<String, dynamic> cfg, int wrongMs) {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({'btl_jump_dwell_ms': 1800, ...cfg});
      for (var ms = 0; ms < 40000 + wrongMs; ms += 20) {
        t.onFrame(
          nowMs: ms.toDouble(),
          btlBpm: ms < 40000 ? 130 : 173,
          btlConf: 0.9,
          btlBeatAgeMs: 100,
        );
      }
      return t.bpm;
    }

    test('a long-held tempo waits longer before it is left', () {
      const on = {'btl_hold_dwell_ms': 4000};
      expect(afterMisread(const {}, 2500), 173);
      expect(afterMisread(on, 2500), 130);
      // A change that lasts is still taken.
      expect(afterMisread(on, 4500), 173);
    });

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

    test('DspParams exposes native_btl_enabled and native_btl_thresh in nativeConfigMap', () {
      final m = DspParams.nativeConfigMap();
      expect(m.containsKey('native_btl_enabled'), isTrue);
      expect(m['native_btl_enabled'], 0.0);
      expect(m.containsKey('native_btl_thresh'), isTrue);
      expect(m['native_btl_thresh'], 0.0);
    });

    test('folds half-tempo (< 80 BPM) up by octave into [80, 192]', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'bpm_range_min': 80,
          'bpm_range_max': 192,
        });
      // Missed beat at 136.4 BPM produces raw 68.2 BPM -> folded to 136.4 BPM!
      t.onFrame(nowMs: 1000, btlBpm: 68.2, btlConf: 0.90, btlBeatAgeMs: 20.0);
      expect(t.bpm, closeTo(136.4, 0.01));
      expect(t.rawBpm, closeTo(68.2, 0.01));

      // Too fast (> 192 BPM) folds down by half
      t.reset();
      t.onFrame(nowMs: 2000, btlBpm: 210.0, btlConf: 0.90, btlBeatAgeMs: 20.0);
      expect(t.bpm, closeTo(105.0, 0.01));
    });

    test('jump dwell rejects single-window 3:2 glitch but accepts sustained song change', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_jump_dwell_ms': 700,
          'btl_smooth_tau_ms': 0,
        });
      // Lock onto 136 BPM
      t.onFrame(nowMs: 1000, btlBpm: 136.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Transient 3:2 glitch (90.9 BPM) for 480 ms (< 700 ms dwell) -> IGNORED!
      t.onFrame(nowMs: 1240, btlBpm: 90.9, btlConf: 0.95, btlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 1480, btlBpm: 90.9, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Returns to 136 BPM -> pending cleared
      t.onFrame(nowMs: 1720, btlBpm: 136.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01));

      // Real song change to 105 BPM held for >= 700 ms -> COMMITTED!
      t.onFrame(nowMs: 2000, btlBpm: 105.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 2350, btlBpm: 105.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(136.0, 0.01)); // still dwelling
      t.onFrame(nowMs: 2720, btlBpm: 105.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(105.0, 0.01)); // committed after >= 700 ms
    });

    test('EMA smooths +-20 ms quantization wobble within 6%', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'btl_smooth_tau_ms': 600,
        });
      t.onFrame(nowMs: 1000, btlBpm: 136.4, btlConf: 0.95, btlBeatAgeMs: 10.0);
      // Single 20 ms frame step quantization: 440 ms -> 460 ms (130.4 BPM, -4.4%)
      t.onFrame(nowMs: 1020, btlBpm: 130.4, btlConf: 0.95, btlBeatAgeMs: 30.0);
      // Must NOT snap straight to 130.4 on one 20 ms frame!
      expect(t.bpm, greaterThan(135.5));
      expect(t.bpm, lessThan(136.4));
    });

    test('octave stickiness eliminates 172<->86 and 90<->180 mid-song flapping', () {
      final t = BeatThisLiveTracker()
        ..applyRemoteConfig({
          'btl_tempo_src': 1,
          'bpm_range_min': 80,
          'bpm_range_max': 192,
          'btl_jump_dwell_ms': 700,
          'btl_smooth_tau_ms': 0,
        });
      // Lock onto 172 BPM, then replay 4a6acf12's 85.7/88.2 half-time flips for >3 s.
      t.onFrame(nowMs: 1000, btlBpm: 172.0, btlConf: 0.98, btlBeatAgeMs: 10.0);
      for (int i = 1; i <= 15; i++) {
        final raw = i.isOdd ? 85.7 : 88.2;
        t.onFrame(
            nowMs: 1000.0 + i * 240.0,
            btlBpm: raw,
            btlConf: 0.98,
            btlBeatAgeMs: 10.0);
        expect(t.bpm, inInclusiveRange(170.0, 177.0));
      }

      // Same in reverse: locked at 90 BPM, incoming 179.3 BPM stays at ~90 BPM.
      t.reset();
      t.onFrame(nowMs: 1000, btlBpm: 90.0, btlConf: 0.98, btlBeatAgeMs: 10.0);
      for (int i = 1; i <= 10; i++) {
        t.onFrame(
            nowMs: 1000.0 + i * 240.0,
            btlBpm: 179.3,
            btlConf: 0.98,
            btlBeatAgeMs: 10.0);
        expect(t.bpm, closeTo(89.65, 0.5));
      }

      // Genuine song change (90 -> 118 BPM, non-octave) still commits after dwell.
      t.onFrame(nowMs: 5000, btlBpm: 118.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 5750, btlBpm: 118.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(118.0, 0.01));

      // After >3 s silence (stale expiry), new song can lock onto its natural octave.
      t.onFrame(nowMs: 9500, btlBpm: null, btlConf: null, btlBeatAgeMs: null);
      expect(t.hasFreshData, isFalse);
      t.onFrame(nowMs: 9600, btlBpm: 86.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(86.0, 0.01));

      // Remote kill switch btl_octave_stick=0 allows octave jump after dwell.
      t.applyRemoteConfig({'btl_octave_stick': 0});
      t.onFrame(nowMs: 10000, btlBpm: 172.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      t.onFrame(nowMs: 10750, btlBpm: 172.0, btlConf: 0.95, btlBeatAgeMs: 10.0);
      expect(t.bpm, closeTo(172.0, 0.01));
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
