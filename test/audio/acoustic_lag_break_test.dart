// QA break-it tests for AcousticLag (issue-106). UNCOMMITTED, reviewer-owned.
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/acoustic_lag.dart';

/// Feeds a quiet floor then one loud frame at [edgeMs]; returns the sample.
double? edgeAt(AcousticLag l, int edgeMs, double hostMs) {
  double? out;
  for (var t = edgeMs - 1000; t < edgeMs; t += 10) {
    l.onFrame(localMs: t, hostMs: hostMs - (edgeMs - t), onset: 0.1);
  }
  out = l.onFrame(localMs: edgeMs, hostMs: hostMs, onset: 1.0);
  return out;
}

AcousticLag on() => AcousticLag()..applyRemoteConfig({'alag_enabled': 1});

void main() {
  test('ref age boundary: 150 ms accepted, 151 ms rejected', () {
    for (final age in [150, 151]) {
      final l = on();
      l.onHostReference(
          hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000 - age, locked: true);
      final s = edgeAt(l, 5000, 10040);
      if (age == 150) {
        expect(s, closeTo(40, 0.01));
      } else {
        expect(s, isNull);
      }
    }
  });

  test('non-finite / out-of-range beatMs never yields a sample', () {
    for (final b in [0.0, 100.0, 5000.0, double.nan, double.infinity]) {
      final l = on();
      l.onHostReference(
          hostNextBeatMs: 10000, beatMs: b, localRecvMs: 5000, locked: true);
      expect(edgeAt(l, 5000, 10040), isNull, reason: 'beatMs=$b');
    }
    final l = on();
    l.onHostReference(
        hostNextBeatMs: double.nan, beatMs: 500, localRecvMs: 5000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNull);
  });

  test('bad reference after a good one un-locks (no stale lock-in)', () {
    final l = on();
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000, locked: true);
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 50, localRecvMs: 5000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNull);
  });

  test('refractory: second edge within a quarter beat is not measured', () {
    final l = on();
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNotNull);
    // drop below lo then rise again 60 ms later (< 125 ms refractory)
    l.onFrame(localMs: 5020, hostMs: 10060, onset: 0.0);
    l.onFrame(localMs: 5040, hostMs: 10080, onset: 0.0);
    expect(l.onFrame(localMs: 5060, hostMs: 10100, onset: 1.0), isNull);
  });

  test('design limit: lag 350 ms @120 BPM aliases to -150 ms', () {
    final l = on();
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000, locked: true);
    // guest hears beat 350 ms late -> wraps to -150 and is ACCEPTED as -150.
    final s = edgeAt(l, 5000, 10350);
    expect(s, closeTo(-150, 0.01)); // wrong sign, no alias flag in summary
  });

  test('edge_k clamp: absurd k still detects edges', () {
    final l = AcousticLag()
      ..applyRemoteConfig({'alag_enabled': 1, 'alag_edge_k': 99});
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNotNull);
  });

  test('missing keys keep state; flag toggled off empties summary', () {
    final l = on();
    l.applyRemoteConfig({});
    expect(l.enabled, isTrue);
    l.applyRemoteConfig({'alag_enabled': 0.49});
    expect(l.enabled, isFalse);
    expect(l.summary(), isEmpty);
  });

  test('non-numeric config value must not throw (fan-out hub safety)', () {
    final l = AcousticLag();
    expect(() => l.applyRemoteConfig({'alag_enabled': true}), returnsNormally);
    expect(() => l.applyRemoteConfig({'alag_window': '64'}), returnsNormally);
  });

  test('backwards time: edge older than ref by > maxRefAge rejected', () {
    final l = on();
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 9000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNull);
  });

  test('reset() then reuse: warm-up applies again, no stale ref', () {
    final l = on();
    l.onHostReference(
        hostNextBeatMs: 10000, beatMs: 500, localRecvMs: 5000, locked: true);
    expect(edgeAt(l, 5000, 10040), isNotNull);
    l.reset();
    expect(edgeAt(l, 5000, 10040), isNull); // no ref after reset
  });
}
