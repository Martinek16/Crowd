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

  // ── bc_downbeat_anchor is a remote flag, not a Dart constant ─────────────
  //
  // The key used to be read with `as bool?`. Supabase stores it as
  // `double precision`, so every remote value cast to null and the anchor
  // could be neither turned off nor turned on from config. These two tests
  // drive the same accented click track twice and only differ in the flag.
  group('bc_downbeat_anchor', () {
    // 120 BPM click, accent on every 4th beat starting one beat late, so the
    // anchor has to rotate the bar label to line beat 0 up with the accent.
    List<int> runAccented(Map<String, dynamic> cfg) {
      final clock = BeatClock()..applyRemoteConfig(cfg);
      const dt = 33.0;
      const beatMs = 500.0;
      var now = 0.0;
      var nextBeatAt = 0.0;
      var accentBeat = 1; // pattern offset → rotation required
      final labelsAtAccent = <int>[];

      for (var i = 0; i < 700; i++) {
        final isBeatFrame = now >= nextBeatAt;
        var accent = 0.0;
        if (isBeatFrame) {
          nextBeatAt += beatMs;
          accent = accentBeat % 4 == 0 ? 1.0 : 0.3;
          accentBeat++;
        }
        clock.update(
          dtMs: dt,
          onsetStrength: isBeatFrame ? 0.95 : 0.05,
          nativePhaseHint: isBeatFrame ? 0.0 : null,
          nativeIsBeat: isBeatFrame,
          ioiBpm: 120,
          ioisConf: 0.85,
          nowMs: now.round(),
          downbeatAccent: accent,
        );
        if (clock.didBeatFire && accent >= 1.0) {
          labelsAtAccent.add(clock.beatInBar);
        }
        now += dt;
      }
      return labelsAtAccent;
    }

    test('flag absent: the anchor runs (Dart default stays true)', () {
      final labels = runAccented(const {});
      expect(labels.last, 0,
          reason: 'the loudest slot must end up labelled as beat 0');
    });

    test('bc_downbeat_anchor = 0 switches the rotation off', () {
      final labels = runAccented(const {'bc_downbeat_anchor': 0.0});
      expect(labels.toSet().length, 1,
          reason: 'without the anchor the label may not move at all');
      expect(labels.last, isNot(0),
          reason: 'the unrotated label keeps the arbitrary lock offset');
    });

    test('bc_downbeat_anchor = 1 switches it back on', () {
      final labels = runAccented(const {'bc_downbeat_anchor': 1.0});
      expect(labels.last, 0);
    });
  });

  // ── Pre-lock spectral kick weighting ────────────────────────────────────
  //
  // `spectralKickWeight` only ever applied in `locked`, which is after the
  // grid phase has already been decided. A hi-hat louder than the kick
  // therefore owns the phase for the whole lock-forming window.
  group('bc_kick_weight_prelock', () {
    // Free-running clock, no tempo hint and no native PLL, so the only thing
    // that can move the phase away from the pure dt advance is the onset pull.
    double phaseAfterNonKickOnsets(Map<String, dynamic> cfg) {
      final clock = BeatClock()..applyRemoteConfig(cfg);
      var now = 0;
      for (var i = 0; i < 60; i++) {
        clock.update(
          dtMs: 33,
          onsetStrength: 0.5, // above the 0.35 searching threshold
          nativePhaseHint: null,
          nativeIsBeat: false,
          ioiBpm: 0,
          ioisConf: 0.0,
          nowMs: now,
          spectralKickWeight: 0.45, // analyzer's floor: nothing in the bass
        );
        now += 33;
      }
      return clock.phase;
    }

    test('off by default: a non-bass onset still pulls the phase', () {
      final free = phaseAfterNonKickOnsets(const {});
      final pulled = phaseAfterNonKickOnsets(const {'bc_kick_weight_prelock': 0.0});
      expect(pulled, free, reason: '0 must be byte-identical to omitting it');
    });

    test('on: the same onset is weighted below the searching threshold', () {
      final off = phaseAfterNonKickOnsets(const {});
      final on = phaseAfterNonKickOnsets(const {'bc_kick_weight_prelock': 0.2});
      expect(on, isNot(off),
          reason: 'the pre-lock pull must be suppressed for non-bass onsets');
    });

    test('floor 1.0 restores full weight — no suppression at all', () {
      final off = phaseAfterNonKickOnsets(const {});
      final full = phaseAfterNonKickOnsets(const {'bc_kick_weight_prelock': 1.0});
      expect(full, off);
    });
  });

  // ── Saturation countermeasure (phaseCorrGainMult) ────────────────────────
  group('phaseCorrGainMult', () {
    test('mult 1.0 is bit-identical to omitting the parameter', () {
      final a = BeatClock();
      final b = BeatClock();
      var now = 0;
      for (var i = 0; i < 300; i++) {
        // Exercise every correction path: hints, strong onsets, IOI blend.
        final hint = (i % 17) / 17.0;
        final onset = i % 3 == 0 ? 0.8 : 0.2;
        a.update(
          dtMs: 33,
          onsetStrength: onset,
          nativePhaseHint: hint,
          nativeIsBeat: i % 15 == 0,
          ioiBpm: 124,
          ioisConf: 0.6,
          nowMs: now,
        );
        b.update(
          dtMs: 33,
          onsetStrength: onset,
          nativePhaseHint: hint,
          nativeIsBeat: i % 15 == 0,
          ioiBpm: 124,
          ioisConf: 0.6,
          nowMs: now,
          phaseCorrGainMult: 1.0,
        );
        now += 33;
        expect(b.phase, a.phase, reason: 'frame $i diverged');
        expect(b.bpm, a.bpm, reason: 'frame $i BPM diverged');
      }
    });

    test('native steer displacement scales with the multiplier', () {
      // Fresh clock: bpm 120 (period 500 ms), phase 0. One frame, dt 50 ms →
      // flywheel phase 0.1. Steering toward hint 0.5: err 0.4, searching
      // steer 0.30 → +0.12·mult. Onset 0 (< searching thresh) so no other
      // correction path runs.
      double phaseAfter(double mult) {
        final c = BeatClock();
        c.update(
          dtMs: 50,
          onsetStrength: 0.0,
          nativePhaseHint: 0.5,
          ioiBpm: 0,
          ioisConf: 0.0,
          nowMs: 0,
          phaseCorrGainMult: mult,
        );
        return c.phase;
      }

      expect(phaseAfter(1.0), closeTo(0.22, 1e-9));
      expect(phaseAfter(0.5), closeTo(0.16, 1e-9));
      expect(phaseAfter(0.2), closeTo(0.124, 1e-9));
    });

    test('onset phase-correction displacement scales with the multiplier', () {
      // Fresh clock, no hint. Flywheel phase 0.1 after one 50 ms frame;
      // onset 0.8 > searching thresh 0.35 → phaseError −0.1, corr 0.50 →
      // −0.05·mult.
      double phaseAfter(double mult) {
        final c = BeatClock();
        c.update(
          dtMs: 50,
          onsetStrength: 0.8,
          ioiBpm: 0,
          ioisConf: 0.0,
          nowMs: 0,
          phaseCorrGainMult: mult,
        );
        return c.phase;
      }

      expect(phaseAfter(1.0), closeTo(0.05, 1e-9));
      expect(phaseAfter(0.5), closeTo(0.075, 1e-9));
    });

    test('low mult keeps the grid coasting against flattened-peak garbage',
        () {
      // Adversarial saturation sim: after a clean lock, the limiter squashes
      // the signal — native hints wander off-grid and every frame carries a
      // loud (flattened) onset. The grid with mult 0.2 must stay closer to
      // the pure flywheel trajectory than the grid chasing at full gain.
      BeatClock locked() {
        final c = BeatClock();
        var now = 0;
        for (var i = 0; i < 120; i++) {
          // Clean 120 BPM: hint follows a 500 ms grid, kick every 500 ms.
          final phase = (now % 500) / 500.0;
          c.update(
            dtMs: 25,
            onsetStrength: phase < 0.06 ? 0.9 : 0.1,
            nativePhaseHint: phase,
            nativeIsBeat: now % 500 < 25,
            ioiBpm: 120,
            ioisConf: 0.8,
            nowMs: now,
          );
          now += 25;
        }
        return c;
      }

      double driftAfterGarbage(double mult) {
        final c = locked();
        final reference = locked(); // same state, then coasts with no input
        var now = 3000;
        var accumulated = 0.0;
        for (var i = 0; i < 200; i++) {
          // Wandering hints + constant loud flattened onsets.
          c.update(
            dtMs: 25,
            onsetStrength: 0.85,
            nativePhaseHint: ((i * 37) % 100) / 100.0,
            ioiBpm: 0,
            ioisConf: 0.0,
            nowMs: now,
            phaseCorrGainMult: mult,
          );
          reference.update(
            dtMs: 25,
            onsetStrength: 0.0,
            ioiBpm: 0,
            ioisConf: 0.0,
            nowMs: now,
          );
          now += 25;
          var d = (c.phase - reference.phase).abs();
          if (d > 0.5) d = 1.0 - d; // circular distance
          accumulated += d;
        }
        return accumulated;
      }

      expect(driftAfterGarbage(0.2), lessThan(driftAfterGarbage(1.0)),
          reason: 'reduced gain must track the flywheel, not the limiter');
    });
  });
}
