// SessionReport findings — bootstrap grace period (v1.3.0).
//
// Telemetry (2026-07) showed lock_lost findings firing almost exclusively at
// t=0–8 s while the detector warms up. The first 5 snapshots (10 s) are now
// excluded from lock_lost/freeze scanning. These tests pin that behavior:
// warmup-only noise produces NO finding, while a problem persisting past the
// grace window still produces one (starting at t_s ≥ 10). Other scanners
// (silence, bpm_jump, …) must remain un-graced.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/dsp_params.dart';
import 'package:crowd/core/session_report.dart';

/// One healthy 2-s snapshot.
Map<String, dynamic> snap({
  double searchingPct = 0.0,
  double freezePct = 0.0,
  double silentPct = 0.0,
  double bpm = 120.0,
  double rmsDb = -20.0,
}) =>
    {
      'searching_pct': searchingPct,
      'freeze_pct': freezePct,
      'silent_pct': silentPct,
      'bpm': bpm,
      'bpm_conf': 0.8,
      'locked_pct': 1.0 - searchingPct,
      'swap_count': 2,
      'rms': 0.1,
      'rms_db': rmsDb,
      'energy': 0.5,
    };

List<Map<String, dynamic>> findings(List<Map<String, dynamic>> snapshots) {
  final report = SessionReport.compute(
    snapshots: snapshots,
    beatEvents: const [],
    durationS: snapshots.length * 2,
    appVersion: '1.3.0',
    role: 'solo',
  );
  return List<Map<String, dynamic>>.from(report.data['findings'] as List);
}

List<Map<String, dynamic>> ofType(
        List<Map<String, dynamic>> f, String type) =>
    f.where((e) => e['type'] == type).toList();

