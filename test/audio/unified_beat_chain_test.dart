import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/unified_beat_chain.dart';

void main() {
  group('beatWindowMs', () {
    test('is wide while not locked', () {
      final w = beatWindowMs(
          locked: false, msSinceLock: 0, beatIntervalMs: 500);
      expect(w, closeTo(500 * 0.18, 1e-9));
    });

    test('narrows from wide to narrow as the lock settles', () {
      final atLock = beatWindowMs(
          locked: true, msSinceLock: 0, beatIntervalMs: 500);
      final mid = beatWindowMs(
          locked: true, msSinceLock: 2000, beatIntervalMs: 500);
      final settled = beatWindowMs(
          locked: true, msSinceLock: 4000, beatIntervalMs: 500);
      expect(atLock, closeTo(500 * 0.18, 1e-9));
      expect(settled, closeTo(500 * 0.06, 1e-9));
      expect(mid, lessThan(atLock));
      expect(mid, greaterThan(settled));
    });

    test('clamps past settleMs to the narrow window', () {
      final w = beatWindowMs(
          locked: true, msSinceLock: 999999, beatIntervalMs: 500);
      expect(w, closeTo(500 * 0.06, 1e-9));
    });
  });

  group('confidenceTier', () {
    test('reset on silence', () {
      expect(
        confidenceTier(
            clarity: 0.9, gridTrust: 0.9, bpmConf: 0.9, isSilent: true),
        BeatChainDecision.reset,
      );
    });

    test('reset on unknown tempo', () {
      expect(
        confidenceTier(
            clarity: 0.9, gridTrust: 0.9, bpmConf: 0.05, isSilent: false),
        BeatChainDecision.reset,
      );
    });

    test('fire on strong clarity', () {
      expect(
        confidenceTier(
            clarity: 0.6, gridTrust: 0.0, bpmConf: 0.8, isSilent: false),
        BeatChainDecision.fire,
      );
    });

    test('fire on strong grid trust even with weak live clarity', () {
      expect(
        confidenceTier(
            clarity: 0.1, gridTrust: 0.7, bpmConf: 0.8, isSilent: false),
        BeatChainDecision.fire,
      );
    });

    test('coast in the uncertain middle band', () {
      expect(
        confidenceTier(
            clarity: 0.3, gridTrust: 0.3, bpmConf: 0.8, isSilent: false),
        BeatChainDecision.coast,
      );
    });
  });

  group('beatDue', () {
    test('not due before the window opens', () {
      expect(beatDue(nowMs: 400, nextMs: 500, toleranceMs: 30), isFalse);
    });
    test('due inside the early tolerance', () {
      expect(beatDue(nowMs: 475, nextMs: 500, toleranceMs: 30), isTrue);
    });
    test('due at/after the scheduled time', () {
      expect(beatDue(nowMs: 510, nextMs: 500, toleranceMs: 0), isTrue);
    });
  });

  group('advanceSchedule', () {
    test('steps to the next future beat', () {
      expect(
        advanceSchedule(
            nowMs: 510, nextMs: 500, stepMs: 500, maxCoastSteps: 8),
        closeTo(1000, 1e-9),
      );
    });

    test('skips multiple missed beats', () {
      expect(
        advanceSchedule(
            nowMs: 1600, nextMs: 500, stepMs: 500, maxCoastSteps: 8),
        closeTo(2000, 1e-9),
      );
    });

    test('resyncs one step ahead when far behind', () {
      // 10 beats behind with maxCoastSteps 8 → resync, do not loop to catch up.
      final next = advanceSchedule(
          nowMs: 5500, nextMs: 0, stepMs: 500, maxCoastSteps: 8);
      expect(next, closeTo(6000, 1e-9));
    });

    test('non-positive step yields a nudge', () {
      expect(
        advanceSchedule(nowMs: 100, nextMs: 0, stepMs: 0, maxCoastSteps: 8),
        closeTo(101, 1e-9),
      );
    });
  });

  group('UnifiedBeatChain.step', () {
    test('due marks exactly one frame per grid beat', () {
      // ColorMetronome counts colour beats off this flag, so a missed or a
      // doubled `due` slips the cadence phase permanently.
      final c = UnifiedBeatChain();
      var due = 0;
      var frames = 0;
      // 120 BPM, 20 ms frames, 10 s: 20 beats' worth of grid.
      for (var t = 1000.0; t < 11000.0; t += 20) {
        final r = c.step(
          nowMs: t,
          bpm: 120,
          bpmConf: 0.8,
          msToNextBeat: 500 - (t - 1000) % 500,
          locked: true,
          clarity: 0.7,
          gridTrust: 0.7,
          isSilent: false,
        );
        frames++;
        if (r.due) due++;
        if (r.decision == BeatChainDecision.reset) fail('unexpected reset');
      }
      expect(frames, 500);
      expect(due, inInclusiveRange(19, 21));
    });

    test('a silent frame is never due', () {
      final c = UnifiedBeatChain();
      final r = c.step(
        nowMs: 1000,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 100,
        locked: true,
        clarity: 0.0,
        gridTrust: 0.0,
        isSilent: true,
      );
      expect(r.due, isFalse);
    });

    test('resets and clears schedule when silent', () {
      final c = UnifiedBeatChain();
      final r = c.step(
        nowMs: 1000,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 100,
        locked: true,
        clarity: 0.0,
        gridTrust: 0.0,
        isSilent: true,
      );
      expect(r.decision, BeatChainDecision.reset);
      expect(c.nextBeatMs, 0);
    });

    test('coasts before the beat is due, fires when due with confidence', () {
      final c = UnifiedBeatChain();
      // First frame seeds the schedule 200ms out → coast.
      final r1 = c.step(
        nowMs: 1000,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 200,
        locked: true,
        clarity: 0.7,
        gridTrust: 0.7,
        isSilent: false,
      );
      expect(r1.decision, BeatChainDecision.coast);
      expect(c.nextBeatMs, closeTo(1200, 1e-9));

      // Frame at the scheduled beat → fire.
      final r2 = c.step(
        nowMs: 1200,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 0,
        locked: true,
        clarity: 0.7,
        gridTrust: 0.7,
        isSilent: false,
      );
      expect(r2.decision, BeatChainDecision.fire);
    });

    test('fires on-grid at a due beat while locked even when evidence is weak',
        () {
      final c = UnifiedBeatChain();
      c.step(
        nowMs: 1000,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 200,
        locked: true,
        clarity: 0.3, // middle band → coast tier
        gridTrust: 0.3,
        isSilent: false,
      );
      final due = c.step(
        nowMs: 1200,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 0,
        locked: true,
        clarity: 0.3,
        gridTrust: 0.3,
        isSilent: false,
      );
      // Locked grid is authoritative: fire on the due beat, tagged forced
      // because the live tier was only COAST (weak evidence, on-grid swap).
      expect(due.decision, BeatChainDecision.fire);
      expect(due.forced, isTrue);
    });

    test('never freezes: schedule advances even while coasting weakly', () {
      final c = UnifiedBeatChain();
      c.step(
        nowMs: 1000,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 200,
        locked: true,
        clarity: 0.3,
        gridTrust: 0.3,
        isSilent: false,
      );
      final before = c.nextBeatMs; // 1200
      c.step(
        nowMs: 1200,
        bpm: 120,
        bpmConf: 0.8,
        msToNextBeat: 0,
        locked: true,
        clarity: 0.3,
        gridTrust: 0.3,
        isSilent: false,
      );
      expect(c.nextBeatMs, greaterThan(before)); // advanced to ~1700
    });

    test('steady 120 BPM with strong evidence fires about once per beat', () {
      final c = UnifiedBeatChain();
      const bpm = 120.0;
      const beatMs = 500.0;
      const frameMs = 1000.0 / 60.0; // ~60 fps
      var now = 0.0;
      var fires = 0;
      var lastFire = -1.0;
      var minGap = double.infinity;
      // True phase: a beat at every multiple of beatMs.
      for (int i = 0; i < 60 * 6; i++) {
        // 6 seconds
        final sinceBeat = now % beatMs;
        final msToNext = sinceBeat == 0 ? 0.0 : beatMs - sinceBeat;
        final r = c.step(
          nowMs: now,
          bpm: bpm,
          bpmConf: 0.85,
          msToNextBeat: msToNext,
          locked: true,
          clarity: 0.7,
          gridTrust: 0.7,
          isSilent: false,
        );
        if (r.decision == BeatChainDecision.fire) {
          fires++;
          if (lastFire >= 0) minGap = (now - lastFire) < minGap ? now - lastFire : minGap;
          lastFire = now;
        }
        now += frameMs;
      }
      // ~12 beats in 6 s. Allow a small tolerance for window edges.
      expect(fires, inInclusiveRange(10, 13));
      // No double-fire faster than the anti-strobe floor.
      expect(minGap, greaterThanOrEqualTo(250));
    });

    test('while locked, fires on every due beat; weak evidence is tagged forced',
        () {
      final c = UnifiedBeatChain();
      const bpm = 120.0; // 500 ms / beat
      // Seed + one confident fire so _lastFireMs is set.
      c.step(
        nowMs: 1000, bpm: bpm, bpmConf: 0.8, msToNextBeat: 200,
        locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
      );
      final firstFire = c.step(
        nowMs: 1200, bpm: bpm, bpmConf: 0.8, msToNextBeat: 0,
        locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
      );
      expect(firstFire.decision, BeatChainDecision.fire);
      expect(firstFire.forced, isFalse); // strong evidence → confident fire

      // Weak evidence at each subsequent due beat: still fires on the trusted
      // grid (no mid-song hold), now tagged forced (weak-on-grid).
      BeatChainResult r = firstFire;
      final fires = <double>[];
      for (final now in [1700.0, 2200.0, 2700.0, 3200.0]) {
        r = c.step(
          nowMs: now, bpm: bpm, bpmConf: 0.8, msToNextBeat: 0,
          locked: true, clarity: 0.3, gridTrust: 0.3, isSilent: false,
        );
        if (r.decision == BeatChainDecision.fire) fires.add(now);
      }
      expect(fires, [1700.0, 2200.0, 2700.0, 3200.0]);
      expect(r.forced, isTrue);
    });

    test('fireLeadMs fires the beat earlier than the plain window allows', () {
      BeatChainResult stepAt(UnifiedBeatChain c, double now, double toNext,
          {double lead = 0}) =>
          c.step(
            nowMs: now, bpm: 120, bpmConf: 0.8, msToNextBeat: toNext,
            locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
            fireLeadMs: lead,
          );
      // Fresh lock → wide window 500*0.18 = 90 ms. Beat scheduled at 1200.
      // At now=1080 the plain chain is NOT due (due from 1110); with a 40 ms
      // lead the effective clock 1120 is inside the window → early fire.
      final plain = UnifiedBeatChain();
      stepAt(plain, 1000, 200);
      expect(stepAt(plain, 1080, 120).decision, BeatChainDecision.coast);

      final led = UnifiedBeatChain();
      stepAt(led, 1000, 200, lead: 40);
      expect(stepAt(led, 1080, 120, lead: 40).decision, BeatChainDecision.fire);
    });

    test('fireLeadMs consumes the led beat — no second fire at wall-clock time',
        () {
      final c = UnifiedBeatChain();
      BeatChainResult stepAt(double now, double toNext) => c.step(
            nowMs: now, bpm: 120, bpmConf: 0.8, msToNextBeat: toNext,
            locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
            fireLeadMs: 40,
          );
      stepAt(1000, 200); // seed schedule at 1200
      expect(stepAt(1080, 120).decision, BeatChainDecision.fire); // led fire
      // Wall clock reaches / passes the original beat: the schedule advance +
      // anti-strobe floor absorb the led beat, so no double fire happens.
      expect(stepAt(1200, 500).decision, BeatChainDecision.coast);
      expect(stepAt(1250, 450).decision, BeatChainDecision.coast);
    });

    test('steady 120 BPM with fireLeadMs still fires about once per beat', () {
      final c = UnifiedBeatChain();
      const beatMs = 500.0;
      const frameMs = 1000.0 / 60.0;
      var now = 0.0;
      var fires = 0;
      var lastFire = -1.0;
      var minGap = double.infinity;
      for (int i = 0; i < 60 * 6; i++) {
        final sinceBeat = now % beatMs;
        final msToNext = sinceBeat == 0 ? 0.0 : beatMs - sinceBeat;
        final r = c.step(
          nowMs: now, bpm: 120, bpmConf: 0.85, msToNextBeat: msToNext,
          locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
          fireLeadMs: 40,
        );
        if (r.decision == BeatChainDecision.fire) {
          fires++;
          if (lastFire >= 0) {
            minGap = (now - lastFire) < minGap ? now - lastFire : minGap;
          }
          lastFire = now;
        }
        now += frameMs;
      }
      expect(fires, inInclusiveRange(10, 13));
      expect(minGap, greaterThanOrEqualTo(250));
    });

    test(
        'stalled msToNextBeat cannot livelock the schedule — capped forward '
        'pull keeps fires on the flywheel grid, not off-phase rescues', () {
      final c = UnifiedBeatChain();
      const beatMs = 500.0;
      const frameMs = 1000.0 / 60.0;
      // A swap happened at t=1000 (e.g. wake swap); from then on BeatClock's
      // msToNextBeat is stuck at a constant 200 ms ahead (observed on-device
      // at max volume). Uncapped, the per-frame gentle pull dragged the
      // schedule along with the wall clock, so the due test never passed —
      // zero fires, then only off-grid liveness rescues. With the forward
      // pull capped at half wall speed the clock always catches up: fires
      // keep beat cadence and stay UN-forced (regular due-path fires).
      c.notePriorFire(1000);
      final fireTimes = <double>[];
      final forcedFlags = <bool>[];
      var now = 1000.0;
      while (now < 4000) {
        final r = c.step(
          nowMs: now, bpm: 120, bpmConf: 0.85, msToNextBeat: 200,
          locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
          fireLeadMs: 40,
        );
        if (r.decision == BeatChainDecision.fire) {
          fireTimes.add(now);
          forcedFlags.add(r.forced);
        }
        now += frameMs;
      }
      expect(fireTimes.length, inInclusiveRange(4, 8));
      // Liveness guarantee: no silent stretch ever exceeds the stale-fire
      // floor (plus one frame of slack).
      var prev = 1000.0;
      for (final t in fireTimes) {
        expect(t - prev,
            lessThan(beatMs * kChainStaleFireBeats + 2 * frameMs));
        expect(t - prev, greaterThanOrEqualTo(250)); // anti-strobe
        prev = t;
      }
      // The fires come from the due path (flywheel grid), not forced rescues.
      expect(forcedFlags, everyElement(isFalse));
    });

    test('liveness floor still honours absoluteMinGapMs', () {
      final c = UnifiedBeatChain();
      const frameMs = 1000.0 / 60.0;
      c.notePriorFire(1000);
      double? firstFire;
      var now = 1000.0;
      while (now < 4000 && firstFire == null) {
        final r = c.step(
          nowMs: now, bpm: 120, bpmConf: 0.85, msToNextBeat: 200,
          locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
          // Gap floor above the 875 ms stale-fire floor — the rescue must
          // wait for it.
          absoluteMinGapMs: 1000,
        );
        if (r.decision == BeatChainDecision.fire) firstFire = now;
        now += frameMs;
      }
      expect(firstFire, isNotNull);
      expect(firstFire! - 1000, greaterThanOrEqualTo(1000));
    });

    test('fireEveryBeatWhenLocked=false restores hold-when-weak (coasts)', () {
      final c = UnifiedBeatChain();
      const bpm = 120.0;
      c.step(
        nowMs: 1000, bpm: bpm, bpmConf: 0.8, msToNextBeat: 200,
        locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
        fireEveryBeatWhenLocked: false,
      );
      c.step(
        nowMs: 1200, bpm: bpm, bpmConf: 0.8, msToNextBeat: 0,
        locked: true, clarity: 0.7, gridTrust: 0.7, isSilent: false,
        fireEveryBeatWhenLocked: false,
      ); // confident fire sets _lastFireMs
      var anyFire = false;
      for (final now in [1700.0, 2200.0, 2700.0, 3200.0, 3700.0, 4200.0]) {
        final r = c.step(
          nowMs: now, bpm: bpm, bpmConf: 0.8, msToNextBeat: 0,
          locked: true, clarity: 0.3, gridTrust: 0.3, isSilent: false,
          fireEveryBeatWhenLocked: false,
        );
        if (r.decision == BeatChainDecision.fire) anyFire = true;
      }
      expect(anyFire, isFalse);
    });
  });

  group('weak-drought suspension (live-evidence clock)', () {
    const bpm = 120.0;
    const beatMs = 500.0;
    const frameMs = 25.0;

    // Runs the chain from [fromMs] to [toMs] with a locked, high-gridTrust
    // flywheel (the exact condition that kept the old tier-based clock from
    // ever engaging) and returns the fire timestamps.
    List<double> run(
      UnifiedBeatChain c,
      double fromMs,
      double toMs, {
      double clarity = 0.1,
      bool Function(double nowMs)? onsetAt,
      double weakGraceBeats = 6,
      double onsetRefreshFrac = 0,
    }) {
      final fires = <double>[];
      for (var now = fromMs; now < toMs; now += frameMs) {
        final msToNext = beatMs - (now % beatMs);
        final r = c.step(
          nowMs: now,
          bpm: bpm,
          bpmConf: 0.8,
          msToNextBeat: msToNext,
          locked: true,
          clarity: clarity,
          gridTrust: 0.9,
          isSilent: false,
          weakGraceBeats: weakGraceBeats,
          onsetRefreshFrac: onsetRefreshFrac,
          liveOnset: onsetAt?.call(now) ?? false,
        );
        if (r.decision == BeatChainDecision.fire) fires.add(now);
      }
      return fires;
    }

    test('engages despite high gridTrust when live evidence is absent', () {
      final c = UnifiedBeatChain();
      final fires = run(c, 1000, 8000);
      expect(c.weakDrought, isTrue);
      // Grace = 6 beats * 500 ms = 3000 ms from lock at 1000 — fires before
      // the drought engages, none well after it.
      expect(fires.where((t) => t < 4000), isNotEmpty);
      expect(fires.where((t) => t >= 6000), isEmpty);
    });

    test('quiet-but-real on-grid onsets keep it disengaged', () {
      final c = UnifiedBeatChain();
      final fires =
          run(c, 1000, 8000, onsetAt: (now) => now % beatMs < frameMs);
      expect(c.weakDrought, isFalse);
      expect(fires.where((t) => t >= 6000), isNotEmpty);
    });

    test('off-grid onsets (solo notes) do not feed the clock', () {
      final c = UnifiedBeatChain();
      run(c, 1000, 8000,
          onsetAt: (now) => ((now % beatMs) - 250).abs() < frameMs);
      expect(c.weakDrought, isTrue);
    });

    test('clears immediately when strong live clarity returns', () {
      final c = UnifiedBeatChain();
      run(c, 1000, 8000);
      expect(c.weakDrought, isTrue);
      final fires = run(c, 8000, 10000, clarity: 0.7);
      expect(c.weakDrought, isFalse);
      expect(fires, isNotEmpty);
    });

    // se_onset_refresh_frac. Real onsets scatter ~75 ms around the grid
    // (goff_sd, session 233c8e3d) while the settled emission window is only
    // 0.06·beat = 30 ms here, so on-beat onsets stopped feeding the clock and
    // the drought engaged on a mere loudness dip.
    test('on-beat onset outside the settled window starves the clock at frac 0',
        () {
      final c = UnifiedBeatChain();
      run(c, 1000, 10000, onsetAt: (now) => now % beatMs == 75);
      expect(c.weakDrought, isTrue);
    });

    test('the same onset keeps the drought disengaged at frac 0.2', () {
      final c = UnifiedBeatChain();
      final fires = run(c, 1000, 10000,
          onsetAt: (now) => now % beatMs == 75, onsetRefreshFrac: 0.2);
      expect(c.weakDrought, isFalse);
      expect(fires.where((t) => t >= 8000), isNotEmpty);
    });

    test('frac 0.2 still rejects a half-beat off-grid onset', () {
      final c = UnifiedBeatChain();
      run(c, 1000, 10000,
          onsetAt: (now) => now % beatMs == 250, onsetRefreshFrac: 0.2);
      expect(c.weakDrought, isTrue);
    });

    test('weakGraceBeats = 0 disables the suspension', () {
      final c = UnifiedBeatChain();
      final fires = run(c, 1000, 8000, weakGraceBeats: 0);
      expect(c.weakDrought, isFalse);
      expect(fires.where((t) => t >= 6000), isNotEmpty);
    });
  });

  group('forcedGraceBeats (live-evidence basis for the forced tag)', () {
    const bpm = 120.0;
    const beatMs = 500.0;
    const frameMs = 25.0;

    // Locked flywheel with gridTrust 0.9 — the field condition. Returns
    // (fires, forcedFires) so a test can measure the demotion share.
    (int, int) run(
      UnifiedBeatChain c,
      double fromMs,
      double toMs, {
      bool Function(double nowMs)? onsetAt,
      double forcedGraceBeats = 0,
    }) {
      var fires = 0;
      var forced = 0;
      for (var now = fromMs; now < toMs; now += frameMs) {
        final r = c.step(
          nowMs: now,
          bpm: bpm,
          bpmConf: 0.8,
          msToNextBeat: beatMs - (now % beatMs),
          locked: true,
          clarity: 0.1,
          gridTrust: 0.9,
          isSilent: false,
          weakGraceBeats: 0,
          forcedGraceBeats: forcedGraceBeats,
          liveOnset: onsetAt?.call(now) ?? false,
        );
        if (r.decision == BeatChainDecision.fire) {
          fires++;
          if (r.forced) forced++;
        }
      }
      return (fires, forced);
    }

    test('legacy: gridTrust keeps the tag off even with zero live evidence',
        () {
      final (fires, forced) = run(UnifiedBeatChain(), 1000, 21000);
      expect(fires, greaterThan(20));
      expect(forced, 0, reason: 'the defect this flag exists to fix');
    });

    test('grace 1.5 tags the same beat-less run as forced', () {
      final (fires, forced) =
          run(UnifiedBeatChain(), 1000, 21000, forcedGraceBeats: 1.5);
      expect(fires, greaterThan(20));
      expect(forced, greaterThan(fires - 4),
          reason: 'only the first beats before the grace expires are live');
    });

    test('an onset on every beat is never tagged forced', () {
      final (fires, forced) = run(UnifiedBeatChain(), 1000, 21000,
          onsetAt: (now) => now % beatMs == 0, forcedGraceBeats: 1.5);
      expect(fires, greaterThan(20));
      expect(forced, 0);
    });

    test('an onset every 4th beat leaves most fires forced', () {
      final (fires, forced) = run(UnifiedBeatChain(), 1000, 21000,
          onsetAt: (now) => now % (beatMs * 4) == 0, forcedGraceBeats: 1.5);
      expect(forced / fires, greaterThan(0.4));
      expect(forced / fires, lessThan(0.9),
          reason: 'the live beats themselves must survive');
    });

    test('live evidence clears the tag on the very next fire', () {
      final c = UnifiedBeatChain();
      final (_, forcedBefore) = run(c, 1000, 11000, forcedGraceBeats: 1.5);
      expect(forcedBefore, greaterThan(5));
      final (fires, forced) = run(c, 11000, 21000,
          onsetAt: (now) => now % beatMs == 0, forcedGraceBeats: 1.5);
      expect(fires, greaterThan(10));
      expect(forced, 0);
    });
  });

  // se_ongrid_evidence. The held-note guard ages against ANY onset, so dense
  // off-grid material — a piano running sixteenths — keeps the clock alive
  // through a passage with no beat in it. Session fa406dd7 (2026-08-15) logged
  // 20–25 colour swaps per 10 s window against 5–15 live beats and tagged not
  // one of them forced.
  group('onGridEvidence (off-grid notes are not beat evidence)', () {
    const bpm = 120.0;
    const beatMs = 500.0;
    const frameMs = 25.0;

    /// Loud material (clarity above the fire floor) with onsets on the
    /// sixteenths between the beats — never on the grid itself.
    (int, int) run(
      UnifiedBeatChain c,
      double fromMs,
      double toMs, {
      required bool onGridEvidence,
      bool Function(double nowMs)? onsetAt,
    }) {
      var fires = 0;
      var forced = 0;
      for (var now = fromMs; now < toMs; now += frameMs) {
        final r = c.step(
          nowMs: now,
          bpm: bpm,
          bpmConf: 0.8,
          msToNextBeat: beatMs - (now % beatMs),
          locked: true,
          clarity: 0.9,
          gridTrust: 0.9,
          isSilent: false,
          weakGraceBeats: 6,
          sustainedGraceBeats: 3,
          forcedGraceBeats: 1.5,
          onsetRefreshFrac: 0.2,
          onGridEvidence: onGridEvidence,
          liveOnset: onsetAt?.call(now) ?? false,
        );
        if (r.decision == BeatChainDecision.fire) {
          fires++;
          if (r.forced) forced++;
        }
      }
      return (fires, forced);
    }

    bool offGrid(double now) => (now % beatMs) == 125 || (now % beatMs) == 375;
    bool onGrid(double now) => now % beatMs == 0;

    test('legacy: off-grid notes plus loudness keep the drought asleep', () {
      final c = UnifiedBeatChain();
      final (fires, forced) =
          run(c, 1000, 21000, onGridEvidence: false, onsetAt: offGrid);
      expect(c.weakDrought, isFalse);
      expect(fires, greaterThan(20));
      expect(forced, 0, reason: 'the defect this flag exists to fix');
    });

    test('enabled: the same material stops firing on a grid it cannot hear',
        () {
      final c = UnifiedBeatChain();
      final (fires, _) =
          run(c, 1000, 21000, onGridEvidence: true, onsetAt: offGrid);
      expect(c.weakDrought, isTrue);
      expect(fires, lessThan(12),
          reason: 'only the beats before the grace expires are live');
    });

    test('enabled: onsets on the grid are untouched', () {
      final c = UnifiedBeatChain();
      final (fires, forced) =
          run(c, 1000, 21000, onGridEvidence: true, onsetAt: onGrid);
      expect(c.weakDrought, isFalse);
      expect(fires, greaterThan(20));
      expect(forced, 0);
    });

    test('enabled: a real beat returning re-arms the chain', () {
      final c = UnifiedBeatChain();
      run(c, 1000, 11000, onGridEvidence: true, onsetAt: offGrid);
      expect(c.weakDrought, isTrue);
      final (fires, _) =
          run(c, 11000, 21000, onGridEvidence: true, onsetAt: onGrid);
      expect(c.weakDrought, isFalse);
      expect(fires, greaterThan(10));
    });
  });

  group('ucmDemotesToPulse (se_ucm_pulse_only)', () {
    test('disabled flag never demotes — flag-off is byte-identical', () {
      for (var fires = 0; fires < 20; fires++) {
        expect(
          ucmDemotesToPulse(
            enabled: false,
            forced: true,
            firesSinceColorSwap: fires,
            maxHoldFires: 6,
          ),
          isFalse,
        );
      }
    });

    test('live-confirmed fire (forced=false) is never demoted', () {
      for (var fires = 0; fires < 20; fires++) {
        expect(
          ucmDemotesToPulse(
            enabled: true,
            forced: false,
            firesSinceColorSwap: fires,
            maxHoldFires: 6,
          ),
          isFalse,
        );
      }
    });

    test('demotes below the max-hold bound, swaps at the bound', () {
      expect(
        ucmDemotesToPulse(
          enabled: true,
          forced: true,
          firesSinceColorSwap: 5,
          maxHoldFires: 6,
        ),
        isTrue,
      );
      expect(
        ucmDemotesToPulse(
          enabled: true,
          forced: true,
          firesSinceColorSwap: 6,
          maxHoldFires: 6,
        ),
        isFalse,
      );
      // Past the bound (counter overshoot must never re-enter the hold).
      expect(
        ucmDemotesToPulse(
          enabled: true,
          forced: true,
          firesSinceColorSwap: 7,
          maxHoldFires: 6,
        ),
        isFalse,
      );
    });

    test('non-positive maxHoldFires cannot freeze the palette forever', () {
      for (final bad in [0, -1, -100]) {
        expect(
          ucmDemotesToPulse(
            enabled: true,
            forced: true,
            firesSinceColorSwap: 1,
            maxHoldFires: bad,
          ),
          isFalse,
          reason: 'maxHoldFires=$bad must disable demotion, not hold forever',
        );
      }
    });

    test('closed loop: endless forced fires still swap colour periodically',
        () {
      // Mirrors the SwapEffect counter protocol: ++ before the stride check,
      // reset to 0 on every colour commit. With ONLY grid-forced fires the
      // colour must swap exactly every maxHoldFires fires — never later
      // (never-freeze) and never sooner (the demotion must actually hold).
      const maxHold = 6;
      var counter = 0;
      var colorSwaps = 0;
      var sinceSwap = 0;
      var worstHold = 0;
      for (var fire = 0; fire < 100; fire++) {
        counter++;
        sinceSwap++;
        final demote = ucmDemotesToPulse(
          enabled: true,
          forced: true,
          firesSinceColorSwap: counter,
          maxHoldFires: maxHold,
        );
        if (!demote) {
          colorSwaps++;
          if (sinceSwap > worstHold) worstHold = sinceSwap;
          counter = 0;
          sinceSwap = 0;
        }
      }
      expect(worstHold, maxHold, reason: 'hold must cap at exactly maxHold');
      expect(colorSwaps, 100 ~/ maxHold,
          reason: 'colour cadence must be fires/maxHold, no drift');
    });

    test('closed loop: a single live fire mid-drought swaps immediately', () {
      const maxHold = 6;
      var counter = 0;
      final swapAt = <int>[];
      for (var fire = 0; fire < 10; fire++) {
        counter++;
        final live = fire == 3; // one confident beat in a weak stretch
        final demote = ucmDemotesToPulse(
          enabled: true,
          forced: !live,
          firesSinceColorSwap: counter,
          maxHoldFires: maxHold,
        );
        if (!demote) {
          swapAt.add(fire);
          counter = 0;
        }
      }
      expect(swapAt.contains(3), isTrue,
          reason: 'live-confirmed beat must swap without waiting for the bound');
    });
  });
}
