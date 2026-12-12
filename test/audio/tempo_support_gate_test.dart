// test/audio/tempo_support_gate_test.dart — tsg_enabled (issue-115).
import 'dart:math';

import 'package:crowd/audio/audio_analyzer.dart';
import 'package:crowd/audio/tempo_support_gate.dart';
import 'package:flutter_test/flutter_test.dart';

TempoSupportGate _on([Map<String, dynamic> extra = const {}]) =>
    TempoSupportGate()..applyRemoteConfig({'tsg_enabled': 1, ...extra});

/// Voters in the analyzer's order: native tempo, bank, IOI, BEX, period.
List<double> _v(double nat, double bank, double ioi, double bex, double per) =>
    [nat, bank, ioi, bex, per];

void main() {
  test('off by default: every value passes bit-exactly', () {
    final g = TempoSupportGate();
    final rng = Random(7);
    for (var i = 0; i < 2000; i++) {
      final bpm = 40 + rng.nextDouble() * 200;
      expect(g.onFrame(nowMs: i * 16.0, bpm: bpm, voters: _v(124, 124, 92.7, 124, 125)), bpm);
    }
    expect(g.suppressed + g.adopted, 0);
  });

  test('field 6e239d2e @ 21:32: a lone IOI 92.7 cannot take 124 from bank + period', () {
    final g = _on();
    // 124 established with bank + period behind it.
    for (var t = 0.0; t < 3000; t += 16) {
      expect(g.onFrame(nowMs: t, bpm: 124.5, voters: _v(0, 124, 124.5, 0, 125)), 124.5);
    }
    // The chain switches to the IOI, which alone reads 92.7 (3:4).
    for (var t = 3000.0; t < 11000; t += 16) {
      final out = g.onFrame(nowMs: t, bpm: 92.7, voters: _v(0, 124, 92.7, 82.2, 125));
      expect(out, closeTo(124.5, 0.6), reason: 't=$t');
    }
    expect(g.holding, isTrue);
    // The chain comes back: the hold ends (once it stayed back for grace)
    // without ever publishing 92.7.
    for (var t = 11000.0; t < 13600; t += 16) {
      expect(g.onFrame(nowMs: t, bpm: 124.5, voters: _v(0, 124, 124, 0, 125)), 124.5);
    }
    expect(g.holding, isFalse);
    expect(g.suppressed, 1);
    expect(g.adopted, 0);
  });

  test('a candidate two detectors confirm passes at once (a real tempo change)', () {
    final g = _on();
    for (var t = 0.0; t < 3000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 128, 0, 0));
    }
    // New song at 100: native + bank already agree.
    expect(g.onFrame(nowMs: 3000, bpm: 100, voters: _v(100, 101, 128, 0, 0)), 100);
    expect(g.holding, isFalse);
  });

  test('a lone candidate is adopted after the held tempo loses its backing for grace', () {
    final g = _on({'tsg_grace_ms': 2000});
    for (var t = 0.0; t < 3000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 0, 0, 0));
    }
    // Everyone left 128; only the IOI reports 150.
    var adoptedAt = -1.0;
    for (var t = 3000.0; t < 8000; t += 16) {
      final out = g.onFrame(nowMs: t, bpm: 150, voters: _v(0, 0, 150, 0, 0));
      if (out == 150 && adoptedAt < 0) adoptedAt = t;
    }
    expect(adoptedAt, greaterThanOrEqualTo(5000)); // grace counted from the hold start
    expect(adoptedAt, lessThan(5100));
    expect(g.adopted, 1);
  });

  test('max hold caps a hold even while the held tempo stays backed', () {
    final g = _on({'tsg_max_hold_ms': 5000});
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 0, 0, 0));
    }
    var out = 0.0;
    for (var t = 2000.0; t <= 7100; t += 16) {
      out = g.onFrame(nowMs: t, bpm: 96, voters: _v(128, 128, 96, 0, 0));
    }
    expect(out, 96);
    expect(g.adopted, 1);
  });

  test('changes below tsg_jump track freely (DJ pitch bend / ramp)', () {
    final g = _on();
    var bpm = 124.0;
    for (var t = 0.0; t < 20000; t += 16) {
      bpm += 0.002; // ~2 BPM/s ramp, every frame lone
      expect(g.onFrame(nowMs: t, bpm: bpm, voters: _v(0, 0, bpm, 0, 0)), bpm);
    }
    expect(g.holding, isFalse);
  });

  test('an unearned tempo (first readings of a song, a lone value) is never protected', () {
    final g = _on();
    // Warm-up garbage that only one detector ever reported.
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 118.2, voters: _v(194, 92, 118.2, 0, 0));
    }
    expect(g.onFrame(nowMs: 2000, bpm: 103, voters: _v(153, 90, 103, 91.5, 0)), 103);
    expect(g.holding, isFalse);
  });

  test('a lone value that took over (via max hold) does not get protected', () {
    final g = _on({'tsg_max_hold_ms': 1000});
    for (var t = 0.0; t < 1000; t += 16) {
      g.onFrame(nowMs: t, bpm: 130, voters: _v(130, 130, 175.3, 0, 0));
    }
    // IOI parked at 175.3 eventually wins through the cap.
    var t = 1000.0;
    for (; t < 2200; t += 16) {
      g.onFrame(nowMs: t, bpm: 175.3, voters: _v(130, 130, 175.3, 0, 0));
    }
    expect(g.adopted, 1);
    // 175.3 never had two backers: going back to 130 is not held.
    expect(g.onFrame(nowMs: t, bpm: 130, voters: _v(130, 130, 175.3, 0, 0)), 130);
    expect(g.holding, isFalse);
  });

  test('the held tempo follows its backers instead of freezing', () {
    final g = _on();
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 96.5, voters: _v(0, 0, 96.5, 0, 95));
    }
    // Candidate 184 (lone); backers settle at 92-93 (truth 91).
    var out = 0.0;
    for (var t = 2000.0; t < 6000; t += 16) {
      out = g.onFrame(nowMs: t, bpm: 184, voters: _v(138, 0, 93.4, 92, 92.3));
    }
    expect(out, closeTo(92.6, 0.5));
  });

  test('ping-pong between a backed tempo and a lone alias never publishes the alias', () {
    final g = _on({'tsg_max_hold_ms': 120000});
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 86, voters: _v(86, 86, 175.3, 0, 0));
    }
    var t = 2000.0;
    for (var cycle = 0; cycle < 20; cycle++) {
      for (var i = 0; i < 60; i++, t += 16) {
        // 1 s on the alias, which only the parked IOI reports.
        expect(g.onFrame(nowMs: t, bpm: 175.3, voters: _v(86, 86, 175.3, 0, 0)), closeTo(86, 0.1));
      }
      for (var i = 0; i < 60; i++, t += 16) {
        expect(g.onFrame(nowMs: t, bpm: 86, voters: _v(86, 86, 175.3, 0, 0)), 86);
      }
    }
    // One excursion: the 1 s returns are shorter than grace.
    expect(g.adopted, 0);
    expect(g.holding, isTrue);
    for (; t < 45000; t += 16) {
      g.onFrame(nowMs: t, bpm: 86, voters: _v(86, 86, 175.3, 0, 0));
    }
    expect(g.holding, isFalse);
    expect(g.suppressed, 1);
  });

  test('0.6 s returns every 2.4 s do not keep an unbacked tempo (QA round 2)', () {
    final g = _on();
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 124, voters: _v(124, 124, 0, 0, 0));
    }
    var firstAt100 = -1.0;
    for (var t = 2000.0; t < 62000; t += 16) {
      final phase = (t - 2000) % 2400;
      final near = phase >= 1800; // 1.8 s at 100, then 0.6 s back at 124
      final out = g.onFrame(nowMs: t, bpm: near ? 124 : 100, voters: _v(0, 0, 100, 0, 0));
      if (!near && out == 100 && firstAt100 < 0) firstAt100 = t;
    }
    expect(firstAt100, greaterThan(0));
    expect(firstAt100, lessThan(2000 + 2500 + 2400 + 100)); // grace + one cycle
  });

  test('a one-frame flicker back does not restart the excursion clocks (QA probe)', () {
    final g = _on();
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 124, voters: _v(124, 124, 0, 0, 0));
    }
    // The real tempo moves to 100; only the IOI sees it, nobody backs 124.
    // The chain flickers back to 124 for ONE frame every 2 s.
    var firstAt100 = -1.0;
    var i = 0;
    for (var t = 2000.0; t < 66000; t += 16, i++) {
      final flicker = i % 125 == 124;
      final out = g.onFrame(
          nowMs: t, bpm: flicker ? 124 : 100, voters: _v(0, 0, 100, 0, 0));
      if (!flicker && out == 100 && firstAt100 < 0) firstAt100 = t;
    }
    expect(firstAt100, inInclusiveRange(4500, 4600)); // grace, not forever
    expect(g.adopted, greaterThanOrEqualTo(1));
  });

  test('a backed tempo flickering away is still capped by max hold per excursion', () {
    final g = _on({'tsg_max_hold_ms': 5000});
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 0, 0, 0));
    }
    var adoptedAt = -1.0;
    var i = 0;
    for (var t = 2000.0; t < 12000; t += 16, i++) {
      final flicker = i % 60 == 59; // one frame back every ~1 s
      final out = g.onFrame(
          nowMs: t, bpm: flicker ? 128 : 96, voters: _v(128, 128, 96, 0, 0));
      if (out == 96 && adoptedAt < 0) adoptedAt = t;
    }
    expect(adoptedAt, inInclusiveRange(7000, 7100));
  });

  test('no tempo (0, NaN, infinity) passes and drops any hold', () {
    final g = _on();
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 0, 0, 0));
    }
    g.onFrame(nowMs: 2000, bpm: 96, voters: _v(128, 128, 96, 0, 0));
    expect(g.holding, isTrue);
    expect(g.onFrame(nowMs: 2016, bpm: 0, voters: _v(0, 0, 0, 0, 0)), 0);
    expect(g.holding, isFalse);
    expect(g.onFrame(nowMs: 2032, bpm: double.nan, voters: _v(0, 0, 0, 0, 0)).isNaN, isTrue);
    expect(g.onFrame(nowMs: 2048, bpm: double.infinity, voters: _v(0, 0, 0, 0, 0)),
        double.infinity);
    // After the gap the first value is simply adopted.
    expect(g.onFrame(nowMs: 3000, bpm: 96, voters: _v(0, 0, 96, 0, 0)), 96);
  });

  test('garbage voters (0, negative, NaN, infinity) never count as support', () {
    final g = _on();
    final junk = _v(double.nan, -128, double.infinity, 0, -1);
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: junk);
    }
    // 128 never earned support -> a jump passes.
    expect(g.onFrame(nowMs: 2000, bpm: 96, voters: junk), 96);
  });

  test('config clamps every key and turning the gate off clears its state', () {
    final g = TempoSupportGate()
      ..applyRemoteConfig({
        'tsg_enabled': 1,
        'tsg_jump': 99,
        'tsg_tol': -1,
        'tsg_grace_ms': 1e9,
        'tsg_max_hold_ms': -5,
      });
    expect(g.jumpTol, 0.5);
    expect(g.tol, 0.01);
    expect(g.graceMs, 20000);
    expect(g.maxHoldMs, 1000); // never "no cap"
    g.applyRemoteConfig({'tsg_grace_ms': 0});
    expect(g.graceMs, 500); // 0 would make the gate a no-op that still logs
    g.applyRemoteConfig({'tsg_grace_ms': 1e9});
    g.applyRemoteConfig({'tsg_jump': double.nan, 'tsg_grace_ms': double.infinity});
    expect(g.jumpTol, 0.5);
    expect(g.graceMs, 20000);
    for (var t = 0.0; t < 2000; t += 16) {
      g.onFrame(nowMs: t, bpm: 128, voters: _v(128, 128, 0, 0, 0));
    }
    g.onFrame(nowMs: 2000, bpm: 60, voters: _v(128, 128, 60, 0, 0));
    expect(g.holding, isTrue);
    g.applyRemoteConfig({'tsg_enabled': 0});
    expect(g.holding, isFalse);
    expect(g.onFrame(nowMs: 2016, bpm: 60, voters: _v(128, 128, 60, 0, 0)), 60);
  });

  test('AudioAnalyzer wires the key and resets the gate', () {
    final a = AudioAnalyzer();
    expect(a.supportGate.enabled, isFalse);
    a.applyRemoteConfig({'tsg_enabled': 1, 'tsg_grace_ms': 4000});
    expect(a.supportGate.enabled, isTrue);
    expect(a.supportGate.graceMs, 4000);
    a.applyRemoteConfig({'tsg_enabled': 0});
    expect(a.supportGate.enabled, isFalse);
  });
}