void main() {
  group('bootstrap grace — lock_lost', () {
    test('searching only during the first 5 snapshots → no finding', () {
      final snapshots = [
        for (int i = 0; i < 5; i++) snap(searchingPct: 0.9), // warmup
        for (int i = 0; i < 25; i++) snap(),
      ];
      expect(ofType(findings(snapshots), 'lock_lost'), isEmpty);
    });

    test('searching persisting past the grace → finding at t_s = 10', () {
      final snapshots = [
        for (int i = 0; i < 8; i++) snap(searchingPct: 0.9), // 0–16 s
        for (int i = 0; i < 22; i++) snap(),
      ];
      final found = ofType(findings(snapshots), 'lock_lost');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 10.0,
          reason: 'run scan starts at snapshot 5, not 0');
      expect(found.first['dur_s'], 6.0); // snapshots 5,6,7
    });

    test('mid-session lock loss is unaffected by the grace', () {
      final snapshots = [
        for (int i = 0; i < 20; i++) snap(),
        for (int i = 0; i < 4; i++) snap(searchingPct: 0.9), // 40–48 s
        for (int i = 0; i < 6; i++) snap(),
      ];
      final found = ofType(findings(snapshots), 'lock_lost');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 40.0);
      expect(found.first['dur_s'], 8.0);
    });

    test('searching during silence or inter-track pause produces no lock_lost finding', () {
      final snapshots = [
        for (int i = 0; i < 10; i++) snap(),
        for (int i = 0; i < 8; i++) snap(searchingPct: 1.0, silentPct: 0.9, rmsDb: -50.0),
        for (int i = 0; i < 12; i++) snap(),
      ];
      expect(ofType(findings(snapshots), 'lock_lost'), isEmpty);
    });
  });

  group('freeze is not a finding', () {
    // freeze_pct is `bpm_conf < 0.28 && energy > 0.25 && clock != locked` —
    // the lock_lost condition, sliced differently, and it says nothing about
    // the screen. 2026-09-06…09-12: 33 freeze findings over 10 sessions with a
    // clean render pipeline throughout. Real visual stalls are swap_drought's.
    test('a whole session of freeze_pct produces no freeze finding', () {
      final snapshots = [for (int i = 0; i < 30; i++) snap(freezePct: 0.9)];
      expect(ofType(findings(snapshots), 'freeze'), isEmpty);
    });

    test('the raw field survives for plotting', () {
      final report = SessionReport.compute(
        snapshots: [for (int i = 0; i < 30; i++) snap(freezePct: 0.9)],
        beatEvents: const [],
        durationS: 60,
        appVersion: '1.5.2',
        role: 'solo',
      );
      final beat = report.data['beat'] as Map<String, dynamic>;
      expect(beat['freeze_pct'], closeTo(0.9, 0.001));
    });

    test('lock_lost still fires on its own condition', () {
      final snapshots = [
        for (int i = 0; i < 8; i++) snap(searchingPct: 0.9),
        for (int i = 0; i < 22; i++) snap(),
      ];
      expect(ofType(findings(snapshots), 'lock_lost'), hasLength(1));
    });
  });

  group('bootstrap grace anchors to first music, not session start', () {
    test('silent lead-in then warmup searching → grace shifts, no finding', () {
      final snapshots = [
        for (int i = 0; i < 4; i++) snap(silentPct: 0.95), // no music yet
        for (int i = 0; i < 5; i++) snap(searchingPct: 0.9), // warmup post-music
        for (int i = 0; i < 21; i++) snap(),
      ];
      // First active snapshot = index 4; grace covers 4..8 → warmup excluded.
      expect(ofType(findings(snapshots), 'lock_lost'), isEmpty);
    });

    test('searching persisting past the music-anchored grace still reports', () {
      final snapshots = [
        for (int i = 0; i < 4; i++) snap(silentPct: 0.95),
        for (int i = 0; i < 8; i++) snap(searchingPct: 0.9), // indices 4..11
        for (int i = 0; i < 18; i++) snap(),
      ];
      // First active = 4, grace end = 9; searching at 9,10,11 → finding.
      final found = ofType(findings(snapshots), 'lock_lost');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 18.0, // snapshot 9 × 2 s
          reason: 'grace anchored to first music window (idx 4) + 5');
      expect(found.first['dur_s'], 6.0); // snapshots 9,10,11
    });
  });

  group('other scanners keep scanning from t = 0', () {
    test('silence in the first snapshots still produces a finding', () {
      final snapshots = [
        for (int i = 0; i < 3; i++) snap(silentPct: 0.95),
        for (int i = 0; i < 27; i++) snap(),
      ];
      final found = ofType(findings(snapshots), 'silence');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 0.0);
    });

    test('bpm_jump in the first windows still produces a finding', () {
      final snapshots = [
        snap(bpm: 120.0),
        snap(bpm: 185.0), // +54% jump at t=2 s
        for (int i = 0; i < 28; i++) snap(bpm: 185.0),
      ];
      final found = ofType(findings(snapshots), 'bpm_jump');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 2.0);
      expect(found.first['sev'], 'high');
    });

    test('bpm_jump across silent window is ignored', () {
      final snapshots = [
        snap(bpm: 120.0),
        snap(bpm: 185.0, silentPct: 0.85), // jump during silence
        for (int i = 0; i < 28; i++) snap(bpm: 185.0),
      ];
      final found = ofType(findings(snapshots), 'bpm_jump');
      expect(found, isEmpty);
    });

    test('bpm_jump across quiet/acoustic pause (rms_db < -35) is ignored', () {
      final snapshots = [
        snap(bpm: 120.0),
        {...snap(bpm: 185.0), 'rms_db': -42.0}, // jump during quiet pause
        for (int i = 0; i < 28; i++) snap(bpm: 185.0),
      ];
      final found = ofType(findings(snapshots), 'bpm_jump');
      expect(found, isEmpty);
    });

    test('bpm_jump with octave multiple (2x) is classified as low severity', () {
      final snapshots = [
        snap(bpm: 75.0),
        snap(bpm: 150.0), // 2x octave shift
        for (int i = 0; i < 28; i++) snap(bpm: 150.0),
      ];
      final found = ofType(findings(snapshots), 'bpm_jump');
      expect(found, hasLength(1));
      expect(found.first['sev'], 'low');
      expect(found.first['cause'], contains('octave transition'));
    });

    test('bpm_jump immediately after silence (post-silence warmup) is ignored', () {
      final snapshots = [
        snap(bpm: 100.0),
        snap(bpm: 100.0, silentPct: 0.90, rmsDb: -45.0), // track gap silence (i-2)
        snap(bpm: 100.0), // first active window still holding old tempo (i-1)
        snap(bpm: 148.0), // new track locked (i)
        for (int i = 0; i < 20; i++) snap(bpm: 148.0),
      ];
      final found = ofType(findings(snapshots), 'bpm_jump');
      expect(found, isEmpty,
          reason: 'Track transition warmup after silence must not fire bpm_jump');
    });

    test('lock quality excludes silent windows so quiet idle time does not penalize effective_lock_pct', () {
      final snapshots = [
        for (int i = 0; i < 10; i++) snap(searchingPct: 0.0, silentPct: 0.0),
        for (int i = 0; i < 20; i++) snap(searchingPct: 1.0, silentPct: 0.95, rmsDb: -50.0),
      ];
      final report = SessionReport.compute(
        snapshots: snapshots,
        beatEvents: const [],
        durationS: snapshots.length * 2,
        appVersion: '1.7.0',
        role: 'solo',
      );
      final lock = report.data['lock'] as Map<String, dynamic>;
      expect(lock['effective_lock_pct'], 1.0);
      expect(lock['quality'], 'EXCELLENT');
    });
  });

  group('visual cadence section + score', () {
    Map<String, dynamic> window(double evS) => {
          'e': 'beat_sample',
          'ev_s': evS,
          'ev_beat': evS / 2.0,
          'gap_p50': (1000 / evS).round(),
          'gap_p05': 200,
          'cad_frac': 0.9,
          'off_p50': 55.0,
          'pulses': 10,
        };

    SessionReport report(List<Map<String, dynamic>>? events) =>
        SessionReport.compute(
          snapshots: [for (int i = 0; i < 30; i++) snap()],
          beatEvents: const [],
          durationS: 60,
          appVersion: '1.4.10',
          role: 'solo',
          sessionEvents: events,
        );

    test('no cadence data → empty section, score keeps the old split', () {
      final r = report(null);
      expect(r.data['visual'], isEmpty);
      expect(r.data['score'], report(const []).data['score']);
    });

    test('the section aggregates the beat_sample windows', () {
      final v = report([for (int i = 0; i < 6; i++) window(1.0)])
          .data['visual'] as Map<String, dynamic>;
      expect(v['ev_s'], 1.0);
      expect(v['gap_p50'], 1000);
      expect(v['cad_frac'], 0.9);
      expect(v['off_p50'], 55.0);
      expect(v['pulses'], 60);
      expect(v['windows'], 6);
    });

    test('a strobing session scores below one on the target rate', () {
      // 2.37 events/s is what 1.4.9 measured — 1.37 over the target, so the
      // whole 5-point cadence term is lost.
      final fast = report([for (int i = 0; i < 6; i++) window(2.37)]);
      final good = report([for (int i = 0; i < 6; i++) window(1.0)]);
      expect((good.data['score'] as int) - (fast.data['score'] as int), 5);
    });

    test('aggregates sgap, dropped_beats and block reasons', () {
      final evs = [
        {
          'e': 'beat_sample',
          'ev_s': 1.0,
          'sgap': [0, 2, 8, 2, 1, 0], // total 13, stride2=8, dropped=3 (2+1)
          'blocks': {'hd': 3, 'pg': 1},
        },
        {
          'e': 'beat_sample',
          'ev_s': 1.0,
          'sgap': [0, 1, 7, 1, 0, 0], // total 9, stride2=7, dropped=1
          'blocks': {'hd': 2, 'rf': 1},
        },
      ];
      final v = report(evs).data['visual'] as Map<String, dynamic>;
      expect(v['sgap'], [0, 3, 15, 3, 1, 0]);
      expect(v['sgap_total'], 22);
      expect(v['dropped_beats'], 4);
      expect(v['dropped_beats_pct'], 0.182);
      expect(v['stride2_pct'], 0.682);
      expect(v['blocks'], {'hd': 5, 'pg': 1, 'rf': 1});
      expect(v['top_block_reason'], 'hd');
    });

    test('emits cadence_drop finding when a window has dropped swaps', () {
      final evs = [
        {
          't': 12000,
          'e': 'beat_sample',
          'ev_s': 1.0,
          'sgap': [0, 1, 3, 3, 1, 0], // dropped = 4, total = 8 (50% dropped)
          'blocks': {'hd': 4},
        },
      ];
      final r = report(evs);
      final findings = (r.data['findings'] as List).cast<Map<String, dynamic>>();
      final drops = findings.where((f) => f['type'] == 'cadence_drop').toList();
      expect(drops, hasLength(1));
      expect(drops.first['t_s'], 12.0);
      expect(drops.first['sev'], 'high');
      expect((drops.first['data'] as Map)['dropped'], 4);
      expect(((drops.first['data'] as Map)['blocks'] as Map)['hd'], 4);
    });
  });

  group('good_ratio gate — scale-free anchor', () {
    // The native OSF is divided by a running max, so it measures contrast and
    // has no fixed scale. native_superflux_enabled arriving on 2026-09-12
    // rescaled it wholesale: beat-OSF p50 0.59 -> 0.41 with p90 unchanged at
    // ~0.99 (contrast IMPROVED), while the absolute gate scored the session
    // 0.40 -> 0.25. sr_osf_gate_rel_k anchors the gate to the session's own
    // median adaptive threshold, which rides the same rescaling.
    tearDown(DspParams.srOsfGateRelK.resetOverride);

    List<Map<String, dynamic>> beats(List<double> osf) =>
        [for (final v in osf) {'osf': v}];

    List<Map<String, dynamic>> snaps(double gateEff) => [
          for (int i = 0; i < 30; i++)
            {...snap(), 'osf_gate_eff': gateEff, 'bass_ratio_avg': 0.30}
        ];

    Map<String, dynamic> beat({
      required double gateEff,
      required List<double> osf,
      double? relK,
    }) {
      if (relK != null) DspParams.srOsfGateRelK.setOverride(relK);
      final r = SessionReport.compute(
        snapshots: snaps(gateEff),
        beatEvents: beats(osf),
        durationS: 60,
        appVersion: '1.5.2',
        role: 'solo',
      );
      return r.data['beat'] as Map<String, dynamic>;
    }

    // Same detector quality either side of the rescale: every beat sits at
    // 1.2x the running threshold. The old gate cannot see that.
    const preScale  = [0.66, 0.72, 0.78, 0.84];   // gate_eff 0.55
    const postScale = [0.36, 0.39, 0.42, 0.46];   // gate_eff 0.30

    test('off (default) — the absolute gate reports the rescale as a drop', () {
      final pre  = beat(gateEff: 0.55, osf: preScale);
      final post = beat(gateEff: 0.30, osf: postScale);
      expect(pre['good_ratio'], 1.0);
      expect(post['good_ratio'], 0.0, reason: 'all four below the 0.62 gate');
      expect(pre['good_gate'], 0.62);
    });

    test('k = 1.0 — the same quality reads the same on both scales', () {
      final pre  = beat(gateEff: 0.55, osf: preScale,  relK: 1.0);
      final post = beat(gateEff: 0.30, osf: postScale, relK: 1.0);
      expect(pre['good_ratio'], post['good_ratio']);
      expect(pre['good_ratio'], 1.0);
      expect(pre['good_gate'], 0.55);
      expect(post['good_gate'], 0.3);
    });

    test('k still discriminates — beats under the threshold stay bad', () {
      final b = beat(
          gateEff: 0.30, osf: const [0.20, 0.25, 0.42, 0.46], relK: 1.0);
      expect(b['good_ratio'], 0.5);
    });

    test('k scales the gate', () {
      // 0.35 clears 1.0x the threshold but not 1.2x; the rest clear both.
      const osf = [0.35, 0.39, 0.42, 0.46];
      expect(beat(gateEff: 0.30, osf: osf, relK: 1.0)['good_ratio'], 1.0);
      final strict = beat(gateEff: 0.30, osf: osf, relK: 1.2);
      expect(strict['good_gate'], closeTo(0.36, 1e-9));
      expect(strict['good_ratio'], 0.75);
    });

    test('no adaptive threshold (iOS) falls back to the absolute gate', () {
      final b = beat(gateEff: 0.0, osf: preScale, relK: 1.0);
      expect(b['good_gate'], 0.62);
      expect(b['good_ratio'], 1.0);
    });

    test('out-of-range k is clamped, never disabling the gate by accident', () {
      DspParams.srOsfGateRelK.setOverride(99.0);
      expect(DspParams.srOsfGateRelK.value, 3.0);
      DspParams.srOsfGateRelK.setOverride(-5.0);
      expect(DspParams.srOsfGateRelK.value, 0.0);
    });
  });

  group('effective lock credit for drifting', () {
    test('drifting state receives 0.5 effective lock credit in lock quality and score', () {
      // 100% drifting, 0% locked
      final driftingReport = SessionReport.compute(
        snapshots: [
          for (int i = 0; i < 10; i++)
            {
              'searching_pct': 0.0,
              'freeze_pct': 0.0,
              'silent_pct': 0.0,
              'bpm': 120.0,
              'bpm_conf': 0.8,
              'locked_pct': 0.0,
              'drifting_pct': 1.0,
              'swap_count': 2,
              'rms': 0.1,
              'rms_db': -20.0,
              'energy': 0.5,
            },
        ],
        beatEvents: const [],
        durationS: 20,
        appVersion: '1.6.10',
        role: 'solo',
      );

      final lock = driftingReport.data['lock'] as Map<String, dynamic>;
      expect(lock['locked_pct'], 0.0);
      expect(lock['drifting_pct'], 1.0);
      expect(lock['effective_lock_pct'], 0.5);
      expect(lock['quality'], 'FAIR', reason: '0.5 effective lock is >= 0.30 FAIR');
      expect((driftingReport.data['score'] as int) > 0, isTrue);
    });

    test('Issue 50: ignores low-confidence bpm_jump (< 0.40) and grades 1-window lock_lost as low', () {
      final r = SessionReport.compute(
        snapshots: [
          for (var i = 0; i < 6; i++)
            {
              't_s': i * 2,
              'locked_pct': 0.8,
              'searching_pct': 0.0,
              'silent_pct': 0.0,
              'rms_db': -18.0,
              'bpm': 120.0,
              'bpm_conf': 0.8,
              'swap_count': 4,
              'energy': 0.5,
            },
          // Snapshot 6 (t = 12s, after graceStart=5): 1 window of searching + low-conf BPM jump
          {
            't_s': 12,
            'locked_pct': 0.1,
            'searching_pct': 0.8,
            'silent_pct': 0.0,
            'rms_db': -18.0,
            'bpm': 82.0,
            'bpm_conf': 0.25,
            'swap_count': 2,
            'energy': 0.4,
          },
          {
            't_s': 14,
            'locked_pct': 0.8,
            'searching_pct': 0.0,
            'silent_pct': 0.0,
            'rms_db': -18.0,
            'bpm': 120.0,
            'bpm_conf': 0.8,
            'swap_count': 4,
            'energy': 0.5,
          },
        ],
        beatEvents: const [],
        durationS: 16,
        appVersion: '1.7.0',
        role: 'solo',
      );

      final findings = (r.data['findings'] as List).cast<Map<String, dynamic>>();
      expect(findings.where((f) => f['type'] == 'bpm_jump'), isEmpty,
          reason: 'Low-confidence (bpm_conf < 0.40) BPM jump must be ignored');
      final lockLost = findings.where((f) => f['type'] == 'lock_lost').toList();
      expect(lockLost, hasLength(1));
      expect(lockLost.first['sev'], 'low',
          reason: 'A single 2s searching window must be graded low, not mid');
    });
  });

  group('power and battery telemetry in SessionReport', () {
    test('charging session suppresses drain_pct_hr', () {
      final r = SessionReport.compute(
        snapshots: const [],
        beatEvents: const [],
        durationS: 120,
        appVersion: '1.7.0',
        role: 'solo',
        batteryStart: 0.50,
        batteryEnd: 0.52,
        isChargingSeen: true,
        pluggedType: 'ac',
        batteryCurrentAvgMa: 450.0,
      );
      final power = r.data['power'] as Map<String, dynamic>;
      expect(power['is_charging'], isTrue);
      expect(power['plugged_type'], 'ac');
      expect(power['drain_pct_hr'], isNull,
          reason: 'Charging sessions must never produce a misleading drain rate');
      expect(power['current_avg_ma'], 450.0);
    });

    test('discharging session calculates drain_pct_hr and exports details', () {
      final r = SessionReport.compute(
        snapshots: const [],
        beatEvents: const [],
        durationS: 3600,
        appVersion: '1.7.0',
        role: 'solo',
        batteryStart: 0.80,
        batteryEnd: 0.70,
        isChargingSeen: false,
        pluggedType: 'none',
        batteryCurrentAvgMa: -420.5,
        batteryTempStartC: 28.5,
        batteryTempPeakC: 34.2,
        batteryVoltageMv: 3950,
        batteryChargeStartMah: 4000.0,
        batteryChargeEndMah: 3500.0,
        batteryCapacityMah: 5000.0,
      );
      final power = r.data['power'] as Map<String, dynamic>;
      expect(power['is_charging'], isFalse);
      expect(power['plugged_type'], 'none');
      expect(power['drain_pct_hr'], 10.0);
      expect(power['current_avg_ma'], -420.5);
      expect(power['temp_start_c'], 28.5);
      expect(power['temp_peak_c'], 34.2);
      expect(power['voltage_mv'], 3950);
      expect(power['charge_start_mah'], 4000.0);
      expect(power['charge_end_mah'], 3500.0);
      expect(power['capacity_mah'], 5000.0);
    });
  });

  group('Issue 64 commercial score penalties', () {
    test('dropped_beats_pct > 5% reduces score when sgap_total >= 5', () {
      final baseSnaps = [
        for (var i = 0; i < 4; i++)
          {
            't_s': i * 2,
            'locked_pct': 1.0,
            'searching_pct': 0.0,
            'silent_pct': 0.0,
            'bpm': 120.0,
            'bpm_conf': 0.9,
            'is_beat_pct': 0.2,
          },
      ];
      final clean = SessionReport.compute(
        snapshots: baseSnaps,
        beatEvents: const [],
        sessionEvents: [
          {
            't': 10000,
            'e': 'beat_sample',
            'ev_s': 1.0,
            'sgap': [0, 0, 10, 0, 0, 0],
          },
        ],
        durationS: 10,
        appVersion: '1.7.1',
        role: 'solo',
      );
      final dropped = SessionReport.compute(
        snapshots: baseSnaps,
        beatEvents: const [],
        sessionEvents: [
          {
            't': 10000,
            'e': 'beat_sample',
            'ev_s': 1.0,
            'sgap': [0, 0, 5, 5, 0, 0], // 50% dropped
          },
        ],
        durationS: 10,
        appVersion: '1.7.1',
        role: 'solo',
      );
      expect(
        (dropped.data['score'] as int),
        lessThan(clean.data['score'] as int),
      );
    });

    test('non-octave bpm_jump findings >= 3 reduce score', () {
      final jumpSnaps = [
        for (var i = 0; i < 8; i++)
          {
            't_s': i * 2,
            'locked_pct': 1.0,
            'searching_pct': 0.0,
            'silent_pct': 0.0,
            'rms_db': -15.0,
            'bpm': i.isEven ? 120.0 : 155.0, // >= 25% non-octave jumps
            'bpm_conf': 0.9,
          },
      ];
      final steadySnaps = [
        for (var i = 0; i < 8; i++)
          {
            't_s': i * 2,
            'locked_pct': 1.0,
            'searching_pct': 0.0,
            'silent_pct': 0.0,
            'rms_db': -15.0,
            'bpm': 120.0,
            'bpm_conf': 0.9,
          },
      ];
      final steady = SessionReport.compute(
        snapshots: steadySnaps,
        beatEvents: const [],
        durationS: 16,
        appVersion: '1.7.1',
        role: 'solo',
      );
      final jumping = SessionReport.compute(
        snapshots: jumpSnaps,
        beatEvents: const [],
        durationS: 16,
        appVersion: '1.7.1',
        role: 'solo',
      );
      expect(
        (jumping.data['score'] as int),
        lessThan(steady.data['score'] as int),
      );
    });
  });

  group('Issue 65 human-readable checks and config conflict detector', () {
    test('checks report fail on high dropped_beats_pct and identify top_blocker', () {
      final r = SessionReport.compute(
        snapshots: [
          for (var i = 0; i < 4; i++)
            {
              't_s': i * 2,
              'locked_pct': 0.9,
              'searching_pct': 0.0,
              'silent_pct': 0.0,
              'bpm': 120.0,
              'bpm_conf': 0.9,
            },
        ],
        beatEvents: const [],
        sessionEvents: [
          {
            't': 10000,
            'e': 'beat_sample',
            'ev_s': 0.8,
            'sgap': [0, 0, 4, 4, 0, 0], // 50% dropped
            'blocks': {'b_gap': 6, 'hd': 1},
          },
        ],
        durationS: 10,
        appVersion: '1.7.1',
        role: 'solo',
      );
      final checks = (r.data['checks'] as List).cast<Map<String, dynamic>>();
      final rhythm = checks.firstWhere((c) => c['id'] == 'rhythm');
      expect(rhythm['status'], 'fail');
      expect(rhythm['top_blocker'], 'b_gap');
      expect((rhythm['summary'] as String), contains('b_gap'));
    });

    test('detectConfigConflicts catches conflicting parameter combinations', () {
      final badCfg = <String, dynamic>{
        'bl_prefer_stride_2': 1.0,
        'se_density_cadence': 1.0,
        'calm_enabled': 0.0,
        'calm_energy_thresh': 0.35,
        'brt_decay_enabled': 1.0,
        'brt_env': 1.0,
        'bl_accent_cadence': 1.0,
        'vsg_enabled': 1.0,
        'vocal_filter_enabled': 1.0,
        'bex_hold_max_ms': 20000.0,
        'aa_tempo_dwell_enabled': 1.0,
        'aa_dwell_bypass_conf': 0.95,
      };
      final warnings = SessionReport.detectConfigConflicts(badCfg);
      final codes = warnings.map((w) => w['code']).toSet();
      expect(
        codes,
        containsAll([
          'stride_conflict',
          'calm_without_pulse_state',
          'brightness_override',
          'accent_cadence_active',
          'double_vocal_suppression',
          'bex_hold_too_long',
          'unreachable_dwell_bypass',
        ]),
      );

      final cleanCfg = <String, dynamic>{
        'bl_prefer_stride_2': 0.0,
        'se_density_cadence': 1.0,
        'calm_enabled': 1.0,
        'calm_energy_thresh': 0.0,
        'brt_decay_enabled': 0.0,
        'brt_env': 1.0,
        'bl_accent_cadence': 0.0,
        'vsg_enabled': 0.0,
        'vocal_filter_enabled': 1.0,
        'bex_hold_max_ms': 4000.0,
        'aa_tempo_dwell_enabled': 1.0,
        'aa_dwell_bypass_conf': 0.78,
      };
      expect(SessionReport.detectConfigConflicts(cleanCfg), isEmpty);
    });

    test('consistency check flags frequent mid-song stride changes and calm toggles', () {
      final r = SessionReport.compute(
        snapshots: [
          for (var i = 0; i < 4; i++)
            {
              't_s': i * 2,
              'locked_pct': 0.95,
              'searching_pct': 0.0,
              'silent_pct': 0.0,
              'bpm': 125.0,
              'bpm_conf': 0.9,
            },
        ],
        beatEvents: const [],
        sessionEvents: [
          for (var i = 0; i < 9; i++)
            {'t': i * 1000, 'e': 'sl_stride_chg', 'from': 1, 'to': 2},
          {
            't': 10000,
            'e': 'beat_sample',
            'ev_s': 1.0,
            'sgap': [0, 10, 10, 2, 10, 0],
          },
        ],
        durationS: 10,
        appVersion: '1.7.2',
        role: 'solo',
      );
      final checks = (r.data['checks'] as List).cast<Map<String, dynamic>>();
      final consistency = checks.firstWhere((c) => c['id'] == 'consistency');
      expect(consistency['status'], 'fail');
      expect((r.data['visual'] as Map)['stride_changes'], 9);
    });

    test('swp_rf/rfp are excluded from top_block_reason and long sessions scale consistency', () {
      // Simulate a 60-minute session (1800 active 2-s snapshots) with 95% stride 2
      // and 31 stride transitions (0.52/min) + 1052 swp_rf pulse blocks.
      final r = SessionReport.compute(
        snapshots: [
          for (var i = 0; i < 1800; i++)
            {
              't_s': i * 2,
              'locked_pct': 0.99,
              'searching_pct': 0.0,
              'silent_pct': 0.0,
              'bpm': 125.0,
              'bpm_conf': 0.9,
            },
        ],
        beatEvents: const [],
        sessionEvents: [
          for (var i = 0; i < 31; i++)
            {'t': i * 60000, 'e': 'sl_stride_chg', 'from': 1, 'to': 2},
          {
            't': 3600000,
            'e': 'beat_sample',
            'ev_s': 2.2,
            'sgap': [0, 32, 2743, 69, 18, 22],
            'blocks': {'swp_rf': 1052, 'b_gap': 69, 'hd': 32},
          },
        ],
        durationS: 3600,
        appVersion: '1.7.2',
        role: 'solo',
      );
      final vis = r.data['visual'] as Map<String, dynamic>;
      expect(vis['top_block_reason'], 'b_gap',
          reason: 'Pulse-only swp_rf must never mask real colour swap blockers');
      final checks = (r.data['checks'] as List).cast<Map<String, dynamic>>();
      final consistency = checks.firstWhere((c) => c['id'] == 'consistency');
      expect(consistency['status'], 'ok',
          reason: '95% stride-2 with 0.52/min transitions over 60 min is healthy');
    });

    test('appHealth is embedded and upgrades system check when radio/UI degrade', () {
      final base = SessionReport.compute(
        snapshots: [
          {'t_s': 0, 'locked_pct': 0.95, 'searching_pct': 0.0, 'silent_pct': 0.0},
        ],
        beatEvents: const [],
        durationS: 30,
        appVersion: '1.7.2',
        role: 'solo',
      );
      expect(base.data.containsKey('app_health'), isFalse);
      final baseSys = (base.data['checks'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((c) => c['id'] == 'system');
      expect(baseSys['status'], 'ok');

      final degraded = SessionReport.compute(
        snapshots: [
          {'t_s': 0, 'locked_pct': 0.95, 'searching_pct': 0.0, 'silent_pct': 0.0},
        ],
        beatEvents: const [],
        durationS: 30,
        appVersion: '1.7.2',
        role: 'solo',
        appHealth: {
          'v': 1,
          'cold_start_ms': 4500,
          'ui_frames': 120,
          'ui_p95_ms': 44.0,
          'ui_jank_pct': 22.5,
          'ui_degraded': true,
          'radio_degraded': true,
          'probes': {
            'ble': {'calls': 2, 'errs': 2, 'breaker_trips': 1, 'max_ms': 620},
          },
        },
      );
      expect(degraded.data['app_health'], isA<Map<String, dynamic>>());
      final degSys = (degraded.data['checks'] as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((c) => c['id'] == 'system');
      expect(degSys['status'], 'warn');
      expect(degSys['summary'], contains('Wi-Fi/BLE'));
      expect(degSys['summary'], contains('domačega UI'));
      expect(degSys['summary'], contains('4500 ms'));
    });

    test('coalesces split-2s-window 2x octave transitions into one low-sev finding', () {
      final r = SessionReport.compute(
        snapshots: [
          {'t_s': 0, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 90.0, 'bpm_conf': 0.8},
          {'t_s': 2, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 135.0, 'bpm_conf': 0.8},
          {'t_s': 4, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 180.0, 'bpm_conf': 0.8},
          {'t_s': 6, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 180.0, 'bpm_conf': 0.8},
          {'t_s': 8, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 135.0, 'bpm_conf': 0.8},
          {'t_s': 10, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 90.0, 'bpm_conf': 0.8},
          // Real non-octave step jump: 90 -> 125 -> 125
          {'t_s': 12, 'silent_pct': 0.0, 'rms_db': -18.0, 'bpm': 125.0, 'bpm_conf': 0.8},
        ],
        beatEvents: const [],
        durationS: 14,
        appVersion: '1.7.2',
        role: 'solo',
      );
      final jumps = (r.data['findings'] as List)
          .cast<Map<String, dynamic>>()
          .where((f) => f['type'] == 'bpm_jump')
          .toList();
      expect(jumps.length, 3);
      expect(jumps[0]['sev'], 'low');
      expect(jumps[0]['data'], {'from': 90.0, 'to': 180.0});
      expect(jumps[1]['sev'], 'low');
      expect(jumps[1]['data'], {'from': 180.0, 'to': 90.0});
      expect(jumps[2]['sev'], isNot('low'));
      expect(jumps[2]['data'], {'from': 90.0, 'to': 125.0});
    });
  });
}
