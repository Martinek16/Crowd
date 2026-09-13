import 'package:crowd/core/session_event_logger.dart';
import 'package:flutter_test/flutter_test.dart';

/// §13 GridEngine and shadow-mode metrics.
///
/// They ship BEFORE the engine that fills them, so the baseline session and the
/// shadow session come from the same build. A metric that arrives in the same
/// release as the behaviour it measures has no A arm.
///
/// §14.-1: every assertion here was confirmed to fall when the accumulator it
/// names is broken.

SessionEventLogger _started() => SessionEventLogger()
  ..start(effect: 'pulse', palette: 'neon', role: 'solo');

/// The logger only emits a beat_sample once it has beat data.
void _beats(SessionEventLogger l, {int n = 5}) {
  for (var i = 0; i < n; i++) {
    l.sampleBeat(
        bpm: 120, isBeat: true, bpmConf: 0.8, clockState: 'locked', rms: 0.4);
  }
}

Map<String, dynamic> _sample(List<Map<String, dynamic>> out) =>
    out.firstWhere((e) => e['e'] == 'beat_sample');

void main() {
  group('absent, not zero', () {
    test('a build with no grid emits none of the keys', () {
      final l = _started();
      _beats(l);
      final s = _sample(l.finish());
      for (final k in <String>[
        'grid_mode_ratio',
        'grid_epoch_rate',
        'grid_reanchor_count',
        'grid_rupture_count',
        'latency_cal_ms',
        'brightness_capped_pct',
        'shadow_mode_ratio',
        'shadow_cv',
        'shadow_epoch_rate',
        'shadow_epoch_n',
        'grid_epoch_n',
        'shadow_vs_actual',
        'shadow_lock_time',
      ]) {
        expect(s.containsKey(k), isFalse,
            reason: '$k present with nothing to report — a zero would read as '
                'a measurement');
      }
    });
  });

  group('shadow mode', () {
    test('mode ratio is the share of frames, and it sums to 1', () {
      final l = _started();
      _beats(l);
      for (var i = 0; i < 30; i++) {
        l.logShadowFrame(mode: 'gridLock', epochId: 1);
      }
      for (var i = 0; i < 10; i++) {
        l.logShadowFrame(mode: 'gridCoast', epochId: 1);
      }
      final s = _sample(l.finish());
      final ratio = s['shadow_mode_ratio'] as Map<String, double>;
      expect(ratio['gridLock'], closeTo(0.75, 0.001));
      expect(ratio['gridCoast'], closeTo(0.25, 0.001));
      expect(ratio.values.reduce((a, b) => a + b), closeTo(1.0, 0.001));
    });

    test('epochs are counted on CHANGE, not per frame', () {
      // Otherwise shadow_epoch_rate reports the frame rate and every session
      // looks like a grid that re-mints constantly.
      final l = _started();
      _beats(l);
      for (final id in <int>[1, 1, 1, 2, 2, 3]) {
        l.logShadowFrame(mode: 'gridLock', epochId: id);
      }
      final s = _sample(l.finish());
      expect(s['shadow_epoch_n'], 2, reason: '1->2 and 2->3, not six frames');
      // The rate needs a window of at least a second; a test window is under a
      // millisecond, and two epochs in it would read as 120 000 per minute.
      expect(s.containsKey('shadow_epoch_rate'), isFalse);
    });

    test('the first epoch is not a change', () {
      final l = _started();
      _beats(l);
      for (var i = 0; i < 5; i++) {
        l.logShadowFrame(mode: 'hold', epochId: 7);
      }
      final s = _sample(l.finish());
      expect(s.containsKey('shadow_epoch_n'), isFalse,
          reason: 'arriving at the first epoch counted as minting one');
    });

    test('shadow_vs_actual is the median distance, and it is unsigned', () {
      // Sign would average to zero on a grid that is symmetrically early and
      // late, which is exactly the grid that is working.
      final l = _started();
      _beats(l);
      for (final d in <int>[-40, 10, -10, 40, 20]) {
        l.logShadowVsActual(d);
      }
      final s = _sample(l.finish());
      expect(s['shadow_vs_actual'], 20);
    });

    test('the lock time is a session fact and survives the window', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1, lockAfterS: 6.4);
      final first = _sample(l.finish());
      expect(first['shadow_lock_time'], closeTo(6.4, 0.01));

      final l2 = _started();
      _beats(l2);
      l2.logShadowFrame(mode: 'gridLock', epochId: 1, lockAfterS: 6.4);
      // A later lock must not overwrite the first: it is "time to FIRST lock".
      l2.logShadowFrame(mode: 'gridLock', epochId: 2, lockAfterS: 30.0);
      expect(_sample(l2.finish())['shadow_lock_time'], closeTo(6.4, 0.01));
    });
  });

  group('window versus session', () {
    test('a window counter clears, a session fact does not', () {
      // The reset block runs every 10 s. Getting the split wrong is invisible
      // inside one window, and a unit test can otherwise only see one window.
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1, lockAfterS: 6.4);
      l.logShadowFrame(mode: 'gridLock', epochId: 2);
      l.logLatencyCalibration(41.5);
      l.flushWindowForTest();

      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 2);
      final samples =
          l.finish().where((e) => e['e'] == 'beat_sample').toList();
      expect(samples.length, greaterThanOrEqualTo(2));
      final last = samples.last;

      // Session facts survive.
      expect(last['shadow_lock_time'], closeTo(6.4, 0.01),
          reason: 'the first lock stopped having happened');
      expect(last['latency_cal_ms'], closeTo(41.5, 0.01));
      // Window counters do not.
      expect(last.containsKey('shadow_epoch_n'), isFalse,
          reason: 'epoch changes carried across the window boundary');
    });
  });

  group('grid metrics', () {
    test('re-anchors and ruptures are counted separately', () {
      final l = _started();
      _beats(l);
      l.logGridReanchor();
      l.logGridReanchor();
      l.logGridRupture();
      final s = _sample(l.finish());
      expect(s['grid_reanchor_count'], 2);
      expect(s['grid_rupture_count'], 1);
    });

    test('brightness_capped_pct is a share of frames, not a count', () {
      final l = _started();
      _beats(l);
      for (var i = 0; i < 10; i++) {
        l.logBrightnessFrame(capped: i < 3);
      }
      expect(_sample(l.finish())['brightness_capped_pct'], closeTo(0.3, 0.001));
    });

    test('the measured latency is reported once it exists', () {
      final l = _started();
      _beats(l);
      l.logLatencyCalibration(41.5);
      expect(_sample(l.finish())['latency_cal_ms'], closeTo(41.5, 0.01));
    });

    test('a latency of 0 means never measured, and is not reported as 0 ms', () {
      // The guard lives at emission and nowhere else, so this is the assertion
      // that holds it up — a second guard in the setter would make both
      // unverifiable (§15.24).
      final l = _started();
      _beats(l);
      l.logLatencyCalibration(0);
      expect(_sample(l.finish()).containsKey('latency_cal_ms'), isFalse);
    });
  });

  group('the quality profile is a confounder, and it is recorded', () {
    test('session_end carries the profile and the downgrade count', () {
      final l = _started();
      _beats(l);
      l.logQualityProfile(profile: 'balanced', downgrades: 2);
      final end = l.finish().firstWhere((e) => e['e'] == 'session_end');
      expect(end['quality_profile'], 'balanced');
      expect(end['profile_downgrades'], 2);
    });

    test('no downgrades means the key is absent, not zero', () {
      final l = _started();
      _beats(l);
      l.logQualityProfile(profile: 'high', downgrades: 0);
      final end = l.finish().firstWhere((e) => e['e'] == 'session_end');
      expect(end['quality_profile'], 'high');
      expect(end.containsKey('profile_downgrades'), isFalse);
    });
  });
}
