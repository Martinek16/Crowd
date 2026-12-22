import 'dart:math';

import 'package:crowd/audio/tempo_sureness.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frames at 50 Hz.
class _Feed {
  _Feed([Map<String, dynamic> cfg = const {'tempo_sure_enabled': 1}]) {
    d.applyRemoteConfig(cfg);
  }
  final d = TempoSureness();
  double t = 0;
  final values = <(double, double)>[];
  final _rng = Random(5);

  void _frame(List<double> bands, double osf) {
    t += 20;
    values.add((t, d.onFrame(nowMs: t, bands: bands, nativeOsf: osf)));
  }

  /// A hit every [periodMs].
  void song(double secs, {int periodMs = 500, double level = 1}) {
    final end = t + secs * 1000;
    while (t < end) {
      final hit = (t % periodMs) < 60;
      final bands = hit
          ? const [0.9, 0.8, 0.2, 0.2, 0.1, 0.1]
          : const [0.3, 0.25, 0.2, 0.2, 0.1, 0.1];
      _frame([for (final b in bands) b * level], (hit ? 0.9 : 0.05) * level);
    }
  }

  /// Onsets at irregular times, little low end.
  void talk(double secs) {
    final end = t + secs * 1000;
    while (t < end) {
      final frames = 3 + _rng.nextInt(20);
      final v = _rng.nextDouble();
      for (var i = 0; i < frames; i++) {
        _frame([
          for (final b in const [0.02, 0.05, 0.5, 0.4, 0.2, 0.1]) b * v,
        ], i == 0 ? _rng.nextDouble() : 0.02);
      }
    }
  }

  double mean(double fromMs, double toMs) {
    final v = [
      for (final (ms, s) in values)
        if (ms > fromMs && ms <= toMs) s,
    ];
    return v.reduce((a, b) => a + b) / v.length;
  }
}

void main() {
  test('dark by default: always sure', () {
    final f = _Feed(const {})..talk(30);
    expect(f.values.every((v) => v.$2 == 1), isTrue);
    expect(f.d.sureness, 1);
  });

  test('steady tempo stays sure, slow or fast, loud or quiet', () {
    for (final p in [340, 500, 900, 1300]) {
      final f = _Feed()
        ..song(20, periodMs: p)
        ..song(20, periodMs: p, level: 0.2);
      expect(f.mean(8000, f.t), greaterThan(0.9), reason: '$p ms');
    }
  });

  test('irregular talk after a song: unsure within 10 s', () {
    final f = _Feed()..song(20);
    final at = f.t;
    f.talk(40);
    // Chance alone gives some clarity in a 4 s window, so not near zero.
    expect(f.mean(at + 10000, f.t), lessThan(0.6));
  });

  test('the next song is sure again within 2 s', () {
    final f = _Feed()
      ..song(20)
      ..talk(30);
    final at = f.t;
    f.song(10);
    expect(
      f.values.firstWhere((v) => v.$1 > at && v.$2 > 0.9).$1 - at,
      lessThan(2000),
    );
    expect(f.mean(at + 3000, f.t), greaterThan(0.9));
  });

  test('switching off returns to sure', () {
    final f = _Feed()..talk(30);
    f.d.applyRemoteConfig(const {'tempo_sure_enabled': 0});
    expect(f.d.sureness, 1);
  });

  test('non-finite input and silly config do not stick', () {
    final f = _Feed(const {
      'tempo_sure_enabled': 1,
      'tempo_sure_lo': 9,
      'tempo_sure_hi': -9,
    });
    for (var i = 0; i < 500; i++) {
      f._frame(List.filled(6, double.nan), double.nan);
    }
    expect(f.d.sureness.isFinite, isTrue);
    f.song(15);
    expect(f.d.sureness, greaterThan(0.9));
  });
}
