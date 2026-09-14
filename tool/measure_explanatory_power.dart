// Windowed explanatory power (§6.5), measured: does it pick the same tempo on
// kick-only and kick+hi-hat material, what does it cost per decision, and what
// does its score say about material the density guard exists for.
//
// PROTOTYPE. Nothing in lib/ uses it; it exists so the proposal to replace the
// density guard rests on numbers rather than on a diagram.
//
//   dart run tool/measure_explanatory_power.dart <trace.json> [<trace.json>...]
//   dart compile exe tool/measure_explanatory_power.dart   # for honest timing
//
// Measured 14. 9. 2026, AOT, on the golden traces:
//   kick only      picks 120.25 bpm, precision 1.000, 92 us per decision
//   kick + hi-hat  picks 120.25 bpm, precision 0.548, 136 us per decision
//   worst case (64 events in an 8 s window)            254 us per decision
//   score: clean kick 1.000 | kick+hat 0.680 | held tone 0.457 | applause 0.414
import 'dart:io';
import 'dart:math';
import 'package:crowd/audio/attack_detector.dart';
import 'package:crowd/audio/grid_trace.dart';

class PeriodEstimator {
  PeriodEstimator({this.windowUs = 8000000, this.nCand = 128}) {
    // Log-spaced candidates over the legal tempo range (§5.3). Log spacing
    // because a fixed BPM step is coarse at 40 and absurdly fine at 220.
    for (var i = 0; i < nCand; i++) {
      final f = i / (nCand - 1);
      final bpm = 40.0 * pow(220.0 / 40.0, f);
      _periodUs.add((60000000 / bpm).round());
      // Log-normal prior, centred at 120 BPM (§6.5). This is not decoration:
      // without it 240 BPM wins on hi-hat material by explaining the hats too.
      final z = log(bpm / 120.0) / kSigma;
      _prior.add(exp(-0.5 * z * z));
    }
  }

  /// §6.5-a. The prior is a TIE-BREAKER, not the octave guard: 240 BPM is
  /// outside the 40-220 range and is never a candidate, so on hi-hat material
  /// every sigma from 0.55 to 2.0 picks the same tempo. 1.10 is the weakest
  /// useful value — a stronger one tilts 87/174 toward the wrong half.
  ///
  /// The sigma diagnostic below deliberately evaluates 240 BPM anyway, OUTSIDE
  /// the candidate grid, because that is what made the first analysis wrong and
  /// the numbers should stay visible.
  static const double kSigma = 1.10;

  final int windowUs;
  final int nCand;
  final List<int> _periodUs = <int>[];
  final List<double> _prior = <double>[];
  final List<int> _events = <int>[];

  void add(int tUs) {
    _events.add(tUs);
    while (_events.isNotEmpty && tUs - _events.first > windowUs) {
      _events.removeAt(0);
    }
  }

  /// Raw F (no prior) for one period, for the sigma diagnostic.
  (double, double) rawF(int periodUs) {
    if (_events.length < 4) return (0.0, 0.0);
    final p = periodUs;
    final tol = p ~/ 12;
    var sx = 0.0, sy = 0.0;
    for (final t in _events) {
      final a = 2 * pi * ((t - _events.first) % p) / p;
      sx += cos(a);
      sy += sin(a);
    }
    final phase = ((atan2(sy, sx) / (2 * pi)) * p).round();
    var hit = 0;
    for (final t in _events) {
      var d = ((t - _events.first - phase) % p).abs();
      if (d > p - d) d = p - d;
      if (d <= tol) hit++;
    }
    final span = _events.last - _events.first;
    final slots = (span / p).floor() + 1;
    final precision = hit / _events.length;
    final recall = min(1.0, hit / slots);
    final f = (precision + recall) == 0
        ? 0.0
        : 2 * precision * recall / (precision + recall);
    return (f, precision);
  }

  /// (periodUs, phaseUs, score, precision) of the best explanation, or null.
  (int, int, double, double)? best(int nowUs) {
    if (_events.length < 4) return null;
    final span = _events.last - _events.first;
    if (span <= 0) return null;
    var bestScore = 0.0;
    var bestP = 0;
    var bestPhase = 0;
    var bestPrec = 0.0;
    for (var c = 0; c < nCand; c++) {
      final p = _periodUs[c];
      final tol = p ~/ 12; // +/- 1/12 of a period, a musical tolerance
      // Phase by circular mean of the events modulo p — no sweep.
      var sx = 0.0, sy = 0.0;
      for (final t in _events) {
        final a = 2 * pi * ((t - _events.first) % p) / p;
        sx += cos(a);
        sy += sin(a);
      }
      final phase = ((atan2(sy, sx) / (2 * pi)) * p).round();
      // Precision: events within tol of that phase. Recall: slots filled.
      var hit = 0;
      for (final t in _events) {
        var d = ((t - _events.first - phase) % p).abs();
        if (d > p - d) d = p - d;
        if (d <= tol) hit++;
      }
      final slots = (span / p).floor() + 1;
      final precision = hit / _events.length;
      final recall = min(1.0, hit / slots);
      final f = (precision + recall) == 0
          ? 0.0
          : 2 * precision * recall / (precision + recall);
      final score = f * _prior[c];
      if (score > bestScore) {
        bestScore = score;
        bestP = p;
        bestPhase = phase;
        bestPrec = precision;
      }
    }
    if (bestP == 0) return null;
    return (bestP, (_events.first + bestPhase) % bestP, bestScore, bestPrec);
  }
}

