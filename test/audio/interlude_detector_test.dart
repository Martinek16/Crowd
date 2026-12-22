import 'dart:math';

import 'package:crowd/audio/interlude_detector.dart';
import 'package:flutter_test/flutter_test.dart';

/// Frames at 25 Hz. A "song" has a kick every 500 ms; "talk" has gaps,
/// flat chroma and no beat.
class _Feed {
  _Feed([Map<String, dynamic> cfg = const {'interlude_enabled': 1}]) {
    d.applyRemoteConfig(cfg);
  }
  final d = InterludeDetector();
  double t = 0;
  final states = <(double, InterludeState)>[];

  void _frame(double rms, List<double> bands, double osf, double ent,
      double flux, double cent) {
    t += 40;
    states.add((
      t,
      d.onFrame(
          nowMs: t,
          rms: rms,
          bands: bands,
          nativeOsf: osf,
          chromaEntropy: ent,
          harmonicFlux: flux,
          spectralCentroid: cent)
    ));
  }

  void song(double secs, {double rms = 0.15}) {
    final end = t + secs * 1000;
    while (t < end) {
      final kick = (t % 500) < 80;
      _frame(rms, [kick ? 0.9 : 0.25, kick ? 0.8 : 0.2, 0.3, 0.3, 0.1, 0.1],
          kick ? 0.9 : 0.05, 0.45, 0.3, 0.6);
    }
  }

  final _rng = Random(3);

  void talk(double secs) {
    final end = t + secs * 1000;
    while (t < end) {
      // Syllables and pauses of irregular length.
      final loud = _rng.nextDouble() < 0.55;
      final frames = 2 + _rng.nextInt(9);
      for (var i = 0; i < frames; i++) {
        final v = loud ? 0.6 + 0.8 * _rng.nextDouble() : 0.05;
        _frame(0.07 * v, [0.02 * v, 0.05 * v, 0.5 * v, 0.4 * v, 0.2 * v, 0.1 * v],
            loud && i == 0 ? 0.3 : 0.04, 0.95, 0.08, 0.8);
      }
    }
  }

  void silence(double secs) {
    final end = t + secs * 1000;
    while (t < end) {
      _frame(0.001, List.filled(6, 0.0), 0, 0, 0, 0);
    }
  }

  /// Seconds after [fromMs] until `calm` first equals [calm]; null if never.
  double? after(double fromMs, bool calm) {
    for (final (ms, s) in states) {
      if (ms > fromMs && s.calm == calm) return (ms - fromMs) / 1000;
    }
    return null;
  }
}

void main() {
  test('dark by default: never calm', () {
    final f = _Feed(const {})
      ..talk(20)
      ..silence(10);
    expect(f.states.any((s) => s.$2.calm), isFalse);
  });

  test('a song with a beat is never calm, also when quiet', () {
    final f = _Feed()
      ..song(30)
      ..song(30, rms: 0.02);
    expect(f.states.any((s) => s.$2.calm), isFalse);
  });

  test('a very quiet mic is not silence', () {
    final f = _Feed()..song(30, rms: 0.006);
    expect(f.states.any((s) => s.$2.calm), isFalse);
  });

  test('talk after a song: calm within 10 s, and back within 3 s of the beat',
      () {
    final f = _Feed()..song(20);
    final talkAt = f.t;
    f.talk(30);
    final songAt = f.t;
    f.song(10);
    final enter = f.after(talkAt, true);
    expect(enter, isNotNull);
    expect(enter!, lessThan(10));
    expect(f.states.lastWhere((s) => s.$1 <= songAt).$2.reason,
        InterludeReason.talk);
    final back = f.after(songAt, false);
    expect(back, isNotNull);
    expect(back!, lessThan(3));
  });

  test('silence is calm after 2 s, with reason quiet', () {
    final f = _Feed()..song(15);
    final at = f.t;
    f.silence(8);
    expect(f.after(at, true), closeTo(2.0, 0.3));
    expect(f.states.last.$2.reason, InterludeReason.quiet);
    expect(f.states.last.$2.confidence, 1);
  });

  test('a one second stop inside a song is not a break', () {
    final f = _Feed()
      ..song(15)
      ..silence(1)
      ..song(15);
    expect(f.states.any((s) => s.$2.calm), isFalse);
  });

  test('switching the flag off clears the state', () {
    final f = _Feed()..silence(5);
    expect(f.d.state.calm, isTrue);
    f.d.applyRemoteConfig(const {'interlude_enabled': 0});
    expect(f.d.state.calm, isFalse);
  });

  test('non-finite input does not throw or stick', () {
    final f = _Feed();
    for (var i = 0; i < 200; i++) {
      f._frame(double.nan, List.filled(6, double.nan), double.nan, double.nan,
          double.nan, double.nan);
    }
    final at = f.t;
    f.song(15);
    expect(f.after(at, false), isNotNull);
    expect(f.d.state.calm, isFalse);
  });
}
