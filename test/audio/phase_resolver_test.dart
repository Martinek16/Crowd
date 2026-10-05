import 'dart:math';

import 'package:crowd/audio/bar_cadence.dart';
import 'package:crowd/audio/phase_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phone-like house bar at [bpm], 20 ms frames, native band layout
/// (b0 20–60, b1 60–250, b2 250–600, b3 0.6–2k, b4 2–6k, b5 6–20k Hz).
/// Kick on every beat: weak sub (a small speaker rolls it off), a b1 body and
/// a short b3/b4 click. Off-beat bass on every "and": the LOUDEST b0/b1
/// event, long. Open hat on every "and": b4 a little, b5 a lot. Clap on 2, 4.
List<double> houseFrame(double tMs, double bpm, {double gain = 1}) {
  final beatMs = 60000 / bpm;
  final n = (tMs / beatMs).floor();
  final sinceBeat = tMs - n * beatMs;
  final andT = tMs - beatMs / 2;
  final sinceAnd = andT - (andT / beatMs).floor() * beatMs;
  double env(double since, double tau) => since >= 0 ? exp(-since / tau) : 0;
  final k = env(sinceBeat, 50);
  final click = env(sinceBeat, 15);
  final clap = n.isOdd ? env(sinceBeat, 40) : 0.0;
  final bass = env(sinceAnd, 180);
  final hat = env(sinceAnd, 90);
  return [
    gain * (0.15 * k + 0.9 * bass),
    gain * (0.45 * k + 0.8 * bass),
    gain * (0.25 * k + 0.6 * clap + 0.15 * bass),
    gain * (0.35 * click + 0.5 * clap),
    gain * (0.30 * click + 0.4 * clap + 0.25 * hat),
    gain * (0.05 * click + 0.8 * hat),
  ];
}

double circ(double x) => x - x.roundToDouble();
double wrap(double x) => ((x % 1.0) + 1.0) % 1.0;

const bpm = 125.0;
const beatMs = 60000 / bpm;

PhaseResolver make() => PhaseResolver()..applyRemoteConfig({'bl_pr': 1});

/// One frame of the effect's order: feed, note the leader, resolve.
double step(PhaseResolver r, double t, List<double> bands, String leader,
    double leaderPhase,
    {double tempo = bpm}) {
  r.onBands(nowMs: t, bpm: tempo, bands: bands);
  r.noteLeader(leader, tempo);
  return PhaseResolver.applies(leader)
      ? r.resolve(nowMs: t, bpm: tempo, leaderPhase: leaderPhase)
      : leaderPhase;
}

/// nb-like leader whose beat sits on the "and" of the true grid.
double onAnd(double t, [double bMs = beatMs]) => wrap((t - bMs / 2) / bMs);
double onBeat(double t, [double bMs = beatMs]) => wrap(t / bMs);

