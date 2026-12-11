// issue-106: AcousticLag — written to break it: jitter, off-beat material,
// stale or unlocked references, a clock offset, lags near the wrap point.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/acoustic_lag.dart';

/// Simulates a guest whose clock is [offsetMs] behind the host's, hearing each
/// host beat [lagMs] later (± [jitterMs]), with optional off-beat onsets.
/// Returns the module after [seconds] of 10 ms frames.
AcousticLag run({
  required double lagMs,
  double bpm = 120,
  double jitterMs = 0,
  double offsetMs = 1234,
  bool offbeats = false,
  bool locked = true,
  int refEveryMs = 33,
  bool refStale = false,
  int seconds = 40,
  Map<String, dynamic>? cfg,
  int seed = 1,
}) {
  final rnd = Random(seed);
  final lag = AcousticLag()
    ..applyRemoteConfig(cfg ?? {'alag_enabled': 1});
  final beatMs = 60000 / bpm;
  // Onset instants in LOCAL time.
  final onsets = <int>[];
  for (var k = 1; k * beatMs < seconds * 1000; k++) {
    final hostBeat = k * beatMs;
    final j = jitterMs == 0 ? 0 : (rnd.nextDouble() * 2 - 1) * jitterMs;
    onsets.add((hostBeat + lagMs + j - offsetMs).round());
    if (offbeats) onsets.add((hostBeat + beatMs / 2 - offsetMs).round());
  }
  onsets.sort();
  var oi = 0;
  final startLocal = (-offsetMs).round();
  for (var t = startLocal; t < startLocal + seconds * 1000; t += 10) {
    final hostNow = t + offsetMs;
    if (!refStale && (t - startLocal) % refEveryMs < 10) {
      final next = (hostNow / beatMs).ceil() * beatMs;
      lag.onHostReference(
        hostNextBeatMs: next,
        beatMs: beatMs,
        localRecvMs: t,
        locked: locked,
      );
    }
    if (refStale && t == startLocal) {
      lag.onHostReference(
        hostNextBeatMs: beatMs,
        beatMs: beatMs,
        localRecvMs: t,
        locked: true,
      );
    }
    var onset = 0.1 + rnd.nextDouble() * 0.05;
    while (oi < onsets.length && onsets[oi] < t - 10) {
      oi++;
    }
    if (oi < onsets.length && (onsets[oi] - t).abs() < 10) onset = 1.0;
    lag.onFrame(localMs: t, hostMs: hostNow, onset: onset);
  }
  return lag;
}

void main() {
  test('recovers a 50 ms lag within 5 ms despite ±15 ms jitter', () {
    final l = run(lagMs: 50, jitterMs: 15);
    expect(l.sampleCount, greaterThan(30));
    expect(l.medianMs!, closeTo(50, 5));
    expect(l.iqrMs!, lessThan(25));
  });

  test('negative lag (guest closer than the host) keeps its sign', () {
    final l = run(lagMs: -20, jitterMs: 5);
    expect(l.medianMs!, closeTo(-20, 5));
  });

  test('the clock offset cancels: same answer for any offset', () {
    final a = run(lagMs: 30, offsetMs: 0);
    final b = run(lagMs: 30, offsetMs: 987654);
    expect(a.medianMs!, closeTo(b.medianMs!, 1));
  });

  test('off-beat onsets are dropped, not averaged in', () {
    final l = run(lagMs: 40, offbeats: true, jitterMs: 5);
    expect(l.medianMs!, closeTo(40, 6));
    expect(l.summary()['alag_drop'], greaterThan(10));
  });

  test('a lag of 150 ms at 128 BPM is still inside the accepted window', () {
    final l = run(lagMs: 150, bpm: 128, jitterMs: 5);
    expect(l.medianMs!, closeTo(150, 8));
  });

  test('no samples while the host grid is unlocked', () {
    final l = run(lagMs: 50, locked: false);
    expect(l.sampleCount, 0);
    expect(l.medianMs, isNull);
  });

  test('no samples from a stale host reference', () {
    final l = run(lagMs: 50, refStale: true);
    expect(l.sampleCount, 0);
  });

  test('disabled: no samples and an empty summary', () {
    final l = run(lagMs: 50, cfg: {'alag_enabled': 0});
    expect(l.sampleCount, 0);
    expect(l.summary(), isEmpty);
  });

  test('null host time (clock not ready) gives no sample', () {
    final l = AcousticLag()..applyRemoteConfig({'alag_enabled': 1});
    l.onHostReference(
        hostNextBeatMs: 1000, beatMs: 500, localRecvMs: 0, locked: true);
    for (var t = 0; t < 2000; t += 10) {
      final s = l.onFrame(
          localMs: t, hostMs: null, onset: t % 500 == 0 ? 1.0 : 0.1);
      expect(s, isNull);
    }
  });

  test('window and threshold are clamped', () {
    final l = AcousticLag()
      ..applyRemoteConfig(
          {'alag_enabled': 1, 'alag_window': 1, 'alag_edge_k': 99});
    expect(l.enabled, isTrue);
    final r = run(lagMs: 10, cfg: {'alag_enabled': 1, 'alag_window': 1});
    expect(r.sampleCount, lessThanOrEqualTo(16));
  });

  test('reset clears all evidence', () {
    final l = run(lagMs: 50);
    expect(l.sampleCount, greaterThan(0));
    l.reset();
    expect(l.sampleCount, 0);
    expect(l.medianMs, isNull);
  });
}