void _worstCase() {
  // Worst case the guard has to survive: a dense stream that fills the window.
  // 8 attacks/s for 8 s is 64 events, twice the hi-hat trace.
  final est = PeriodEstimator();
  final sw = Stopwatch();
  var t = 0;
  var n = 0;
  for (var i = 0; i < 4000; i++) {
    t += 125000;
    est.add(t);
    if (i % 2 == 0) {
      sw.start();
      est.best(t);
      sw.stop();
      n++;
    }
  }
  stdout.writeln('worst case (64 events in the window): '
      '${(sw.elapsedMicroseconds / n).toStringAsFixed(1)} us per decision');
}

void _material() {
  // What the SCORE says about material the density guard exists for.
  final rng = Random(3);
  void run(String name, List<int> ts) {
    final est = PeriodEstimator();
    final scores = <double>[];
    for (final t in ts) {
      est.add(t);
      final b = est.best(t);
      if (b != null && t > 10000000) scores.add(b.$3);
    }
    scores.sort();
    stdout.writeln('  ${name.padRight(26)} score p10=${scores.isEmpty ? "-" : scores[scores.length ~/ 10].toStringAsFixed(3)} '
        'p50=${scores.isEmpty ? "-" : scores[scores.length ~/ 2].toStringAsFixed(3)} '
        'p90=${scores.isEmpty ? "-" : scores[scores.length * 9 ~/ 10].toStringAsFixed(3)}');
  }

  // a) a held tone: 5.9 attacks/s of leakage, no periodicity (test 13)
  final held = <int>[];
  for (var t = 0; t < 30000000; t += 10000) {
    if (rng.nextDouble() < 0.059) held.add(t);
  }
  run('held tone, 5.9/s random', held);
  // b) applause-like: 12/s random
  final clap = <int>[];
  for (var t = 0; t < 30000000; t += 10000) {
    if (rng.nextDouble() < 0.12) clap.add(t);
  }
  run('applause-like, 12/s random', clap);
  // c) a clean 120 BPM kick
  final kick = <int>[for (var k = 0; k < 60; k++) k * 500000];
  run('clean kick 120', kick);
  // d) kick + hat on eighths
  final kh = <int>[];
  for (var k = 0; k < 60; k++) {
    kh.add(k * 500000);
    kh.add(k * 500000 + 250000);
  }
  run('kick + hat on eighths', kh);
}

void main(List<String> args) {
  _worstCase();
  _material();
  for (final path in args) {
    final trace = GridTrace.fromJsonString(File(path).readAsStringSync());
    final det = AttackDetector()
      ..applyRemoteConfig(<String, dynamic>{'atk_enabled': 1});
    final est = PeriodEstimator();
    final picks = <double>[];
    var decisions = 0;
    var lastDecisionUs = 0;
    final sw = Stopwatch();
    for (final f in trace.frames) {
      final hit = det.ingest(tUs: f.tUs, osf: f.nativeOsf);
      if (hit != null) est.add(hit.tUs);
      if (f.tUs - lastDecisionUs < 250000) continue;
      lastDecisionUs = f.tUs;
      sw.start();
      final b = est.best(f.tUs);
      sw.stop();
      decisions++;
      if (b != null && f.tUs > 10000000) picks.add(60000000 / b.$1);
    }
    picks.sort();
    final b = est.best(trace.frames.last.tUs);
    final short = path.split(RegExp(r"[\/]")).last;
    stdout.writeln(short);
    stdout.writeln('  decisions $decisions  total ${sw.elapsedMicroseconds} us'
        '  per decision ${(sw.elapsedMicroseconds / decisions).toStringAsFixed(1)} us');
    final frames = trace.frames.length;
    stdout.writeln('  amortised over $frames frames: '
        '${(sw.elapsedMicroseconds / frames).toStringAsFixed(2)} us/frame');
    if (picks.isNotEmpty) {
      stdout.writeln('  picked bpm  p10=${picks[picks.length ~/ 10].toStringAsFixed(1)} '
          'p50=${picks[picks.length ~/ 2].toStringAsFixed(1)} '
          'p90=${picks[picks.length * 9 ~/ 10].toStringAsFixed(1)}');
    }
    // Sigma diagnostic: the raw F of the octave pair, no prior applied.
    final f120 = est.rawF(500000);
    final f240 = est.rawF(250000);
    final f60 = est.rawF(1000000);
    stdout.writeln('  raw F (no prior)  60=${f60.$1.toStringAsFixed(3)}  '
        '120=${f120.$1.toStringAsFixed(3)}  240=${f240.$1.toStringAsFixed(3)}');
    for (final sigma in <double>[0.55, 0.8, 0.9, 1.0, 1.1]) {
      double pri(double bpm) {
        final z = log(bpm / 120.0) / sigma;
        return exp(-0.5 * z * z);
      }

      final a = f120.$1 * pri(120);
      final c = f240.$1 * pri(240);
      final d = f60.$1 * pri(60);
      final winner = (a >= c && a >= d) ? '120' : (c > d ? '240' : '60');
      stdout.writeln('    sigma ${sigma.toStringAsFixed(2)}  '
          '60=${d.toStringAsFixed(3)}  120=${a.toStringAsFixed(3)}  '
          '240=${c.toStringAsFixed(3)}   winner $winner');
    }
    if (b != null) {
      stdout.writeln('  final       ${(60000000 / b.$1).toStringAsFixed(2)} bpm  '
          'score ${b.$3.toStringAsFixed(3)}  precision ${b.$4.toStringAsFixed(3)}');
    }
  }
}