void main() {
  test('a leader on the "and" is moved onto the kick and never back', () {
    final r = make();
    double? decided;
    for (var t = 0.0; t < 64 * beatMs; t += 20) {
      final p = step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
      if (decided == null && circ(p - onBeat(t)).abs() < 1 / 16) {
        decided = t / beatMs;
      }
    }
    expect(decided, isNotNull);
    expect(decided!, lessThan(16), reason: 'decided after $decided beats');
    expect(r.flips, 1, reason: 'one flip, never back');
    expect(r.k, 2);
  });

  test('the synthetic reproduces the phone failure: b0+b1 rise favours the "and"',
      () {
    var atBeat = 0.0, atAnd = 0.0, prev = -1.0;
    for (var t = 0.0; t < 32 * beatMs; t += 20) {
      final b = houseFrame(t, bpm);
      final e = b[0] + b[1];
      final rise = prev < 0 ? 0.0 : max(0.0, e - prev);
      prev = e;
      final ph = circ(onBeat(t));
      if (ph.abs() < 0.08) atBeat += rise;
      if ((ph.abs() - 0.5).abs() < 0.08) atAnd += rise;
    }
    expect(atAnd, greaterThan(1.3 * atBeat));
  });

  test('random onsets (no pulse) never flip, several seeds', () {
    for (var seed = 0; seed < 8; seed++) {
      final r = make();
      final rnd = Random(seed);
      final env = List<double>.filled(6, 0);
      for (var t = 0.0; t < 96 * beatMs; t += 20) {
        for (var i = 0; i < 6; i++) {
          env[i] *= exp(-20 / 60);
          if (rnd.nextDouble() < 0.03) env[i] += 0.5 + rnd.nextDouble();
        }
        if (rnd.nextDouble() < 0.02) {
          for (var i = 1; i < 5; i++) {
            env[i] += 0.8;
          }
        }
        step(r, t, [for (final v in env) v.clamp(0.0, 1.0)], 'nb', onBeat(t));
      }
      expect(r.flips, 0, reason: 'seed $seed');
    }
  });

  test('a leader already on the beat is left alone', () {
    final r = make();
    for (var t = 0.0; t < 64 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onBeat(t));
    }
    expect(r.flips, 0);
  });

  test('no attack at all (pad, hiss) never moves the phase', () {
    final r = make();
    final rnd = Random(7);
    var level = 0.5;
    for (var t = 0.0; t < 64 * beatMs; t += 20) {
      level = (level + 0.02 * (rnd.nextDouble() - 0.5)).clamp(0.2, 0.8);
      final b = List<double>.generate(6, (_) => level + 0.01 * rnd.nextDouble());
      step(r, t, b, 'nb', onBeat(t));
    }
    expect(r.flips, 0);
  });

  test('evidence that alternates every 4 beats does not flap', () {
    final r = make();
    for (var t = 0.0; t < 96 * beatMs; t += 20) {
      final block = (t / beatMs / 4).floor();
      final shifted = block.isOdd ? t + beatMs / 2 : t;
      step(r, t, houseFrame(shifted, bpm), 'nb', onBeat(t));
    }
    expect(r.flips, lessThanOrEqualTo(1));
  });

  test('off: the leader phase passes through untouched', () {
    final r = PhaseResolver();
    for (var t = 0.0; t < 32 * beatMs; t += 20) {
      final lp = onAnd(t);
      expect(step(r, t, houseFrame(t, bpm), 'nb', lp), lp);
    }
    expect(r.k, 0);
  });

  test('NaN and empty input do not poison the state', () {
    final r = make();
    r.onBands(nowMs: 0, bpm: double.nan, bands: const []);
    r.onBands(nowMs: 20, bpm: bpm, bands: [double.nan, 1, double.infinity]);
    r.noteLeader('nb', double.nan);
    expect(r.resolve(nowMs: 40, bpm: bpm, leaderPhase: double.nan).isNaN,
        isTrue);
    expect(r.resolve(nowMs: 60, bpm: 0, leaderPhase: 0.3), closeTo(0.3, 1e-9));
    // Still learns afterwards.
    for (var t = 80.0; t < 64 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 2);
  });

  test('config: clamped, type-checked, missing key = off', () {
    final r = PhaseResolver()..applyRemoteConfig({});
    expect(r.enabled, isFalse);
    r.applyRemoteConfig({'bl_pr': 'yes', 'bl_pr_ratio': true});
    expect(r.enabled, isFalse);
    expect(r.ratio, 1.3);
    r.applyRemoteConfig({
      'bl_pr': 0.5,
      'bl_pr_ratio': 0.2,
      'bl_pr_hold_beats': 1e9,
    });
    expect(r.enabled, isTrue);
    expect(r.ratio, 1.1);
    expect(r.holdBeats, 32);
    r.applyRemoteConfig({'bl_pr': 0.49, 'bl_pr_ratio': 99, 'bl_pr_hold_beats': -1});
    expect(r.enabled, isFalse);
    expect(r.ratio, 3.0);
    expect(r.holdBeats, 1);
    r.applyRemoteConfig({'bl_pr': double.nan});
    expect(r.enabled, isFalse);
  });

  test('reset forgets the side and the evidence; clearSide keeps evidence', () {
    final r = make();
    for (var t = 0.0; t < 40 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 2);
    r.clearSide();
    expect(r.k, 0);
    expect(r.takeFlipped(), isFalse, reason: 'searching: no snap requested');
    expect(r.attack.confidence, greaterThan(0));
    r.reset();
    expect(r.attack.confidence, 0);
  });

  test('nb -> bass -> nb with the truth flipped: the old side does not come back',
      () {
    final r = make();
    var t = 0.0;
    for (; t < 40 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 2);
    final flipsBefore = r.flips;
    for (final end = t + 8 * beatMs; t < end; t += 20) {
      step(r, t, houseFrame(t, bpm), 'bass', onBeat(t));
    }
    expect(r.k, 0, reason: 'a kick tracker leads: no side applied');
    expect(r.takeFlipped(), isFalse,
        reason: 'a leader switch is the selector snap policy, not a flip');
    // nb comes back, now on the beat itself.
    for (final end = t + 40 * beatMs; t < end; t += 20) {
      final p = step(r, t, houseFrame(t, bpm), 'nb', onBeat(t));
      expect(circ(p - onBeat(t)).abs(), lessThan(1e-9));
    }
    expect(r.k, 0);
    expect(r.flips, flipsBefore);
  });

  test('nb on the "and" (k=2) hands over to osf on the beat: no snap, no lurch',
      () {
    final r = make();
    var t = 0.0;
    for (; t < 40 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 2);
    r.takeFlipped();
    final flipsBefore = r.flips;
    for (final end = t + 40 * beatMs; t < end; t += 20) {
      final p = step(r, t, houseFrame(t, bpm), 'osf', onBeat(t));
      expect(r.takeFlipped(), isFalse,
          reason: 'no phase-only snap request at ${t / beatMs} beats');
      expect(circ(p - onBeat(t)).abs(), lessThan(1e-9),
          reason: 'osf already on the kick keeps its own beat');
    }
    expect(r.flips, flipsBefore);
  });

  test('a gap in resolve() calls does not count as hold time', () {
    // Where the side flips without a gap.
    final ref = make();
    var tFlip = -1.0;
    for (var t = 0.0; t < 64 * beatMs && tFlip < 0; t += 20) {
      step(ref, t, houseFrame(t, bpm), 'nb', onAnd(t));
      if (ref.k == 2) tFlip = t;
    }
    expect(tFlip, greaterThan(0));
    // Same input, but resolve() pauses 3 s (BarCadence out of scope) two
    // beats before that flip, while the bands keep coming.
    final r = make();
    final gapFrom = tFlip - 2 * beatMs;
    var t = 0.0;
    for (; t < gapFrom; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 0);
    for (final end = t + 3000; t < end; t += 20) {
      r.onBands(nowMs: t, bpm: bpm, bands: houseFrame(t, bpm));
    }
    step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    expect(r.k, 0, reason: 'the 3 s gap must not complete the 4-beat hold');
  });

  test('tempo +5 % puts the side back to 0 at once', () {
    final r = make();
    var t = 0.0;
    for (; t < 40 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.k, 2);
    const fast = bpm * 1.05;
    r.takeFlipped();
    step(r, t, houseFrame(t, fast), 'nb', onAnd(t, 60000 / fast), tempo: fast);
    expect(r.k, 0);
    expect(r.takeFlipped(), isTrue,
        reason: 'same leader, side dropped: the caller must snap phase-only');
    // +2 % does not.
    final r2 = make();
    for (t = 0.0; t < 40 * beatMs; t += 20) {
      step(r2, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    step(r2, t, houseFrame(t, bpm), 'nb', onAnd(t), tempo: bpm * 1.02);
    expect(r2.k, 2);
  });

  test('the leader hops half a beat: flips back exactly once, after the hold',
      () {
    final r = make();
    var t = 0.0;
    for (; t < 40 * beatMs; t += 20) {
      step(r, t, houseFrame(t, bpm), 'nb', onAnd(t));
    }
    expect(r.flips, 1);
    final hopAt = t;
    double? backAt;
    for (final end = t + 80 * beatMs; t < end; t += 20) {
      // nb's peak moved onto the beat; k = 2 now puts it on the "and".
      final p = step(r, t, houseFrame(t, bpm), 'nb', onBeat(t));
      if (backAt == null && r.flips == 2) backAt = t;
      if (backAt != null) {
        expect(circ(p - onBeat(t)).abs(), lessThan(1e-9));
      }
    }
    expect(r.flips, 2);
    expect(r.k, 0);
    final beats = (backAt! - hopAt) / beatMs;
    expect(beats, greaterThanOrEqualTo(r.holdBeats), reason: '$beats beats');
  });

  test('a x10 gain step (AutoGain) with the leader on the beat: no flip', () {
    final r = make();
    for (var t = 0.0; t < 96 * beatMs; t += 20) {
      final g = t < 40 * beatMs ? 1.0 : (t < 70 * beatMs ? 10.0 : 0.1);
      step(r, t, houseFrame(t, bpm, gain: g), 'nb', onBeat(t));
    }
    expect(r.flips, 0);
  });

  group('closed loop through BarCadence', () {
    const lead = 40.0;

    /// The effect's wiring: resolver → BarCadence, a flip snaps phase-only.
    /// Returns fires, the flip time and the period integral around it.
    ({List<double> fires, double flipAt, double adjBefore, double adjAfter})
        loop(Map<String, dynamic> cfg, {bool withResolver = true}) {
      final r = PhaseResolver()..applyRemoteConfig(cfg);
      final bc = BarCadence()..steadyGain = true; // snapHoldFreq false
      final fires = <double>[];
      var flipAt = -1.0;
      var adjBefore = 0.0;
      var adjAfter = double.nan;
      for (var t = 0.0; t < 120 * beatMs; t += 20) {
        var p = onAnd(t);
        if (withResolver) {
          r.onBands(nowMs: t, bpm: bpm, bands: houseFrame(t, bpm));
          if (r.enabled) {
            r.noteLeader('nb', bpm);
            p = r.resolve(nowMs: t, bpm: bpm, leaderPhase: p);
            if (r.takeFlipped()) {
              adjBefore = bc.periodAdjMs;
              bc.snapNextObservation(phaseOnly: true);
              flipAt = t;
            }
          }
        }
        if (flipAt >= 0 && adjAfter.isNaN && t > flipAt + 1.5 * beatMs) {
          adjAfter = bc.periodAdjMs;
        }
        if (bc.onFrame(nowMs: t, phase: p, bpm: bpm, leadMs: lead)) {
          fires.add(t);
        }
      }
      return (
        fires: fires,
        flipAt: flipAt,
        adjBefore: adjBefore,
        adjAfter: adjAfter,
      );
    }

    test('a flip moves the swaps onto the beat and leaves the integral', () {
      final res = loop({'bl_pr': 1});
      expect(res.flipAt, greaterThan(0));
      expect((res.adjAfter - res.adjBefore).abs(), lessThan(0.05),
          reason: '${res.adjBefore} -> ${res.adjAfter}');
      var worst = 0.0;
      for (final f in res.fires) {
        final k = (f - res.flipAt) / beatMs;
        if (k < 8 || k >= 60) continue;
        final e = circ((f + lead) / beatMs) * beatMs;
        worst = max(worst, e.abs());
      }
      expect(worst, lessThan(20), reason: 'worst $worst ms');
    });

    test('flag off: key absent and key 0 give bit-identical swaps', () {
      final plain = loop({}, withResolver: false);
      final absent = loop({});
      final zero = loop({'bl_pr': 0});
      expect(absent.fires, plain.fires);
      expect(zero.fires, plain.fires);
      expect(zero.flipAt, -1);
    });
  });
}
