import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:crowd/audio/latency_calibration.dart';

/// 12 clicks at the native spacing (380 + i*55 mod 165 ms), 500 ms pre-roll.
List<double> _clickTrain() {
  final out = <double>[];
  var t = 500.0;
  for (var i = 0; i < 12; i++) {
    out.add(t);
    t += 380 + (i * 55) % 165;
  }
  return out;
}

void main() {
  group('LatencyCalibrationStats.matchLatencies', () {
    test('clean run recovers the true lag for every click', () {
      final clicks = _clickTrain();
      final onsets = clicks.map((c) => c + 62.0).toList();
      final m = LatencyCalibrationStats.matchLatencies(clicks, onsets);
      expect(m.length, 12);
      expect(m.every((v) => (v - 62.0).abs() < 0.001), isTrue);
    });

    test('a missed click does not mispair everything after it', () {
      // This is the failure that produced 254 ms ± 81 ms in the field: the old
      // greedy walk paired onset k with click k+1 once a click went missing.
      final clicks = _clickTrain();
      final onsets = <double>[];
      for (var i = 0; i < clicks.length; i++) {
        if (i == 2 || i == 7) continue; // two clicks never heard
        onsets.add(clicks[i] + 62.0);
      }
      final m = LatencyCalibrationStats.matchLatencies(clicks, onsets);
      expect(m.length, 10);
      expect(m.every((v) => (v - 62.0).abs() < 0.001), isTrue);
      final s = LatencyCalibrationStats.fromSamples(m, played: 12);
      expect(s.ok, isTrue);
      expect(s.medianMs, closeTo(62.0, 0.1));
      expect(s.spreadMs, lessThan(1.0));
    });

    test('stray noise bursts never win the consensus', () {
      final clicks = _clickTrain();
      final onsets = clicks.map((c) => c + 62.0).toList()
        ..addAll([700.0, 1500.0, 2600.0, 4100.0]);
      final m = LatencyCalibrationStats.matchLatencies(clicks, onsets);
      expect(m.length, 12);
      expect(m.every((v) => (v - 62.0).abs() < 0.001), isTrue);
    });

    test('a peak straddling a bin edge is still found', () {
      final clicks = _clickTrain();
      final onsets = clicks.map((c) => c + 60.0).toList(); // exactly on 5 ms
      final m = LatencyCalibrationStats.matchLatencies(clicks, onsets);
      expect(m.length, 12);
    });

    test('an aliased pairing cannot reach the minimum click count', () {
      final clicks = _clickTrain();
      // Every onset sits BEFORE its click, so the only pairings left are with
      // the previous click — an alias at spacing − 50 ms. The jittered spacing
      // means those deltas do not agree with each other, so at most the four
      // 380 ms gaps line up and the quality gate refuses the run.
      final onsets = clicks.map((c) => c - 50.0).toList();
      final m = LatencyCalibrationStats.matchLatencies(clicks, onsets);
      expect(m.length, lessThan(6));
      expect(
        LatencyCalibrationStats.fromSamples(m, played: 12).ok,
        isFalse,
      );
    });
  });

  group('LatencyCalibrationStats.rawDeltas', () {
    test('a real lag shows as agreeing numbers', () {
      final clicks = _clickTrain();
      final onsets = clicks.map((c) => c + 62.0).toList();
      expect(
        LatencyCalibrationStats.rawDeltas(clicks, onsets),
        'o=12 d=62,62,62,62,62,62,62,62,62,62,62,62',
      );
    });

    test('a deaf mic shows as a short onset list', () {
      expect(
        LatencyCalibrationStats.rawDeltas(_clickTrain(), const []),
        'c=12 o=0',
      );
    });
  });

  group('LatencyCalibrationStats.fromSamples', () {
    test('clean run: tight samples accepted, median correct', () {
      final samples = [61.0, 63.0, 62.0, 60.0, 64.0, 62.5, 61.5, 63.5, 62.0, 61.0, 63.0, 62.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 12);
      expect(s.medianMs, closeTo(62.0, 0.5));
      expect(s.spreadMs, lessThan(5.0));
    });

    test('echo outlier is rejected without shifting the median', () {
      final samples = [61.0, 63.0, 62.0, 60.0, 64.0, 62.5, 61.5, 63.5, 62.0, 61.0, 63.0, 262.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 11);
      expect(s.medianMs, closeTo(62.0, 1.0));
    });

    test('too few detections fails quality gate', () {
      final s = LatencyCalibrationStats.fromSamples(
        [60.0, 61.0, 62.0, 63.0, 64.0],
        played: 12,
      );
      expect(s.ok, isFalse);
      expect(s.kept, 5);
    });

    test('wide scatter (noisy room) fails quality gate', () {
      final samples = [20.0, 80.0, 140.0, 45.0, 200.0, 95.0, 160.0, 30.0, 110.0, 70.0, 180.0, 55.0];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isFalse);
    });

    test('offsetMs subtracts the HAL estimate when available', () {
      final samples = List<double>.filled(10, 90.0);
      final s = LatencyCalibrationStats.fromSamples(
        samples,
        played: 12,
        halLatencyMs: 35.0,
      );
      expect(s.ok, isTrue);
      expect(s.offsetMs, closeTo(55.0, 0.1));
    });

    test('offsetMs equals the full median when HAL is unavailable', () {
      final samples = List<double>.filled(10, 90.0);
      final s = LatencyCalibrationStats.fromSamples(
        samples,
        played: 12,
        halLatencyMs: -1.0,
      );
      expect(s.offsetMs, closeTo(90.0, 0.1));
    });

    test('non-finite and out-of-range samples are dropped up front', () {
      final samples = [
        double.nan, double.infinity, -20.0, 600.0,
        61.0, 62.0, 63.0, 62.0, 61.5, 62.5,
      ];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isTrue);
      expect(s.kept, 6);
      expect(s.medianMs, closeTo(62.0, 0.5));
    });

    test('a passing run carries no reason and no override offer', () {
      final s = LatencyCalibrationStats.fromSamples(
        List<double>.filled(10, 62.0),
        played: 12,
      );
      expect(s.ok, isTrue);
      expect(s.reason, isEmpty);
      expect(s.spreadOnlyFailure, isFalse);
    });

    test('spread-only failure names the gate and stays savable', () {
      // 10/12 detected, median a plausible 62 ms, but the clicks disagree by
      // far more than 15 ms — the exact field case that read "Rejected" with
      // no way to tell which gate had failed.
      final samples = [
        40.0, 45.0, 50.0, 55.0, 60.0, 64.0, 70.0, 75.0, 80.0, 85.0,
      ];
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      expect(s.ok, isFalse);
      expect(s.spreadOnlyFailure, isTrue);
      expect(s.kept, 10);
      expect(s.reason, contains('disagree'));
      expect(s.medianMs, closeTo(62.0, 1.0));
    });

    test('too few detections is not offered as a manual save', () {
      final s = LatencyCalibrationStats.fromSamples(
        [60.0, 61.0, 62.0],
        played: 12,
      );
      expect(s.ok, isFalse);
      expect(s.spreadOnlyFailure, isFalse);
      expect(s.reason, contains('3/12'));
    });

    test('implausibly small median (<5 ms) is rejected', () {
      final samples = List<double>.filled(10, 3.5);
      final s = LatencyCalibrationStats.fromSamples(samples, played: 12);
      // 3.5 ms is faster than any real speaker->mic->app path, so the
      // quality gate (median >= 5 ms) must refuse to trust the run.
      expect(s.ok, isFalse);
      expect(s.spreadOnlyFailure, isFalse);
      expect(s.reason, contains('plausible'));
    });
  });

  group('latencyCalFailureOf', () {
    test('every route code maps to the headset advice', () {
      for (final r in const [
        'route_bluetoothA2DP',
        'route_bluetoothSCO',
        'route_bluetoothLE',
        'route_wiredHeadset',
        'route_wiredHeadphones',
      ]) {
        expect(latencyCalFailureOf(r), LatencyCalFailure.headset, reason: r);
      }
    });

    test('preflight refusals each get their own cause', () {
      expect(latencyCalFailureOf('music_playing'),
          LatencyCalFailure.musicPlaying);
      expect(latencyCalFailureOf('volume_locked'),
          LatencyCalFailure.volumeLocked);
      expect(latencyCalFailureOf('room_loud'), LatencyCalFailure.roomLoud);
      expect(latencyCalFailureOf('no_signal'), LatencyCalFailure.noSignal);
      expect(latencyCalFailureOf('BUSY'), LatencyCalFailure.showRunning);
    });

    test('all three mic codes collapse to one sentence', () {
      for (final c in const ['mic_init', 'mic_start', 'mic_rate']) {
        expect(latencyCalFailureOf(c), LatencyCalFailure.micBusy, reason: c);
      }
    });

    test('measurement-side failures stay unknown, not mis-blamed on the room',
        () {
      // These happen AFTER the preflight passed, so blaming the room or the
      // volume would send the user to fix something that is already fine.
      for (final c in const [
        'track_init',
        'track_write',
        'capture_short',
        'no_track_timestamp',
        'exception',
        '',
        'route',
        'unsupported',
      ]) {
        expect(latencyCalFailureOf(c), LatencyCalFailure.unknown, reason: c);
      }
    });

    test('surrounding whitespace does not change the cause', () {
      expect(latencyCalFailureOf('  room_loud '), LatencyCalFailure.roomLoud);
    });
  });

  group('LatencyCalibrationStore round trip', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('a saved run comes back with the numbers the page explains it with',
        () async {
      final stats = LatencyCalibrationStats.fromSamples(
        List<double>.filled(11, 214.0),
        played: 12,
        detected: 12,
        halLatencyMs: 78.0,
        noiseDbfs: -41.0,
      );
      expect(stats.ok, isTrue);
      await LatencyCalibrationStore.save(stats);
      final back = await LatencyCalibrationStore.loadSummary();
      expect(back, isNotNull);
      expect(back!.offsetMs, closeTo(214.0 - 78.0, 0.01));
      expect(back.medianMs, closeTo(214.0, 0.01));
      expect(back.halMs, closeTo(78.0, 0.01));
      expect(back.kept, 11);
      expect(back.played, 12);
      expect(back.noiseDbfs, closeTo(-41.0, 0.01));
    });

    test('nothing stored reads as null, not as a zero measurement', () async {
      expect(await LatencyCalibrationStore.loadSummary(), isNull);
      expect(await LatencyCalibrationStore.loadOffsetMs(), 0);
    });

    test('a stored run missing the newer fields still loads', () async {
      // Rows written by an older build have no `played` or `noiseDbfs`; the
      // page must show the correction and simply skip the tones line.
      SharedPreferences.setMockInitialValues({
        'latency_cal_v1': '{"offsetMs":136.0,"spreadMs":2.0}',
      });
      final back = await LatencyCalibrationStore.loadSummary();
      expect(back!.offsetMs, closeTo(136.0, 0.01));
      expect(back.played, 0);
      expect(back.noiseDbfs, 0);
      expect(back.medianMs, -1);
    });
  });
}
