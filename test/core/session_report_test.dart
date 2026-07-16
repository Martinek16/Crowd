// SessionReport findings — bootstrap grace period (v1.3.0).
//
// Telemetry (2026-07) showed lock_lost findings firing almost exclusively at
// t=0–8 s while the detector warms up. The first 5 snapshots (10 s) are now
// excluded from lock_lost/freeze scanning. These tests pin that behavior:
// warmup-only noise produces NO finding, while a problem persisting past the
// grace window still produces one (starting at t_s ≥ 10). Other scanners
// (silence, bpm_jump, …) must remain un-graced.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/session_report.dart';

/// One healthy 2-s snapshot.
Map<String, dynamic> snap({
  double searchingPct = 0.0,
  double freezePct = 0.0,
  double silentPct = 0.0,
  double bpm = 120.0,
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
      'rms_db': -20.0,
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
  });

  group('bootstrap grace — freeze', () {
    test('freeze only during warmup → no finding', () {
      final snapshots = [
        for (int i = 0; i < 5; i++) snap(freezePct: 0.8),
        for (int i = 0; i < 25; i++) snap(),
      ];
      expect(ofType(findings(snapshots), 'freeze'), isEmpty);
    });

    test('freeze persisting past the grace still reports', () {
      final snapshots = [
        for (int i = 0; i < 7; i++) snap(freezePct: 0.8),
        for (int i = 0; i < 23; i++) snap(),
      ];
      final found = ofType(findings(snapshots), 'freeze');
      expect(found, hasLength(1));
      expect(found.first['t_s'], 10.0);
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
    });
  });
}
