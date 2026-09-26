import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/native_octave_guard.dart';

NativeOctaveGuard _on({Map<String, dynamic> extra = const {}}) {
  final g = NativeOctaveGuard();
  g.applyRemoteConfig({'noct_enabled': 1, ...extra});
  return g;
}

/// Monotonic clock shared by the helpers, so a test that feeds several stretches
/// sees one continuous timeline instead of restarting at zero.
double _clockMs = 0;

/// One analysis frame every 10 ms — the real cadence at 48 kHz / 512.
const double _frameMs = 10.0;

void _feed(
  NativeOctaveGuard g, {
  required double nativeBpm,
  required double dartBpm,
  int frames = 1,
  double dartConf = 0.5,
  bool dartRailed = false,
}) {
  for (var i = 0; i < frames; i++) {
    _clockMs += _frameMs;
    g.update(
      nativeBpm: nativeBpm,
      dartBpm: dartBpm,
      dartConf: dartConf,
      dartRailed: dartRailed,
      nowMs: _clockMs,
    );
  }
}

/// The "Paris" shape: native wanders low, back through the correct value, high,
/// and back again, against a steady Dart reference. The pass through agreement
/// is the important part — that is what resets the one-sided evidence counters
/// before any of them can reach [minFrames]. Measured nbpm/dbpm on session
/// 7c4e729b: 0.84, 0.96, 0.99, 1.18, 1.30, 0.89, 0.91.
void _feedWandering(
  NativeOctaveGuard g, {
  required double lowBpm,
  required double highBpm,
  required double dartBpm,
  required double holdMs,
  required double totalMs,
}) {
  final end = _clockMs + totalMs;
  final legFrames = (holdMs / _frameMs).round();
  final legs = <double>[lowBpm, dartBpm, highBpm, dartBpm];
  var i = 0;
  while (_clockMs < end) {
    _feed(g, nativeBpm: legs[i % legs.length], dartBpm: dartBpm,
        frames: legFrames);
    i++;
  }
}

