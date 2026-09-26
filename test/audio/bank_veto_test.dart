// test/audio/bank_veto_test.dart — 63f72239: bank 128 steady, published 192.
import 'package:crowd/audio/bank_veto.dart';
import 'package:flutter_test/flutter_test.dart';

BankVeto _on() => BankVeto()..applyRemoteConfig({'bank_veto': 1, 'nb_v2': 1});

double? _feed(
  BankVeto v,
  double published,
  double Function(double t) bank, {
  double conf = 0.12,
  double fromMs = 0,
  double toMs = 20000,
}) {
  double? got;
  for (var t = fromMs; t < toMs; t += 20) {
    final r = v.onFrame(
      nowMs: t,
      publishedBpm: published,
      bankBpm: bank(t),
      bankConf: conf,
    );
    if (r != null) got ??= r;
  }
  return got;
}

void main() {
  test('3:2 with a steady bank: after the stable time, publish the bank', () {
    final v = _on();
    double? firstAt;
    for (var t = 0.0; t < 20000; t += 20) {
      final r = v.onFrame(
        nowMs: t,
        publishedBpm: 191.8,
        bankBpm: 128,
        bankConf: 0.12,
      );
      if (r != null && firstAt == null) {
        firstAt = t;
        expect(r, 128);
      }
    }
    expect(firstAt, closeTo(8000, 40));
  });

  test('every harmonic ratio, not an unrelated one', () {
    for (final pub in [256.0, 64.0, 192.0, 85.3, 170.7, 96.0]) {
      expect(_feed(_on(), pub, (_) => 128), 128, reason: 'published $pub');
    }
    expect(_feed(_on(), 110, (_) => 128), isNull);
    expect(_feed(_on(), 128, (_) => 128), isNull, reason: 'already agrees');
  });

  test('a wandering bank never vetoes (field: 108-137)', () {
    // Steps every 3 s between values > 1.5 % apart.
    final steps = [118.0, 128.0, 108.0, 137.0, 124.0, 131.0, 112.0];
    expect(
      _feed(_on(), 192, (t) => steps[(t ~/ 3000) % steps.length], toMs: 21000),
      isNull,
    );
  });

  test('confidence floor, flag off, v1 bank', () {
    final v = _on()..minConf = 0.5;
    expect(_feed(v, 192, (_) => 128, conf: 0.2), isNull);
    expect(
      _feed(BankVeto()..applyRemoteConfig({'nb_v2': 1}), 192, (_) => 128),
      isNull,
    );
    expect(
      _feed(BankVeto()..applyRemoteConfig({'bank_veto': 1}), 192, (_) => 128),
      isNull,
      reason: 'the 5-BPM bank is not trusted',
    );
  });

  test('remote config clamps', () {
    final v = BankVeto()
      ..applyRemoteConfig({'bank_veto_min_conf': 3, 'bank_veto_stable_ms': 1});
    expect(v.minConf, 1.0);
    expect(v.stableMs, 2000);
  });
}
