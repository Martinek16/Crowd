// test/audio/half_tempo_guard_test.dart
//
// HalfTempoGuard (2026-07-18): folds a doubled beat grid (native 191 for a
// true ~95, session 99711a24) back to the true tempo from on-grid onset
// support parity. Closed-loop simulations try to BREAK the module: a clean
// fast click must never fold, a wandering tempo must never accumulate
// evidence, and a wrong fold must self-release into a refractory.
//
// Also covers the UnifiedBeatChain 'ucm' grid re-anchor companion fix.

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/half_tempo_guard.dart';
import 'package:crowd/audio/unified_beat_chain.dart';

/// Drives the guard with a simulated flywheel at [gridBpm] and gated onsets
/// on every [onsetEveryNCrossings]-th grid crossing. Mirrors the analyzer
/// integration: while the guard is active the driven bpm and phase rate are
/// folded by foldFactor and (by default) onsets then support every folded
/// crossing — exactly what happens when the fold hypothesis is right.
class _Sim {
  final HalfTempoGuard g;
  final double gridBpm;
  int onsetEveryNCrossings;
  bool onsetsFollowFold;
  double rawSourceBpm;

  /// Music-vs-grid offset: onsets fire this many ms AFTER their grid crossing
  /// (the measured grid-early bias, goff ≈ −90 ms in the field sessions).
  final double onsetDelayMs;

  /// Level of the onset on the crossings BETWEEN the supported ones (0 = none).
  /// Real doubled grids are rarely silent off-parity: 8th-note hats/ghost notes
  /// sit there at a fraction of the beat onset, which is what htg_onset_min
  /// exists to reject.
  final double offParityOnset;

  double t = 0;
  double phase = 0;
  int crossings = 0;
  double _dueOnsetAtMs = -1;
  bool locked;
  bool drifting;

  _Sim(this.g, this.gridBpm,
      {this.onsetEveryNCrossings = 2,
      this.onsetsFollowFold = true,
      this.onsetDelayMs = 0,
      this.offParityOnset = 0,
      this.locked = true,
      this.drifting = false,
      double? rawSourceBpm})
      : rawSourceBpm = rawSourceBpm ?? gridBpm;

  /// Advance [ms] in 25 ms frames.
  void run(double ms) {
    const dt = 25.0;
    final end = t + ms;
    while (t < end) {
      t += dt;
      final bpm = gridBpm * g.foldFactor;
      final beatMs = 60000.0 / bpm;
      var onset = 0.0;
      phase += dt / beatMs;
      if (phase >= 1.0) {
        phase -= 1.0;
        crossings++;
        final n = (g.active && onsetsFollowFold) ? 1 : onsetEveryNCrossings;
        if (crossings % n == 0) {
          if (onsetDelayMs <= 0) {
            onset = 1.0;
          } else {
            _dueOnsetAtMs = t + onsetDelayMs;
          }
        } else {
          onset = offParityOnset;
        }
      }
      if (_dueOnsetAtMs > 0 && t >= _dueOnsetAtMs) {
        onset = 1.0;
        _dueOnsetAtMs = -1;
      }
      g.step(
        nowMs: t,
        bpm: bpm,
        rawSourceBpm: rawSourceBpm,
        locked: locked,
        drifting: drifting,
        phase: phase,
        gatedOnset: onset,
      );
    }
  }
}

