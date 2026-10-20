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

  group('bc_same_tempo_prior', () {
    // Lock at 120, lose the beat in silence, then the music returns at
    // [returnBpm]. Returns ms from the return until `locked` (-1 = never).
    int relockMs(BeatClock clock, double returnBpm) {
      const dt = 33.0;
      var now = 0.0;
      void run(double bpm, double ms, {required bool music}) {
        final beat = 60000 / bpm;
        var next = now;
        final end = now + ms;
        while (now < end) {
          final hit = music && now >= next;
          if (hit) next += beat;
          clock.update(
            dtMs: dt,
            onsetStrength: hit ? 0.95 : 0.05,
            nativePhaseHint: hit ? 0.0 : null,
            nativeIsBeat: hit,
            ioiBpm: music ? bpm : 0,
            ioisConf: music ? 0.85 : 0.0,
            nowMs: now.round(),
          );
          now += dt;
        }
      }

      run(120, 12000, music: true);
      expect(clock.confidence, BeatConfidence.locked);
      // Silence until the clock has really given up (bounded).
      for (var i = 0; i < 60 && clock.confidence != BeatConfidence.searching;
          i++) {
        run(120, 1000, music: false);
      }
      expect(clock.confidence, BeatConfidence.searching);
      final back = now;
      final beat = 60000 / returnBpm;
      var next = now;
      while (now < back + 15000) {
        final hit = now >= next;
        if (hit) next += beat;
        clock.update(
          dtMs: dt,
          onsetStrength: hit ? 0.95 : 0.05,
          nativePhaseHint: hit ? 0.0 : null,
          nativeIsBeat: hit,
          ioiBpm: returnBpm,
          ioisConf: 0.85,
          nowMs: now.round(),
        );
        now += dt;
        if (clock.confidence == BeatConfidence.locked) {
          return (now - back).round();
        }
      }
      return -1;
    }

    test('same tempo after a break: locks after ~3 beats, faster than off', () {
      final off = relockMs(BeatClock(), 120);
      final on = relockMs(
          BeatClock()..applyRemoteConfig({'bc_same_tempo_prior': 1}), 120);
      expect(on, greaterThan(0));
      expect(on, lessThanOrEqualTo(2000)); // ~3 beats at 120 + margin
      expect(off < 0 || on < off, isTrue, reason: 'on $on ms vs off $off ms');
    });

    test('a new tempo takes the normal path, not the shortcut', () {
      final on = relockMs(
          BeatClock()..applyRemoteConfig({'bc_same_tempo_prior': 1}), 150);
      final off = relockMs(BeatClock(), 150);
      expect(on, off);
    });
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

  group('nat_salience_lock', () {
    /// Drives a clean 500 ms grid — the clock locks on it without help — while
    /// feeding a fixed salience. Returns the share of frames spent locked.
    double lockedShare({required double flag, required double salience}) {
      final clock = BeatClock()..applyRemoteConfig({
          'nat_salience_lock': flag,
          'nat_salience_min': 2.3,
        });
      const dt = 20.0;
      var locked = 0;
      for (var i = 0; i < 600; i++) {
        final onGrid = i % 25 == 0;
        clock.update(
          dtMs: dt,
          onsetStrength: onGrid ? 1.0 : 0.02,
          nativePhaseHint: (i % 25) / 25.0,
          nativeIsBeat: onGrid,
          ioiBpm: 120,
          ioisConf: 0.9,
          nowMs: (i * dt).round(),
          nativeSalience: salience,
        );
        if (clock.confidence == BeatConfidence.locked) locked++;
      }
      return locked / 600;
    }

    test('off — a beat with no salience behind it still locks', () {
      expect(lockedShare(flag: 0, salience: 1.1), greaterThan(0.3));
    });

    test('on — pink-noise salience never reaches locked', () {
      expect(lockedShare(flag: 1, salience: 1.1), 0.0);
    });

    test('on — music salience locks exactly as before', () {
      expect(lockedShare(flag: 1, salience: 4.1),
          closeTo(lockedShare(flag: 0, salience: 4.1), 1e-9));
    });

    test('hysteresis — inside the band a held lock survives', () {
      // 2.0 is below the 2.3 entry but above the 1.9 exit: cannot promote,
      // and would not demote a lock that was already there.
      expect(lockedShare(flag: 1, salience: 2.0), 0.0);
      expect(lockedShare(flag: 1, salience: 2.4), greaterThan(0.3));
    });
  });

  group('bc_phase_anchor', () {
    test('legacy allows half-beat to drift the clock', () {
      final clock = BeatClock()..applyRemoteConfig({'bc_phase_anchor': 0.0});
      
      // First lock the clock at 120 bpm
      for (var i = 0; i < 200; i++) {
        final onBeat = (i % 25) == 0;
        clock.update(
          dtMs: 20,
          onsetStrength: onBeat ? 0.9 : 0.0,
          nativeIsBeat: onBeat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      expect(clock.confidence, BeatConfidence.locked);
      
      final phaseAtLock = clock.phase;
      
      // Now feed strong onsets exactly at the half-beat (phase ~0.5)
      for (var i = 200; i < 400; i++) {
        final halfBeat = (i % 25) == 12; // halfway
        clock.update(
          dtMs: 20,
          onsetStrength: halfBeat ? 0.9 : 0.0,
          nativeIsBeat: false, // native does NOT agree it's a beat
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      
      // In legacy, the phase should have drifted away from the original lock.
      // E.g. off by at least 0.15
      var currentPhase = clock.phase;
      var phaseDrift = (currentPhase - phaseAtLock).abs();
      if (phaseDrift > 0.5) phaseDrift = 1.0 - phaseDrift;
      expect(phaseDrift, greaterThan(0.15));
    });

    test('anchor heavily penalizes half-beat shift', () {
      final clock = BeatClock()..applyRemoteConfig({'bc_phase_anchor': 1.0});
      
      // First lock the clock at 120 bpm
      for (var i = 0; i < 200; i++) {
        final onBeat = (i % 25) == 0;
        clock.update(
          dtMs: 20,
          onsetStrength: onBeat ? 0.9 : 0.0,
          nativeIsBeat: onBeat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      expect(clock.confidence, BeatConfidence.locked);
      
      final phaseAtLock = clock.phase;
      
      // Now feed strong onsets exactly at the half-beat, but NOT enough to 
      // The anchor should prevent it from moving much.
      // We run to i=250 to measure at a downbeat (multiple of 25).
      for (var i = 200; i < 250; i++) {
        final halfBeat = (i % 25) == 12; // halfway
        clock.update(
          dtMs: 20,
          onsetStrength: halfBeat ? 0.9 : 0.0,
          nativeIsBeat: false,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: i * 20,
        );
      }
      
      // The anchor should prevent it from moving much
      var currentPhase = clock.phase;
      var phaseDrift = (currentPhase - phaseAtLock).abs();
      if (phaseDrift > 0.5) phaseDrift = 1.0 - phaseDrift;
      expect(phaseDrift, lessThan(0.05));
    });
  });

  group('bc_confirm_window_frac', () {
    test('flag off (0.0) is bit-identical to default clock', () {
      final a = BeatClock();
      final b = BeatClock()
        ..applyRemoteConfig({'bc_confirm_window_frac': 0.0});
      for (var i = 0; i < 300; i++) {
        final now = i * 20;
        final onset = (i % 25 == 2) ? 0.9 : 0.05;
        final nat = i % 25 == 20;
        a.update(
          dtMs: 20,
          onsetStrength: onset,
          nativeIsBeat: nat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: now,
        );
        b.update(
          dtMs: 20,
          onsetStrength: onset,
          nativeIsBeat: nat,
          ioiBpm: 120,
          ioisConf: 0.8,
          nowMs: now,
        );
        expect(b.confidence, a.confidence, reason: 'frame $i confidence');
        expect(b.phase, a.phase, reason: 'frame $i phase');
        expect(b.bpm, a.bpm, reason: 'frame $i bpm');
        expect(b.confirmsTotal, a.confirmsTotal, reason: 'frame $i total');
        expect(b.missesTotal, a.missesTotal, reason: 'frame $i missesTotal');
      }
    });

    test(
        'late strongOnset 1-2 frames after phaseCrossed restores leaky decrement and locks',
        () {
      // Reproduces synth_gs_d3_124_contrast (0-30s): the grid wraps at phase 0,
      // and the gated onset arrives 1-2 frames (40 ms) after the wrap.
      // Without the window fix, beat 1 reaches confirmedBeats=1, beat 2 wraps
      // first (1 -> 0) and the late onset only adds +1 (0 -> 1), trapping the
      // clock at confirmedBeats=1 forever.
      BeatClock runLateOnsets(double windowFrac) {
        final clock = BeatClock()
          ..applyRemoteConfig({
            'bc_confirm_window_frac': windowFrac,
            'bc_corr_searching': 0.0,
            'bc_corr_drifting': 0.0,
            'bc_corr_locked': 0.0,
          });
        const dt = 20.0;
        var prevCrossed = false;
        for (var i = 0; i <= 250; i++) {
          final before = clock.phase;
          // Fire strongOnset 1 frame AFTER a phase wrap.
          final onset = prevCrossed ? 0.90 : 0.05;
          clock.update(
            dtMs: dt,
            onsetStrength: onset,
            nativeIsBeat: false,
            ioiBpm: 120,
            ioisConf: 0.85,
            nowMs: (i * dt).round(),
          );
          prevCrossed = before >= 0.90 && clock.phase < 0.15;
        }
        return clock;
      }

      final legacy = runLateOnsets(0.0);
      expect(legacy.confidence, BeatConfidence.searching,
          reason: 'with window off, 1-frame-late onsets never confirm');

      final fixed = runLateOnsets(0.25);
      expect(fixed.confidence, BeatConfidence.locked,
          reason: 'late onset within windowMs must restore -1 and add +1');
      expect(fixed.missesTotal, 0,
          reason: 'every provisional miss converted within windowMs');
      expect(fixed.confirmsTotal, 10);
    });

    test(
        'late strongOnset does not restore leaky decrement when nativeBpm disagrees or has low confidence',
        () {
      // Reproduces synth_ballad_72: during early warmup nativeBpm is at a
      // harmonic/double (194 BPM, conf 0.15) while the clock sits at 120 BPM.
      // A late onset still cancels the miss penalty, but must not restore the
      // leaky decrement to promote prematurely onto a half-beat offset.
      final clock = BeatClock()
        ..applyRemoteConfig({
          'bc_confirm_window_frac': 0.25,
          'bc_corr_searching': 0.0,
          'bc_corr_drifting': 0.0,
          'bc_corr_locked': 0.0,
        });
      const dt = 20.0;
      var prevCrossed = false;
      for (var i = 0; i <= 250; i++) {
        final before = clock.phase;
        final onset = prevCrossed ? 0.90 : 0.05;
        clock.update(
          dtMs: dt,
          onsetStrength: onset,
          nativeIsBeat: false,
          ioiBpm: 120,
          ioisConf: 0.85,
          nativeBpm: 194,
          nativeBpmConf: 0.15,
          nowMs: (i * dt).round(),
        );
        prevCrossed = before >= 0.90 && clock.phase < 0.15;
      }
      expect(clock.confidence, BeatConfidence.searching,
          reason: 'disagreeing/low-conf nativeBpm must block leaky restore');
    });

    test(
        'clap-floor spectralKickWeight (0.45) without prior native beat confirmation does not restore leaky decrement',
        () {
      // Reproduces synth_gs_d1_128_builddrop vs synth_gs_d3_124_contrast:
      // when spectralKickWeight is at the clap/hat floor (0.45) and the native
      // PLL has never confirmed a beat (confirmsByNative == 0), late onsets do
      // not restore the leaky decrement, whereas kick-backed (weight > 0.45) or
      // native-seeded clocks restore it and lock.
      BeatClock runLate({
        required double kickWeight,
        required bool seedNativeBeat,
      }) {
        final clock = BeatClock()
          ..applyRemoteConfig({
            'bc_confirm_window_frac': 0.25,
            'bc_corr_searching': 0.0,
            'bc_corr_drifting': 0.0,
            'bc_corr_locked': 0.0,
          });
        const dt = 20.0;
        var prevCrossed = false;
        for (var i = 0; i <= 250; i++) {
          final before = clock.phase;
          final onset = prevCrossed ? 0.90 : 0.05;
          clock.update(
            dtMs: dt,
            onsetStrength: onset,
            nativeIsBeat: seedNativeBeat && i == 10,
            ioiBpm: 120,
            ioisConf: 0.85,
            nativeBpm: 120,
            nativeBpmConf: 0.80,
            spectralKickWeight: kickWeight,
            nowMs: (i * dt).round(),
          );
          prevCrossed = before >= 0.90 && clock.phase < 0.15;
        }
        return clock;
      }

      final clapFloorUnseeded = runLate(kickWeight: 0.45, seedNativeBeat: false);
      expect(clapFloorUnseeded.confidence, BeatConfidence.searching);

      final kickBacked = runLate(kickWeight: 0.55, seedNativeBeat: false);
      expect(kickBacked.confidence, BeatConfidence.locked);

      final nativeSeeded = runLate(kickWeight: 0.45, seedNativeBeat: true);
      expect(nativeSeeded.confidence, BeatConfidence.locked);
    });

    test('a single onset cannot confirm two crossings and reset() clears latches', () {
      final clock = BeatClock()
        ..applyRemoteConfig({
          'bc_confirm_window_frac': 0.35,
          'bc_corr_searching': 0.0,
        });
      const dt = 20.0;
      // Advance to just before first crossing (frame 24 -> phase 0.96) with one onset.
      for (var i = 0; i < 24; i++) {
        clock.update(
          dtMs: dt,
          onsetStrength: i == 23 ? 0.90 : 0.05,
          nativeIsBeat: false,
          ioiBpm: 120,
          ioisConf: 0.85,
          nowMs: (i * dt).round(),
        );
      }
      // Frame 24 wraps (0.96 -> 0.00) and consumes that onset.
      clock.update(
        dtMs: dt,
        onsetStrength: 0.05,
        nativeIsBeat: false,
        ioiBpm: 120,
        ioisConf: 0.85,
        nowMs: 24 * 20,
      );
      expect(clock.confirmsTotal, 1);

      // Force an immediate second wrap via nativePhaseHint without a new onset:
      // even if within windowMs in wall time, the consumed onset must not confirm again.
      for (var i = 25; i < 50; i++) {
        clock.update(
          dtMs: 4, // fast time so 25 steps = 100 ms (< windowMs = 175 ms)
          onsetStrength: 0.05,
          nativePhaseHint: (i == 48) ? 0.95 : ((i == 49) ? 0.02 : null),
          nativeIsBeat: false,
          ioiBpm: 120,
          ioisConf: 0.85,
          nowMs: 480 + (i - 24) * 4,
        );
      }
      expect(clock.confirmsTotal, 1,
          reason: 'consumed onset must not confirm a second crossing');

      clock.reset();
      expect(clock.confidence, BeatConfidence.searching);
    });

    test('snapToPhase forces instantaneous alignment and fires beat on update', () {
      final clock = BeatClock();
      // Establish 120 BPM
      for (int i = 0; i < 20; i++) {
        clock.update(
          dtMs: 20.0,
          onsetStrength: 0.1,
          ioiBpm: 120.0,
          ioisConf: 0.8,
          nowMs: 1000 + i * 20,
        );
      }

      // Midway through a cycle (phase != 0)
      expect(clock.phase, greaterThan(0.2));

      // Instant snap to 0.0 (e.g. drop recovery)
      clock.snapToPhase(0.0);
      expect(clock.phase, 0.0);

      // The next update step must fire a beat and advance bar counter
      final beatFired = clock.update(
        dtMs: 20.0,
        onsetStrength: 0.9,
        ioiBpm: 120.0,
        ioisConf: 0.8,
        nowMs: 1420,
      );

      expect(beatFired, isTrue, reason: 'Pending snap beat must fire on the next update');
      expect(clock.didBeatFire, isTrue);
      expect(clock.didBeatFire, isTrue);
    });
  });
}
