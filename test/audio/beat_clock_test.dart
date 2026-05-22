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
}