void main() {
  HalfTempoGuard fastGuard() {
    final g = HalfTempoGuard();
    // Short evidence windows so simulations stay compact; clamps allow these.
    g.applyRemoteConfig({
      'htg_enabled': 1.0,
      'htg_hold_ms': 1000.0,
      'htg_window_beats': 8,
      'htg_refractory_ms': 5000.0,
    });
    return g;
  }

  group('HalfTempoGuard', () {
    test('doubled grid (support on every 2nd beat) folds to half', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2);
      sim.run(15000);
      expect(g.active, isTrue, reason: 'parity asymmetry must trigger the fold');
      expect(g.foldFactor, 0.5);
      expect(g.activations, 1);
    });

    test('doubled 189 grid with the measured -90 ms grid-early bias folds '
        '(regression: session 3a18bfd3, 7 min unfolded at winFrac 0.30)', () {
      final g = fastGuard();
      final sim = _Sim(g, 189, onsetEveryNCrossings: 2, onsetDelayMs: 90);
      sim.run(20000);
      expect(g.active, isTrue,
          reason: 'the field bias must fit inside the 0.40 support window');
    });

    test('weak off-parity onsets below htg_onset_min do not count as support '
        '(regression: sessions 63399eef / ee033843, 2026-08-13)', () {
      // Field failure: a doubled 191 grid ran a whole session unfolded because
      // htg_onset_min sat at 0.25 — the 8th-note ghost onsets between the real
      // beats cleared the bar, both parities looked supported, and the trigger
      // never saw an asymmetry.
      final low = fastGuard();
      low.applyRemoteConfig({'htg_onset_min': 0.25});
      _Sim(low, 190, onsetEveryNCrossings: 2, offParityOnset: 0.35).run(20000);
      expect(low.active, isFalse,
          reason: 'setup: at 0.25 the ghost onsets mask the asymmetry');
      expect(low.hasParity, isTrue);
      expect(low.parityLo, greaterThan(0.35),
          reason: 'both parities read as supported — this is the field defect');

      final high = fastGuard();
      high.applyRemoteConfig({'htg_onset_min': 0.45});
      _Sim(high, 190, onsetEveryNCrossings: 2, offParityOnset: 0.35).run(20000);
      expect(high.active, isTrue,
          reason: 'raising the bar above the ghost level restores the fold');
    });

    test('clean fast click (support on every beat) never folds', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 1);
      sim.run(30000);
      expect(g.active, isFalse,
          reason: 'true D&B tempo must keep the every-beat mandate');
    });

    test('below htg_min_bpm never folds even with asymmetric support', () {
      final g = fastGuard();
      final sim = _Sim(g, 120, onsetEveryNCrossings: 2);
      sim.run(30000);
      expect(g.active, isFalse,
          reason: 'half-time feel at 120 BPM is musical, not an octave error');
    });

    test('release when the raw source tempo genuinely changes', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2);
      sim.run(15000);
      expect(g.active, isTrue);
      // DJ switches the track: source now reports 120 — 2x hypothesis stale.
      sim.rawSourceBpm = 120;
      sim.run(200);
      expect(g.active, isFalse);
    });

    test('unlock releases the fold and clears evidence', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2);
      sim.run(15000);
      expect(g.active, isTrue);
      g.step(
          nowMs: sim.t + 25,
          bpm: 95,
          rawSourceBpm: 190,
          locked: false,
          phase: 0.5,
          gatedOnset: 0.0);
      expect(g.active, isFalse);
    });

    test('wrong fold (support collapses) self-releases into refractory', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2, onsetsFollowFold: false);
      sim.run(15000);
      expect(g.active, isTrue);
      // After the fold the music gives NO onsets at all on the folded grid —
      // the hypothesis was wrong. The guard must notice and back off.
      sim.onsetEveryNCrossings = 1000000; // effectively never
      var safety = 0;
      while (g.active && safety < 300) {
        sim.run(100);
        safety++;
      }
      expect(g.active, isFalse,
          reason: 'a fold that does not regain support must release');
      // Refractory: fresh asymmetric evidence right after the failed fold must
      // NOT re-fold. 4.5 s of evidence would normally trigger (ring ~2.5 s +
      // hold 1 s) but sits inside the 5 s refractory.
      sim.onsetEveryNCrossings = 2;
      sim.run(4500);
      expect(g.active, isFalse, reason: 'refractory must block instant re-fold');
      expect(g.activations, 1);
    });

    test('htg_enabled=0.0 keeps the guard fully inert', () {
      final g = fastGuard();
      g.applyRemoteConfig({'htg_enabled': 0.0});
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2);
      sim.run(20000);
      expect(g.active, isFalse);
      expect(g.foldFactor, 1.0);
    });

    test('reset clears an active fold', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2);
      sim.run(15000);
      expect(g.active, isTrue);
      g.reset();
      expect(g.active, isFalse);
      expect(g.foldFactor, 1.0);
    });

    test('htg_allow_drifting allows folding while drifting when opted in', () {
      final g = fastGuard();
      final simOff = _Sim(g, 190, onsetEveryNCrossings: 2, locked: false, drifting: true);
      simOff.run(15000);
      expect(g.active, isFalse, reason: 'default OFF must ignore drifting');

      g.applyRemoteConfig({'htg_allow_drifting': 1.0});
      final simOn = _Sim(g, 190, onsetEveryNCrossings: 2, locked: false, drifting: true);
      simOn.run(15000);
      expect(g.active, isTrue, reason: 'opted in must fold asymmetric grid while drifting');
      expect(g.foldFactor, 0.5);
    });
  });

  group('UnifiedBeatChain ucm grid re-anchor', () {
    /// Drives the chain into the stale-fire liveness rescue: one normal fire,
    /// then a stalled msToNextBeat (always "just ahead") so the due test never
    /// passes until the rescue triggers. Returns (rescue result, rescue time).
    /// Reproduces the dominant on-device 'ucm' mechanism (sessions 99711a24 /
    /// d084ef04: ucm at 20–55 % of swaps): a speech/vocal passage keeps the
    /// flywheel locked but starves live evidence → the weak-drought
    /// suspension stops all fires; on the first strong frame when music
    /// resumes, the stale-fire liveness rescue fires immediately — at an
    /// arbitrary wall-clock phase. The fix under test re-anchors that fire's
    /// schedule to the grid (nowMs + msToNextBeat).
    (BeatChainResult, double) driveToRescue({required bool anchor}) {
      final chain = UnifiedBeatChain();
      var now = 0.0;
      BeatChainResult step({required double msToNext, required double clarity}) {
        return chain.step(
          nowMs: now,
          bpm: 190, // beatMs ≈ 315.8 — the octave-locked session tempo
          bpmConf: 0.8,
          msToNextBeat: msToNext,
          locked: true,
          clarity: clarity,
          gridTrust: 0.8,
          isSilent: false,
          anchorForcedToGrid: anchor,
        );
      }

      // Warm phase: strong evidence, grid-consistent schedule, regular fires.
      var fired = false;
      var msToNext = 315.0;
      while (now < 6000) {
        now += 25;
        msToNext -= 25;
        if (msToNext <= 0) msToNext += 315.0;
        final r = step(msToNext: msToNext, clarity: 0.7);
        if (r.decision == BeatChainDecision.fire) fired = true;
      }
      expect(fired, isTrue, reason: 'setup: chain must fire during warm-up');

      // Speech passage: clarity collapses, grid stays formally locked. After
      // weakGraceBeats (6 × ~316 ms ≈ 1.9 s) the drought suspends ALL fires.
      msToNext = 315.0;
      var lastDroughtFireMs = -1.0;
      while (now < 9000) {
        now += 25;
        msToNext -= 25;
        if (msToNext <= 0) msToNext += 315.0;
        final r = step(msToNext: msToNext, clarity: 0.2);
        if (r.decision == BeatChainDecision.fire) lastDroughtFireMs = now;
      }
      expect(chain.weakDrought, isTrue,
          reason: 'speech passage must engage the weak-drought suspension');
      expect(now - lastDroughtFireMs, greaterThan(315.0 * kChainStaleFireBeats),
          reason: 'drought must have starved fires long past the stale bar');

      // Music resumes: first strong frame clears the drought and the
      // stale-fire rescue fires immediately (forced = the 'ucm' tag).
      now += 25;
      final r = step(msToNext: 300, clarity: 0.7);
      expect(r.decision, BeatChainDecision.fire,
          reason: 'recovery frame must fire the liveness rescue');
      return (r, now);
    }

    test('rescue anchors the schedule to the grid when opted in', () {
      final (r, now) = driveToRescue(anchor: true);
      expect(r.forced, isTrue, reason: 'the rescue fire must be tagged ucm');
      expect(r.nextBeatMs, closeTo(now + 300, 0.001),
          reason: 'schedule must re-anchor to nowMs + msToNextBeat');
    });

    test('legacy wall-clock anchor is preserved when opted out', () {
      final (r, now) = driveToRescue(anchor: false);
      expect(r.forced, isTrue);
      expect(r.nextBeatMs, closeTo(now + 60000.0 / 190.0, 0.001),
          reason: 'flag off must keep the nowMs + beatMs behaviour');
    });

    test('half tempo fold preserves stability against consensus unfolded raw source', () {
      final g = fastGuard();
      final sim = _Sim(g, 190, onsetEveryNCrossings: 2, rawSourceBpm: 190);
      sim.run(15000);
      expect(g.foldFactor, 0.5, reason: 'guard folds 190 doubled grid to 95');

      // Now feed folded effectiveBpm = 95 with rawSourceBpm = 190 (unfolded consensus)
      // The guard must NOT release or collapse
      for (int i = 0; i < 40; i++) {
        g.step(
          nowMs: 15000.0 + i * 25,
          bpm: 95.0,
          rawSourceBpm: 190.0,
          locked: true,
          drifting: false,
          phase: (i * 25 / 631.5) % 1.0,
          gatedOnset: 0.8,
        );
      }
      expect(g.foldFactor, 0.5, reason: 'unfolded raw source maintains foldFactor at 0.5 without double-folding');
    });
  });
}
