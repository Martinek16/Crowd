import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/native_octave_guard.dart';

NativeOctaveGuard _on({Map<String, dynamic> extra = const {}}) {
  final g = NativeOctaveGuard();
  g.applyRemoteConfig({'noct_enabled': 1, ...extra});
  return g;
}

void _feed(
  NativeOctaveGuard g, {
  required double nativeBpm,
  required double dartBpm,
  int frames = 1,
  double dartConf = 0.5,
  bool dartRailed = false,
}) {
  for (var i = 0; i < frames; i++) {
    g.update(
      nativeBpm: nativeBpm,
      dartBpm: dartBpm,
      dartConf: dartConf,
      dartRailed: dartRailed,
    );
  }
}

void main() {
  group('NativeOctaveGuard', () {
    test('dark by default — never latches while disabled', () {
      final g = NativeOctaveGuard();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 500);
      expect(g.enabled, isFalse);
      expect(g.suspect, isFalse);
    });

    test('latches on sustained 2x disagreement (d3c08138 numbers)', () {
      final g = _on();
      _feed(g, nativeBpm: 60.55, dartBpm: 121.1, frames: 29);
      expect(g.suspect, isFalse, reason: 'must not fire before minFrames');
      _feed(g, nativeBpm: 60.55, dartBpm: 121.1);
      expect(g.suspect, isTrue);
    });

    test('agreement does not latch', () {
      final g = _on();
      _feed(g, nativeBpm: 121.0, dartBpm: 122.8, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('a 3:2 alias is not an octave error (noct_ratio_15 off)', () {
      final g = _on();
      _feed(g, nativeBpm: 92.0, dartBpm: 138.0, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('native an octave HIGH is left to HalfTempoGuard', () {
      final g = _on();
      _feed(g, nativeBpm: 242.0, dartBpm: 121.0, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('single agreeing frame does not clear a latch', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 30);
      expect(g.suspect, isTrue);
      _feed(g, nativeBpm: 121.0, dartBpm: 121.0, frames: 29);
      expect(g.suspect, isTrue, reason: 'clearing needs the same evidence');
      _feed(g, nativeBpm: 121.0, dartBpm: 121.0);
      expect(g.suspect, isFalse);
    });

    test('a genuine double-time section eventually clears it', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 60);
      expect(g.suspect, isTrue);
      // Music doubles: native follows, the ratio collapses to 1.
      _feed(g, nativeBpm: 121.0, dartBpm: 121.0, frames: 30);
      expect(g.suspect, isFalse);
    });

    test('a railed Dart histogram is not a reference', () {
      final g = _on();
      _feed(g, nativeBpm: 96.0, dartBpm: 192.0, frames: 500, dartRailed: true);
      expect(g.suspect, isFalse);
    });

    test('low Dart confidence is not a reference', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 500, dartConf: 0.1);
      expect(g.suspect, isFalse);
    });

    test('an uncredible frame holds the latch instead of resetting it', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 30);
      expect(g.suspect, isTrue);
      _feed(g, nativeBpm: 0.0, dartBpm: 121.0, frames: 100);
      expect(g.suspect, isTrue);
    });

    test('flapping evidence never reaches either latch', () {
      final g = _on();
      for (var i = 0; i < 200; i++) {
        _feed(g, nativeBpm: i.isEven ? 60.5 : 121.0, dartBpm: 121.0);
      }
      expect(g.suspect, isFalse);
    });

    test('reset clears the latch and the counters', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 40);
      expect(g.suspect, isTrue);
      g.reset();
      expect(g.suspect, isFalse);
      expect(g.halvedFrames, 0);
    });

    test('config is clamped and re-tunable', () {
      final g = _on(extra: {
        'noct_min_frames': 5000,
        'noct_ratio_tol': 9.0,
        'noct_min_dart_conf': 0.0,
      });
      // minFrames clamped to 300, so 299 halved frames must not latch.
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 299);
      expect(g.suspect, isFalse);
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0);
      expect(g.suspect, isTrue);
    });

    // noct_ratio_15. Session 1f70aeed ran a minute at src_nat = 1.0 with the
    // grid on 92.6 BPM against a Dart estimate of 145.7 (ratio 1.57).
    test('noct_ratio_15 latches on the 3:2 level (1f70aeed numbers)', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 92.6, dartBpm: 145.7, frames: 29);
      expect(g.suspect, isFalse);
      _feed(g, nativeBpm: 92.6, dartBpm: 145.7);
      expect(g.suspect, isTrue);
    });

    test('noct_ratio_15 still catches the octave', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 30);
      expect(g.suspect, isTrue);
    });

    test('noct_ratio_15 leaves agreement and native-high alone', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 121.0, dartBpm: 122.8, frames: 500);
      expect(g.suspect, isFalse);
      _feed(g, nativeBpm: 242.0, dartBpm: 121.0, frames: 500);
      expect(g.suspect, isFalse);
      // 1.5x the OTHER way (native high) is HalfTempoGuard's job.
      _feed(g, nativeBpm: 138.0, dartBpm: 92.0, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('noct_ratio_15 clears when native comes back to the music', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 92.6, dartBpm: 145.7, frames: 40);
      expect(g.suspect, isTrue);
      _feed(g, nativeBpm: 145.7, dartBpm: 145.7, frames: 30);
      expect(g.suspect, isFalse);
    });

    test('the gap between 1.65 and 1.85 stays unclaimed', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 100.0, dartBpm: 175.0, frames: 500);
      expect(g.suspect, isFalse);
    });

    // noct_ratio_any. Session 157867e8 (1.4.8) parked on a native tempo pinned
    // at 78.8 BPM while Dart read 88-103 — ratio 1.12-1.31, no subdivision.
    test('the pinned-native stretch is invisible without noct_ratio_any', () {
      final g = _on(extra: {'noct_ratio_15': 1});
      _feed(g, nativeBpm: 78.8, dartBpm: 103.0, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('noct_ratio_any latches on it (157867e8 numbers)', () {
      final g = _on(extra: {'noct_ratio_any': 0.10});
      _feed(g, nativeBpm: 78.8, dartBpm: 88.0, frames: 29); // ratio 1.117
      expect(g.suspect, isFalse);
      _feed(g, nativeBpm: 78.8, dartBpm: 88.0);
      expect(g.suspect, isTrue);
    });

    test('noct_ratio_any leaves a tempo native gets right alone', () {
      final g = _on(extra: {'noct_ratio_any': 0.10});
      // 5 % apart — inside the band, ordinary estimator noise.
      _feed(g, nativeBpm: 121.0, dartBpm: 126.5, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('noct_ratio_any stays one-sided (native HIGH untouched)', () {
      final g = _on(extra: {'noct_ratio_any': 0.10});
      _feed(g, nativeBpm: 151.6, dartBpm: 113.0, frames: 500); // ratio 0.745
      expect(g.suspect, isFalse);
    });

    test('noct_ratio_any clears when native returns to the music', () {
      final g = _on(extra: {'noct_ratio_any': 0.10});
      _feed(g, nativeBpm: 78.8, dartBpm: 99.0, frames: 40);
      expect(g.suspect, isTrue);
      _feed(g, nativeBpm: 99.0, dartBpm: 99.0, frames: 30);
      expect(g.suspect, isFalse);
    });

    test('noct_ratio_any: 0 disables, small values snap to the 0.05 floor', () {
      final off = _on(extra: {'noct_ratio_any': 0});
      _feed(off, nativeBpm: 78.8, dartBpm: 103.0, frames: 500);
      expect(off.suspect, isFalse);
      // 0.001 would be a hair-trigger; the floor keeps it at 5 %.
      final floored = _on(extra: {'noct_ratio_any': 0.001});
      _feed(floored, nativeBpm: 121.0, dartBpm: 124.0, frames: 500); // 1.025
      expect(floored.suspect, isFalse);
      _feed(floored, nativeBpm: 121.0, dartBpm: 130.0, frames: 30); // 1.074
      expect(floored.suspect, isTrue);
    });

    test('noct_ratio_any is clamped at the top', () {
      final g = _on(extra: {'noct_ratio_any': 9.0});
      // Clamped to 0.50, so a 1.3x disagreement must not latch.
      _feed(g, nativeBpm: 78.8, dartBpm: 102.4, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('disabling at runtime drops the latch', () {
      final g = _on();
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 40);
      expect(g.suspect, isTrue);
      g.applyRemoteConfig({'noct_enabled': 0});
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0);
      expect(g.suspect, isFalse);
    });
  });
}
