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
        'shadow_phase',
        'shadow_phase_p05',
        'shadow_phase_p95',
        'shadow_phase_n',
        'shadow_lock_time',
        'shadow_swaps',
        'shadow_sgap',
        'shadow_sgap_ms',
        'shadow_bar',
        'shadow_pg',
        'shadow_pg_ms',
        'lead_clip',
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

    test('shadow_phase keeps its SIGN — that is the whole measurement', () {
      // The field this replaced took abs() twice, and its test asserted that
      // as a feature: "sign would average to zero on a grid that is
      // symmetrically early and late, which is exactly the grid that is
      // working". That is backwards. Symmetric about zero is the READING that
      // says the two paths are unrelated; a tight non-zero median is the
      // reading that says they are offset. Folding them together made both
      // report the same number, which pure geometry also reports (§14.-1a).
      final l = _started();
      _beats(l);
      for (final d in <int>[-40, 10, -10, 40, 20]) {
        l.logShadowPhase(d);
      }
      final s = _sample(l.finish());
      expect(s['shadow_phase'], 10, reason: 'the median was taken of |d|');
      expect(s['shadow_phase_p05'], -40);
      expect(s['shadow_phase_p95'], 40);
      expect(s['shadow_phase_n'], 5);
    });

    test('a symmetric spread and a constant offset do NOT read alike', () {
      // The pair the old field could not tell apart, and the reason it was
      // replaced rather than extended.
      final sym = _started();
      _beats(sym);
      for (final d in <int>[-200, -100, 0, 100, 200]) {
        sym.logShadowPhase(d);
      }
      final off = _started();
      _beats(off);
      for (final d in <int>[195, 198, 200, 202, 205]) {
        off.logShadowPhase(d);
      }
      final a = _sample(sym.finish());
      final b = _sample(off.finish());
      expect(a['shadow_phase'], 0);
      expect(b['shadow_phase'], 200);
      // And the tails are what separate them, not the median alone.
      expect(a['shadow_phase_p95']! - a['shadow_phase_p05']!, 400);
      expect(b['shadow_phase_p95']! - b['shadow_phase_p05']!, 10);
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

  group('the four numbers the shadow run is for', () {
    test('shadow_sgap is divided by the LIVE beat, the same one as sgap', () {
      // 120 BPM in the window, shadow gaps of 1000 ms. Two beats. If the
      // shadow's own tempo were the denominator the number would be a ratio
      // against a different unit and the comparison with `sgap` would be a
      // category error (§13-b).
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      for (var i = 0; i < 6; i++) {
        l.logShadowSwap(1000, beatInBar: 0);
      }
      final s = _sample(l.finish());
      expect(s['shadow_sgap'], <int>[0, 0, 6, 0, 0, 0]);
      expect(s['shadow_sgap_ms'], <int>[0, 0, 0, 0, 0, 6, 0]);
      expect(s['shadow_swaps'], 6);
    });

    test('a shadow swap with no gap still counts as a swap and a bar slot', () {
      // The first swap of a session has nothing to measure a gap from, and a
      // downbeat share that silently drops it is a share of the wrong total.
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowSwap(-1, beatInBar: 0);
      l.logShadowSwap(1000, beatInBar: 2);
      final s = _sample(l.finish());
      expect(s['shadow_swaps'], 2);
      expect(s['shadow_bar'], <int>[1, 0, 1, 0]);
      expect(s['shadow_sgap_ms'], <int>[0, 0, 0, 0, 0, 1, 0],
          reason: 'the -1 was counted as a gap');
    });

    test('a bar position outside the bar is dropped, never folded', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowSwap(500, beatInBar: -1);
      l.logShadowSwap(500, beatInBar: 9);
      l.logShadowSwap(500, beatInBar: 1);
      final s = _sample(l.finish());
      expect(s['shadow_bar'], <int>[0, 1, 0, 0],
          reason: 'a missing bar counter invented a position');
      expect(s['shadow_swaps'], 3, reason: 'the swap itself was dropped too');
    });

    test('shadow_pg carries all three counts, zeros included', () {
      // The §13-d lesson: a field that vanishes at zero makes the next reader
      // infer the answer from an absence.
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowBlock('tick', 40);
      l.logShadowBlock('tick', 60);
      final s = _sample(l.finish());
      expect(s['shadow_pg'], <String, int>{'tick': 2, 'quiet': 0, 'nogrid': 0});
    });

    test('shadow_pg is emitted for a window where the grid never ticked', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'hold', epochId: 0);
      final s = _sample(l.finish());
      expect(s['shadow_pg'],
          <String, int>{'tick': 0, 'quiet': 0, 'nogrid': 0},
          reason: 'a shadow that ran and parked nothing reads as no shadow');
      expect(s.containsKey('shadow_pg_ms'), isFalse,
          reason: 'a median of no distances is not a distance');
    });

    test('a nogrid verdict contributes no distance to the median', () {
      // -1 means "there is no tick to be far from". Averaged in, it would pull
      // the median toward zero and read as the grid ticking right on the park
      // (§15.32).
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowBlock('nogrid', -1);
      l.logShadowBlock('nogrid', -1);
      l.logShadowBlock('quiet', 200);
      final s = _sample(l.finish());
      expect(s['shadow_pg'],
          <String, int>{'tick': 0, 'quiet': 1, 'nogrid': 2});
      expect(s['shadow_pg_ms'], 200);
    });
  });

  group('lead_clip — the silent cut has a counter (§13-d)', () {
    test('a window where a lead crossed the wire reports, cut or not', () {
      final l = _started();
      _beats(l);
      l.leadClampDrain = () => (4, 0, 3, 0);
      final s = _sample(l.finish());
      expect(s['lead_clip'],
          <String, int>{'out': 0, 'out_n': 4, 'in': 0, 'in_n': 3},
          reason: 'zero cuts read as no measurement');
    });

    test('a cut is reported with the number of leads it was cut out of', () {
      // A numerator with no denominator: two cuts out of three packets and two
      // out of two thousand are the same number and not the same fault.
      final l = _started();
      _beats(l);
      l.leadClampDrain = () => (12, 2, 0, 0);
      final s = _sample(l.finish());
      expect(s['lead_clip'],
          <String, int>{'out': 2, 'out_n': 12, 'in': 0, 'in_n': 0});
    });

    test('a window with no group traffic reports nothing at all', () {
      // The other half of §13-d: "the mechanism ran and cut nothing" and "the
      // mechanism never ran" are different facts, and only the first one is a
      // measurement.
      final l = _started();
      _beats(l);
      l.leadClampDrain = () => (0, 0, 0, 0);
      final s = _sample(l.finish());
      expect(s.containsKey('lead_clip'), isFalse);
    });
  });

  group('dwl_rel — the release is visible, or the leg is invisible (§15.40)', () {
    test('a window where the guard HELD reports the release count, zero '
        'included', () {
      final l = _started();
      for (var i = 0; i < 5; i++) {
        l.sampleBeat(
            bpm: 120,
            isBeat: true,
            bpmConf: 0.8,
            clockState: 'locked',
            rms: 0.4,
            dwellHoldFrames: 400,
            dwellReleases: 0);
      }
      final s = _sample(l.finish());
      expect(s['dwl_rel'], 0,
          reason: '"it never let go" read as "the mechanism is not there"');
    });

    test('a release is counted', () {
      final l = _started();
      for (var i = 0; i < 5; i++) {
        l.sampleBeat(
            bpm: 120,
            isBeat: true,
            bpmConf: 0.8,
            clockState: 'locked',
            rms: 0.4,
            dwellHoldFrames: 400,
            dwellReleases: 3);
      }
      expect(_sample(l.finish())['dwl_rel'], 3);
    });

    test('a window where the guard never held reports nothing', () {
      final l = _started();
      _beats(l);
      expect(_sample(l.finish()).containsKey('dwl_rel'), isFalse);
    });
  });

  group('the three numbers that were missing', () {
    test('shadow_sphase buckets the SAME way as the live sphase', () {
      // Two histograms of "where in the beat" built on two rules are not a
      // comparison, and comparing them would be the category error the whole
      // shadow design exists to avoid (§13-e).
      final a = _started();
      _beats(a);
      a.logShadowFrame(mode: 'gridLock', epochId: 1);
      final b = _started();
      _beats(b);
      for (final p in <double>[0.0, 0.13, 0.49, 0.51, 0.87, 0.99]) {
        a.logShadowSwap(500, beatPhase: p);
        b.logSwapPhase(p);
      }
      expect(_sample(a.finish())['shadow_sphase'],
          _sample(b.finish())['sphase']);
    });

    test('a phase outside 0..1 is folded, not dropped or clamped', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowSwap(500, beatPhase: 1.25); // = 0.25
      l.logShadowSwap(500, beatPhase: -0.125); // = 0.875
      final s = _sample(l.finish());
      expect(s['shadow_sphase'], <int>[0, 0, 1, 0, 0, 0, 0, 1]);
    });

    test('no phase means no bucket — a missing beat is not bucket 0', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowSwap(500);
      final s = _sample(l.finish());
      expect(s.containsKey('shadow_sphase'), isFalse);
      expect(s['shadow_swaps'], 1, reason: 'the swap itself was dropped');
    });

    test('cap_lat is absent when the device never reported one', () {
      // Absence IS the reading: nothing upstream is latency-compensated, so
      // the fire lead is the only correction there is.
      final l = _started();
      _beats(l);
      expect(_sample(l.finish()).containsKey('cap_lat'), isFalse);
    });

    test('cap_lat carries the device value once it arrives', () {
      final l = _started();
      for (var i = 0; i < 5; i++) {
        l.sampleBeat(
            bpm: 120,
            isBeat: true,
            bpmConf: 0.8,
            clockState: 'locked',
            rms: 0.4,
            // The device reports a value, then stops reporting. The LAST
            // sample is the zero on purpose: the first version of this test
            // ended on 94.6, so dropping the guard changed nothing and the
            // test fell from nothing (§14.-1).
            captureLatencyMs: i == 2 ? 94.6 : 0.0);
      }
      expect(_sample(l.finish())['cap_lat'], 94.6,
          reason: 'a later zero erased a measured value');
    });

    test('shadow_mint separates a phase jump from an interval refinement', () {
      // Counted together, a harmless correction and a visible step are the same
      // number (§13.4 — an event without its own size).
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowMints(9, 2);
      expect(_sample(l.finish())['shadow_mint'],
          <String, int>{'n': 9, 'phase': 2});
    });

    test('shadow_mint reports zeros while the grid runs', () {
      final l = _started();
      _beats(l);
      l.logShadowFrame(mode: 'gridLock', epochId: 1);
      l.logShadowMints(0, 0);
      expect(_sample(l.finish())['shadow_mint'],
          <String, int>{'n': 0, 'phase': 0},
          reason: '"it never re-anchored" read as "the counter is missing"');
    });

    test('shadow_mint is absent when the grid never ran', () {
      final l = _started();
      _beats(l);
      l.logShadowMints(5, 1);
      expect(_sample(l.finish()).containsKey('shadow_mint'), isFalse);
    });
  });
}
