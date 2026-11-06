import 'package:flutter_test/flutter_test.dart';

import 'package:crowd/audio/tempo_floor_guard.dart';

TempoFloorGuard _enabled({Map<String, dynamic> extra = const {}}) {
  final g = TempoFloorGuard();
  g.applyRemoteConfig({'tfg_enabled': 1, ...extra});
  return g;
}

void main() {
  group('dark launch & config', () {
    test('disabled by default: never holds', () {
      final g = TempoFloorGuard();
      expect(g.enabled, isFalse);
      // Big drop during a soft passage would hold if enabled.
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0),
        isFalse,
      );
    });

    test('enable flag is numeric >= 0.5', () {
      final g = TempoFloorGuard();
      g.applyRemoteConfig({'tfg_enabled': 0.4});
      expect(g.enabled, isFalse);
      g.applyRemoteConfig({'tfg_enabled': 0.5});
      expect(g.enabled, isTrue);
    });

    test('config keys are clamped to safe ranges', () {
      final g = _enabled(extra: {
        'tfg_drop_ratio': 0.05, // below floor 0.50
        'tfg_min_hold_ms': 10, // below floor 500
        'tfg_release_frac': 0.5, // below floor 0.80
        'tfg_max_hold_ms': 1, // below floor 5000
      });
      // Clamped values still produce sane behaviour: a big drop in a soft
      // passage engages, and it does not release on the very next frame.
      expect(
        g.shouldHold(
            candidateBpm: 45, committedBpm: 130, softPassage: true, nowMs: 0),
        isTrue,
      );
      expect(
        g.shouldHold(
            candidateBpm: 45, committedBpm: 130, softPassage: true, nowMs: 100),
        isTrue,
      );
    });
  });

  group('engagement', () {
    test('big drop during soft passage engages the hold', () {
      final g = _enabled();
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0),
        isTrue,
      );
      expect(g.holds, 1);
    });

    test('big drop with energy present does NOT engage (real transition)', () {
      final g = _enabled();
      expect(
        g.shouldHold(
            candidateBpm: 96, committedBpm: 130, softPassage: false, nowMs: 0),
        isFalse,
      );
      expect(g.holds, 0);
    });

    test('small drop during soft passage does NOT engage', () {
      final g = _enabled(extra: {'tfg_drop_ratio': 0.80});
      // 120/130 = 0.92 > 0.80 → not a big drop.
      expect(
        g.shouldHold(
            candidateBpm: 120, committedBpm: 130, softPassage: true, nowMs: 0),
        isFalse,
      );
    });

    test('a rise never engages', () {
      final g = _enabled();
      expect(
        g.shouldHold(
            candidateBpm: 190, committedBpm: 95, softPassage: true, nowMs: 0),
        isFalse,
      );
    });

    test('zero/invalid tempi never hold', () {
      final g = _enabled();
      expect(
        g.shouldHold(
            candidateBpm: 0, committedBpm: 128, softPassage: true, nowMs: 0),
        isFalse,
      );
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 0, softPassage: true, nowMs: 0),
        isFalse,
      );
    });
  });

  group('release', () {
    test('releases once energy returns, after the minimum hold', () {
      final g = _enabled(extra: {'tfg_min_hold_ms': 1500});
      // Engage at t=0 (breakdown, floored candidate).
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0),
        isTrue,
      );
      // Energy back but min-hold not elapsed → keep holding.
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: false, nowMs: 800),
        isTrue,
      );
      // Energy back and min-hold elapsed → release, hand off to dwell guard.
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: false, nowMs: 1600),
        isFalse,
      );
    });

    test('releases early when the candidate recovers near committed', () {
      final g = _enabled(extra: {'tfg_release_frac': 0.92});
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0),
        isTrue,
      );
      // Real beat resumes at the original tempo while still "soft" → release.
      expect(
        g.shouldHold(
            candidateBpm: 126, committedBpm: 128, softPassage: true, nowMs: 300),
        isFalse,
      );
    });

    test('min-hold keeps the lock even if soft passage flickers off early', () {
      final g = _enabled(extra: {'tfg_min_hold_ms': 2000});
      g.shouldHold(
          candidateBpm: 42, committedBpm: 130, softPassage: true, nowMs: 0);
      // softPassage briefly false at t=200 (< min hold) and candidate still low.
      expect(
        g.shouldHold(
            candidateBpm: 42, committedBpm: 130, softPassage: false, nowMs: 200),
        isTrue,
      );
    });

    test('max-hold cap force-releases a pathologically long hold', () {
      final g = _enabled(extra: {'tfg_max_hold_ms': 20000});
      g.shouldHold(
          candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0);
      // Still soft, still floored, but past the cap → release.
      expect(
        g.shouldHold(
            candidateBpm: 40,
            committedBpm: 128,
            softPassage: true,
            nowMs: 20001),
        isFalse,
      );
    });

    test('holdAllJumps: off ignores upward jumps; on holds upward jumps in soft passage', () {
      // 1. Off (default): big upward jump (80 -> 160) during softPassage does not hold
      final gOff = _enabled();
      expect(
        gOff.shouldHold(
          candidateBpm: 160,
          committedBpm: 80,
          softPassage: true,
          nowMs: 0,
        ),
        isFalse,
      );

      // 2. On: upward jump during softPassage engages hold
      final gOn = _enabled(extra: {'tfg_hold_all_jumps': 1});
      expect(gOn.holdAllJumps, isTrue);
      expect(
        gOn.shouldHold(
          candidateBpm: 160,
          committedBpm: 80,
          softPassage: true,
          nowMs: 0,
        ),
        isTrue,
      );
    });
  });

  group('reset', () {
    test('reset clears an active hold', () {
      final g = _enabled();
      g.shouldHold(
          candidateBpm: 40, committedBpm: 128, softPassage: true, nowMs: 0);
      expect(g.holds, 1);
      g.reset();
      // reset() clears all evidence, including the diagnostic hold count.
      expect(g.holds, 0);
      // After reset, a fresh soft-passage drop engages again from scratch and
      // the running hold-start is cleared (no stale timer).
      expect(
        g.shouldHold(
            candidateBpm: 40, committedBpm: 128, softPassage: false, nowMs: 10),
        isFalse,
      );
    });
  });
}
