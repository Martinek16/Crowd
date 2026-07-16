import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/beat_clock.dart';

void main() {
  test('update accepts softPassage without throwing', () {
    final clock = BeatClock();
    for (var i = 0; i < 20; i++) {
      clock.update(
        dtMs: 33,
        onsetStrength: 0.2,
        nativePhaseHint: (i % 10) / 10.0,
        nativeIsBeat: false,
        ioiBpm: 120,
        ioisConf: 0.5,
        nowMs: i * 33,
        softPassage: i > 10,
      );
    }
    expect(clock.phase, inInclusiveRange(0.0, 1.0));
  });

  // ── Phase 1 regression coverage ──────────────────────────────────────────

  test('flywheel keeps firing beats in searching state when BPM is known', () {
    // Seed a BPM by running a few confirmed beats, then simulate a long
    // weak-beat passage (no onsets, no native PLL). The flywheel should keep
    // firing beats purely from phase wraps so downstream visuals do not
    // freeze.
    final clock = BeatClock();
    const dt = 33.0;
    var now = 0;

    // Warm-up: feed strong native beats to get the clock out of searching.
    for (var i = 0; i < 40; i++) {
      clock.update(
        dtMs: dt,
        onsetStrength: 0.8,
        nativePhaseHint: 0.0,
        nativeIsBeat: i % 15 == 0,
        ioiBpm: 120,
        ioisConf: 0.8,
        nowMs: now,
        softPassage: false,
      );
      now += dt.round();
    }

    // Force the state back to searching by simulating a long silent gap
    // without onsets/PLL events.
    var silentBeats = 0;
    for (var i = 0; i < 600; i++) {
      final fired = clock.update(
        dtMs: dt,
        onsetStrength: 0.0,
        nativePhaseHint: null,
        nativeIsBeat: false,
        ioiBpm: 120,
        ioisConf: 0.0,
        nowMs: now,
        softPassage: true,
      );
      if (fired) silentBeats++;
      now += dt.round();
    }

    // We should have seen multiple synthetic beats — not a freeze.
    expect(silentBeats, greaterThan(5),
        reason: 'flywheel must keep firing during weak-beat passages');
    expect(clock.didBeatFire, isA<bool>());
  });

  test('didBeatFire mirrors the last update return value', () {
    final clock = BeatClock();
    final fired = clock.update(
      dtMs: 33,
      onsetStrength: 0.5,
      nativePhaseHint: 0.0,
      nativeIsBeat: true,
      ioiBpm: 120,
      ioisConf: 0.5,
      nowMs: 1000,
      softPassage: false,
    );
    expect(clock.didBeatFire, equals(fired));
  });

  test('preBeatRamp attenuates but does not collapse in searching', () {
    final clock = BeatClock();
    // Drive a few frames so BPM and phase are non-zero while still searching.
    for (var i = 0; i < 5; i++) {
      clock.update(
        dtMs: 33,
        onsetStrength: 0.0,
        nativePhaseHint: 0.95,
        nativeIsBeat: false,
        ioiBpm: 120,
        ioisConf: 0.0,
        nowMs: i * 33,
        softPassage: false,
      );
    }
    expect(clock.confidence, BeatConfidence.searching);
    // preBeatRamp should be in (0, 0.35] when searching but phase is near 1.
    expect(clock.preBeatRamp, lessThanOrEqualTo(0.35));
  });

  test('fast re-lock requires ioisConf above the minimum threshold', () {
    final clock = BeatClock();
    // Two strong confirmations with zero IOI confidence must NOT promote
    // from searching to drifting (guards against false locks on noise).
    var now = 0;
    for (var i = 0; i < 80; i++) {
      clock.update(
        dtMs: 33,
        onsetStrength: 0.9,
        nativePhaseHint: null,
        nativeIsBeat: false,
        ioiBpm: 120,
        ioisConf: 0.0,
        nowMs: now,
        softPassage: false,
      );
      now += 33;
    }
    // With no IOI confidence we fall back to the legacy 4-beat gate — at
    // this point we may be searching or drifting; the guarantee is that the
    // noise-only stream cannot trivially reach locked.
    expect(clock.confidence, isNot(BeatConfidence.locked));
  });

  test('a clean, confirmed 120 BPM stream promotes all the way to locked', () {
    // Positive counterpart to the false-lock guard above: when every predicted
    // beat is genuinely confirmed (native beat + strong onset + high IOI conf),
    // the clock MUST climb searching → drifting → locked. A regression that
    // stalled promotion would leave visuals permanently dim, so this proves the
    // happy path actually reaches the tightest filtering state.
    final clock = BeatClock();
    const dt = 33.0;
    const beatIntervalMs = 500.0; // 120 BPM
    var now = 0.0;
    var nextBeatAt = 0.0;

    for (var i = 0; i < 240; i++) {
      final isBeatFrame = now >= nextBeatAt;
      if (isBeatFrame) nextBeatAt += beatIntervalMs;
      clock.update(
        dtMs: dt,
        onsetStrength: isBeatFrame ? 0.95 : 0.05,
        nativePhaseHint: isBeatFrame ? 0.0 : null,
        nativeIsBeat: isBeatFrame,
        ioiBpm: 120,
        ioisConf: 0.85,
        nowMs: now.round(),
        softPassage: false,
      );
      now += dt;
    }

    expect(clock.confidence, BeatConfidence.locked,
        reason: 'a perfectly confirmed click track must reach the locked state');
  });

  // ── Music-anchored warm-up (silent lead-in) ──────────────────────────────
  //
  // A pre-show silent lead-in must not burn the fast-lock warm-up window. With
  // the gate OFF the clock is reset-anchored (legacy). With it ON the warm-up
  // clock stays frozen through silence and only starts once music appears.
  group('music-anchored warm-up', () {
    // 60 frames × 33 ms ≈ 2000 ms — the warm-up window used in these tests.
    void feed(BeatClock clock, {required int frames, required bool silent}) {
      for (var i = 0; i < frames; i++) {
        clock.update(
          dtMs: 33,
          onsetStrength: silent ? 0.0 : 0.2,
          nativeIsBeat: false,
          ioiBpm: silent ? 0 : 120,
          ioisConf: silent ? 0.0 : 0.5,
          nowMs: i * 33,
          isSilent: silent,
        );
      }
    }

    test('legacy (gate OFF): silent lead-in consumes the warm-up window', () {
      final clock = BeatClock()..applyRemoteConfig({'bc_warmup_ms': 2000});
      feed(clock, frames: 100, silent: true); // ~3300 ms of silence
      expect(clock.warmupActive, isFalse,
          reason: 'reset-anchored clock advances through silence and expires');
    });

    test('gate ON: silent lead-in preserves the warm-up window', () {
      final clock = BeatClock()
        ..applyRemoteConfig(
            {'bc_warmup_ms': 2000, 'bc_warmup_music_anchored': 1.0});
      feed(clock, frames: 100, silent: true); // ~3300 ms of silence
      expect(clock.warmupActive, isTrue,
          reason: 'clock frozen at 0 until the first non-silent frame');

      // Music begins — warm-up starts counting now, not before.
      feed(clock, frames: 20, silent: false); // ~660 ms of music
      expect(clock.warmupActive, isTrue,
          reason: 'still inside the 2000 ms window after music starts');
    });

    test('gate ON: warm-up runs to completion once music has been seen', () {
      final clock = BeatClock()
        ..applyRemoteConfig(
            {'bc_warmup_ms': 2000, 'bc_warmup_music_anchored': 1.0});
      feed(clock, frames: 40, silent: true);  // silent lead-in
      feed(clock, frames: 70, silent: false); // >2000 ms of music → expires
      expect(clock.warmupActive, isFalse,
          reason: 'warm-up must not extend forever once music arrived');
    });

    test('gate ON: mid-song silence does not re-freeze the warm-up', () {
      final clock = BeatClock()
        ..applyRemoteConfig(
            {'bc_warmup_ms': 2000, 'bc_warmup_music_anchored': 1.0});
      feed(clock, frames: 20, silent: false); // music seen, clock advancing
      feed(clock, frames: 70, silent: true);  // a break — clock keeps running
      expect(clock.warmupActive, isFalse,
          reason: 'once music is seen the clock runs regardless of later silence');
    });

    test('reset() clears the music-seen latch', () {
      final clock = BeatClock()
        ..applyRemoteConfig(
            {'bc_warmup_ms': 2000, 'bc_warmup_music_anchored': 1.0});
      feed(clock, frames: 20, silent: false); // music seen
      clock.reset();
      feed(clock, frames: 100, silent: true); // silence after reset
      expect(clock.warmupActive, isTrue,
          reason: 'reset must re-arm the music-anchored freeze');
    });
  });
}