void main() {
  setUp(() => _clockMs = 0);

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

    test('the reason names the test that latched, and survives the hold', () {
      final g = _on();
      expect(g.suspectReason, isEmpty);
      _feed(g, nativeBpm: 60.5, dartBpm: 121.0, frames: 30);
      expect(g.suspect, isTrue);
      expect(g.suspectReason, 'x2');
      // Another test starts firing while latched — the reason must not follow
      // it, the rising edge is the diagnostic.
      _feed(g, nativeBpm: 100.0, dartBpm: 150.0, frames: 50);
      expect(g.suspectReason, 'x2');
      g.reset();
      expect(g.suspectReason, isEmpty);
    });

    test('jitter and the 3:2 level report themselves', () {
      final g15 = _on(extra: {'noct_ratio_15': 1});
      _feed(g15, nativeBpm: 92.6, dartBpm: 145.7, frames: 30);
      expect(g15.suspect, isTrue);
      expect(g15.suspectReason, 'x15');

      // Jitter wins over the ratio tests: it means native is not a tempo at
      // all, which is the more useful thing to read in telemetry.
      final gj = _on(extra: {'noct_jitter': 0.25});
      _feedWandering(gj,
          lowBpm: 86.0, highBpm: 130.0, dartBpm: 100.0,
          holdMs: 200, totalMs: 30000);
      expect(gj.suspect, isTrue);
      expect(gj.suspectReason, 'jit');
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

    test('noct_high_ratio is off by default — native-HIGH never latches', () {
      // Session 8509c4eb: grid pinned at 128.7 while Dart read 83 (ratio 0.65).
      final g = _on();
      _feed(g, nativeBpm: 128.7, dartBpm: 83.2, frames: 500);
      expect(g.suspect, isFalse);
    });

    test('noct_high_ratio latches a persistently FAST native tempo', () {
      final g = _on(extra: {'noct_high_ratio': 0.2});
      _feed(g, nativeBpm: 128.7, dartBpm: 83.2, frames: 29);
      expect(g.suspect, isFalse, reason: 'must not latch before minFrames');
      _feed(g, nativeBpm: 128.7, dartBpm: 83.2);
      expect(g.suspect, isTrue);
      // Agreement of the same length clears it — a real tempo change recovers.
      _feed(g, nativeBpm: 83.2, dartBpm: 83.2, frames: 30);
      expect(g.suspect, isFalse);
    });

    test('noct_high_ratio ignores a disagreement under its threshold', () {
      final g = _on(extra: {'noct_high_ratio': 0.2});
      _feed(g, nativeBpm: 128.7, dartBpm: 115.0, frames: 500); // 1/0.894 = 1.12
      expect(g.suspect, isFalse);
    });

    test('noct_high_ratio stops below the octave', () {
      // Halving is the Dart histogram's own classic failure. An unbounded high
      // side would answer "native 128, Dart 64" by forcing the grid onto 64 —
      // under htg_min_bpm, where HalfTempoGuard cannot correct it either. That
      // is the half-tempo static visual this guard family exists to prevent.
      final g = _on(extra: {'noct_high_ratio': 0.2});
      _feed(g, nativeBpm: 128.0, dartBpm: 64.0, frames: 500); // 2.0
      expect(g.suspect, isFalse);
      _feed(g, nativeBpm: 160.0, dartBpm: 80.0, frames: 500); // 2.0
      expect(g.suspect, isFalse);
    });

    test('noct_high_ratio covers the whole measured band and stops after it',
        () {
      // Every 1.4.9 window of 2026-09-12 with avg_bpm/dbpm >= 1.2 sat between
      // 1.21 and 1.58. The band must be caught end to end.
      for (final r in [1.21, 1.35, 1.47, 1.55, 1.58, 1.80]) {
        final g = _on(extra: {'noct_high_ratio': 0.2});
        _feed(g, nativeBpm: 100.0 * r, dartBpm: 100.0, frames: 40);
        expect(g.suspect, isTrue, reason: 'ratio $r must latch');
      }
      // The cut is 2 - ratioTol = 1.85. Asserted a little past it: the bound
      // itself lands on a float boundary and is not worth pinning to the bit.
      final off = _on(extra: {'noct_high_ratio': 0.2});
      _feed(off, nativeBpm: 195.0, dartBpm: 100.0, frames: 500);
      expect(off.suspect, isFalse);
    });

    test('noct_high_ratio: 0 disables, small values snap to the 0.05 floor', () {
      final off = _on(extra: {'noct_high_ratio': 0});
      _feed(off, nativeBpm: 128.7, dartBpm: 83.2, frames: 500);
      expect(off.suspect, isFalse);
      final floored = _on(extra: {'noct_high_ratio': 0.001});
      _feed(floored, nativeBpm: 124.0, dartBpm: 121.0, frames: 500); // 1.025
      expect(floored.suspect, isFalse);
      _feed(floored, nativeBpm: 130.0, dartBpm: 121.0, frames: 30); // 1.074
      expect(floored.suspect, isTrue);
    });

    test('a railed or unconfident Dart reference cannot drive the high side',
        () {
      final railed = _on(extra: {'noct_high_ratio': 0.2});
      _feed(railed,
          nativeBpm: 128.7, dartBpm: 83.2, frames: 500, dartRailed: true);
      expect(railed.suspect, isFalse);
      final unsure = _on(extra: {'noct_high_ratio': 0.2});
      _feed(unsure, nativeBpm: 128.7, dartBpm: 83.2, frames: 500, dartConf: 0.1);
      expect(unsure.suspect, isFalse);
    });

    // ── noct_jitter: the direction-agnostic case ──────────────────────────
    // Session 7c4e729b ("Paris"): Dart held 98.8-104.4 BPM for eighty seconds
    // while native swung 85.9-129.8 and the grid followed native. The ratio
    // crossed back through ~1.0 every few seconds, so no one-sided counter
    // could ever accumulate.

    test('the Paris shape defeats every ratio test — this is the bug', () {
      // Every one-sided knob armed, jitter off. Native alternates around the
      // Dart reference, so _halvedFrames resets before it can reach minFrames.
      // The live 1.5.1 values.
      final g = _on(extra: {
        'noct_ratio_15': 1,
        'noct_ratio_any': 0.1,
        'noct_high_ratio': 0.35,
      });
      _feedWandering(g,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(g.suspect, isFalse,
          reason: 'ratio tests cannot latch on a source wrong both ways');
    });

    test('noct_jitter latches on exactly that shape', () {
      final g = _on(extra: {'noct_jitter': 0.25});
      _feedWandering(g,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(g.suspect, isTrue);
      // 130/86 - 1 = 0.51, an order of magnitude over the Dart spread.
      expect(g.jitterSpread, greaterThan(0.45));
    });

    test('a steady native is left alone, even when it disagrees', () {
      // Disagreement is the ratio tests' business; jitter must not double-judge
      // a source that is merely offset but stable.
      final g = _on(extra: {'noct_jitter': 0.25});
      _feed(g, nativeBpm: 88.0, dartBpm: 100.0, frames: 3000); // 30 s
      expect(g.jitterSpread, 0.0);
      expect(g.suspect, isFalse);
    });

    test('the real Dart spread from that session stays well under the knob', () {
      // dbpm ranged 98.8-104.4 = 0.057 relative. Fed as if it were the native
      // estimate, it must not latch — the threshold is not delicate.
      final g = _on(extra: {'noct_jitter': 0.25});
      for (final bpm in [98.8, 104.4, 99.5, 101.7, 99.6, 103.0]) {
        _feed(g, nativeBpm: bpm, dartBpm: 100.0, frames: 500); // 5 s each
      }
      expect(g.jitterSpread, lessThan(0.10));
      expect(g.suspect, isFalse);
    });

    test('a short swing cannot latch — the evidence floor holds', () {
      // Under _jitterMinSamples (16 samples = 4 s) the spread reports 0.
      final g = _on(extra: {'noct_jitter': 0.25});
      _feedWandering(g,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 2000);
      expect(g.jitterSpread, 0.0);
      expect(g.suspect, isFalse);
    });

    test('the latch clears once native settles', () {
      final g = _on(extra: {'noct_jitter': 0.25});
      _feedWandering(g,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(g.suspect, isTrue);
      // A whole window of one steady value: the spread collapses and the
      // agreement counter clears the latch.
      _feed(g, nativeBpm: 100.0, dartBpm: 100.0, frames: 3000);
      expect(g.jitterSpread, 0.0);
      expect(g.suspect, isFalse);
    });

    test('noct_jitter is off by default and 0 disables it', () {
      final off = _on();
      _feedWandering(off,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(off.suspect, isFalse);
      final zeroed = _on(extra: {'noct_jitter': 0});
      _feedWandering(zeroed,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(zeroed.suspect, isFalse);
    });

    test('reset clears the jitter window', () {
      final g = _on(extra: {'noct_jitter': 0.25});
      _feedWandering(g,
          lowBpm: 86.0,
          highBpm: 130.0,
          dartBpm: 100.0,
          holdMs: 200,
          totalMs: 30000);
      expect(g.suspect, isTrue);
      g.reset();
      expect(g.suspect, isFalse);
      expect(g.jitterSpread, 0.0);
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
