// Which leg of the tempo-dwell fix moves what (session ecdfe899, 15. 9. 2026).
//
//   dart run tool/ablate_tempo_dwell.dart
//
// WHAT THIS IS NOT. It is not a replay of session ecdfe899. The telemetry keeps
// per-window medians, never the per-frame candidate stream, and the fault is
// about how often that stream WOBBLES — a reconstruction at window resolution
// commits in 6 s in every arm, including today's, which the session proves is
// wrong. Inventing a wobble to make the numbers come out would be inventing the
// finding. So the wobble rate is left as a free parameter and every arm is run
// across the range: what the ablation can honestly say is which legs are
// robust to the unknown and which are not.
//
// Nor is the acceptance case a replay of session 56e1b34a: that session is not
// in the database (retention begins 2026-07-18 at 1.3.0; it was 1.2.5). What is
// replayed is its SHAPE, as the code comments record it — a persistent 1.46x
// alias against an earned commit — and the pass condition is that the fix does
// not let it through any faster than today.
import 'dart:io';

import 'package:crowd/audio/tempo_dwell.dart';

const int frameMs = 21;
const double trueBpm = 130.0;
const double bootBpm = 181.0;

TempoDwell _arm(int i) {
  final d = TempoDwell();
  switch (i) {
    case 1:
      d.aliasTol = 0.04;
    case 2:
      d.earnedOnly = true;
    case 3:
      d.accumulate = true;
    case 4:
      d.aliasTol = 0.04;
      d.earnedOnly = true;
      d.accumulate = true;
  }
  return d;
}

const List<String> armNames = <String>[
  '0 today',
  '1 A tol .04',
  '2 B earned',
  '3 C accum',
  '4 A+B+C',
];

/// Seconds to the first commit within 5 % of [target], and the commit count.
(double?, int) _run(
  TempoDwell d,
  double Function(int tMs) candidate, {
  required double target,
  int seconds = 200,
  double conf = 0.20,
  int fromMs = 0,
}) {
  double? firstOk;
  for (var t = fromMs; t < fromMs + seconds * 1000; t += frameMs) {
    final before = d.commits;
    d.decide(
      candidateBpm: candidate(t),
      conf: conf,
      nowMs: t,
      floorGuardHolds: false,
    );
    if (d.commits > before &&
        firstOk == null &&
        (d.committedBpm - target).abs() / target < 0.05) {
      firstOk = (t - fromMs) / 1000.0;
    }
  }
  return (firstOk, d.commits);
}

void main() {
  stdout.writeln('ecdfe899 SHAPE — bootstrap 181.0 committed, true tempo 130.0');
  stdout.writeln('the wobble is the unknown: amplitude 20 BPM, one excursion '
      'every N seconds');
  stdout.writeln('');
  stdout.write('wobble every'.padRight(14));
  for (final n in armNames) {
    stdout.write(n.padLeft(14));
  }
  stdout.writeln();

  for (final periodS in <double>[0.5, 1, 2, 3, 5, 8, 12, 1000]) {
    final label = periodS >= 1000 ? 'never' : '${periodS}s';
    stdout.write(label.padRight(14));
    for (var i = 0; i < 5; i++) {
      // One frame of excursion every `periodS`, 130 otherwise. The excursion
      // is 110, which is what the session's own bex_bpm dipped to.
      // The bootstrap is fed through the guard, not poked into it: the first
      // candidate of a session IS how 181 got committed in ecdfe899.
      double cand(int tMs) {
        if (tMs == 0) return bootBpm;
        if (periodS >= 1000) return trueBpm;
        final k = (tMs / (periodS * 1000)).floor();
        final phase = tMs - (k * periodS * 1000).round();
        return phase < frameMs ? 110.0 : trueBpm;
      }

      final d = _arm(i);
      final (at, n) = _run(d, cand, target: trueBpm);
      stdout.write('${at == null ? "-" : "${at.toStringAsFixed(2)}s"}/$n'
          .padLeft(14));
    }
    stdout.writeln();
  }

  stdout.writeln('');
  stdout.writeln('ACCEPTANCE — 56e1b34a SHAPE: committed 128 EARNED, then a '
      'persistent 1.46x (187 BPM).');
  stdout.writeln('the fix must not let it through FASTER than today.');
  stdout.write('  ');
  for (var i = 0; i < 5; i++) {
    final d = _arm(i);
    // 128 has to EARN its place, the way the live path earns one: bootstrap on
    // something else, then win a dwell. Poking the state would test a situation
    // the code cannot reach.
    for (var t = 0; t < 20000; t += frameMs) {
      d.decide(
          candidateBpm: t == 0 ? 90.0 : 128.0,
          conf: 0.2,
          nowMs: t,
          floorGuardHolds: false);
    }
    final earned = d.committedBpm;
    // The clock CONTINUES from the earn phase. Restarting it at 0 would hand
    // the guard a backwards jump, which is a different experiment.
    final (at, n) = _run(d, (t) => 187.0,
        target: 187.0, seconds: 30, fromMs: 20000);
    if ((earned - 128).abs() > 1) {
      stdout.write('[${armNames[i]}: 128 never committed, arm invalid] ');
      continue;
    }
    stdout.write('${armNames[i]}: ${at == null ? "never" : "${at.toStringAsFixed(2)}s"}/$n   ');
  }
  stdout.writeln();
}
