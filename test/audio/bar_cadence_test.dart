import 'dart:math';

import 'package:crowd/audio/bar_cadence.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feeds [BarCadence] 10 ms frames of a grid at [bpm] whose published phase is
/// pushed by [wobble] (beats, per beat index) — the re-phasing the real grid
/// does. Returns the swap times.
List<double> _run(
  BarCadence c, {
  required double bpm,
  double seconds = 30,
  double startMs = 0,
  double Function(int beat)? wobble,
  double Function(double t)? bpmAt,
  double leadMs = 0,
}) {
  final swaps = <double>[];
  var beatPos = 0.0; // integrated true beats
  var prevT = startMs;
  for (var t = startMs; t < startMs + seconds * 1000; t += 10) {
    final b = bpmAt?.call(t) ?? bpm;
    beatPos += (t - prevT) / (60000.0 / b);
    prevT = t;
    final w = wobble?.call(beatPos.floor()) ?? 0.0;
    var phase = (beatPos + w) % 1.0;
    if (phase < 0) phase += 1.0;
    if (c.onFrame(
      nowMs: t,
      phase: phase,
      bpm: b,
      leadMs: leadMs,
      beatInBar: beatPos.floor() % 4,
    )) {
      swaps.add(t);
    }
  }
  return swaps;
}

List<double> _gapsInBeats(List<double> swaps, double bpm) => [
  for (var i = 1; i < swaps.length; i++)
    (swaps[i] - swaps[i - 1]) / (60000.0 / bpm),
];

void main() {
  test('steady 100 BPM: every beat, evenly', () {
    final c = BarCadence();
    final gaps = _gapsInBeats(_run(c, bpm: 100), 100);
    expect(c.stride, 1);
    expect(gaps.length, greaterThan(45));
    for (final g in gaps) {
      expect(g, closeTo(1.0, 0.03));
    }
  });

  test('steady 150 BPM: every second beat, never 1 or 3', () {
    final c = BarCadence();
    final gaps = _gapsInBeats(_run(c, bpm: 150), 150);
    expect(c.stride, 2);
    for (final g in gaps) {
      expect(g, closeTo(2.0, 0.05));
    }
  });

  test('a grid re-phasing ±0.15 beat every beat does not reach the swaps', () {
    // Golden b1_128 before the flywheel: gaps alternating 1.32 / 1.68.
    final c = BarCadence();
    final swaps = _run(
      c,
      bpm: 110,
      seconds: 60,
      wobble: (b) => b.isEven ? 0.15 : -0.15,
    );
    final gaps = _gapsInBeats(swaps, 110).skip(10); // let the flywheel settle
    for (final g in gaps) {
      expect(g, closeTo(1.0, 0.12));
    }
  });

  test(
    'the flywheel follows a constant grid offset instead of ignoring it',
    () {
      final c = BarCadence();
      // Grid phase shifted by a quarter beat for the whole run: after settling,
      // swaps must sit at the shifted fire point, not the unshifted one.
      const bpm = 100.0;
      const beatMs = 600.0;
      final swaps = _run(c, bpm: bpm, seconds: 40, wobble: (_) => 0.25);
      for (final t in swaps.skip(40)) {
        var ph = (t / beatMs + 0.25) % 1.0; // published phase at the swap
        if (ph > 0.5) ph -= 1.0;
        expect(ph.abs(), lessThan(0.06));
      }
    },
  );

  test(
    'dead band keeps the stride it has; drifting 128 -> 136 never flips',
    () {
      final c = BarCadence();
      // 128 is below the 130 midpoint, so the first choice is every beat, and
      // a drift that stays inside 120-140 must never move it.
      final swaps = _run(
        c,
        bpm: 128,
        seconds: 60,
        bpmAt: (t) => 128 + 8 * (t / 60000.0),
      );
      expect(c.stride, 1);
      // ~132 beats in 60 s at stride 1; any stride-2 stretch would cut it.
      expect(swaps.length, greaterThan(125));
    },
  );

  test('octave jump 87 -> 174 re-chooses the stride within a few beats', () {
    final c = BarCadence();
    final swaps = _run(
      c,
      bpm: 87,
      seconds: 30,
      bpmAt: (t) => t < 10000 ? 87 : 174,
    );
    expect(c.stride, 2);
    final after = swaps.where((t) => t > 13000).toList();
    for (final g in _gapsInBeats(after, 174)) {
      expect(g, closeTo(2.0, 0.1));
    }
  });

  test('a grid frozen from the first frame still swaps (never-freeze)', () {
    // Golden n2_pink.sal3: locked at 140 BPM, published phase stuck at 0.07.
    final c = BarCadence();
    final swaps = <double>[];
    for (var t = 0.0; t < 20000; t += 10) {
      if (c.onFrame(nowMs: t, phase: 0.07, bpm: 140, leadMs: 85)) {
        swaps.add(t);
      }
    }
    expect(swaps.length, greaterThan(20)); // 140 BPM, stride 2, 20 s ≈ 23
    for (final g in _gapsInBeats(swaps, 140)) {
      expect(g, closeTo(2.0, 0.05));
    }
  });

  /// Median error (ms) of the swap against the TRUE grid fire point, when the
  /// grid really runs at [gridBpm] but reports [bpm], on [dtMs] frames with a
  /// ±[jit]-beat random re-phase per beat.
  double timingErrMs({
    required double bpm,
    required double gridBpm,
    double dtMs = 17,
    double jit = 0,
  }) {
    final r = Random(1);
    final c = BarCadence();
    const lead = 80.0;
    final gb = 60000 / gridBpm;
    final errs = <double>[];
    var w = 0.0;
    var lastBeat = -1;
    var n = 0;
    for (var t = 0.0; t < 120000; t += dtMs) {
      final beat = (t / gb).floor();
      if (beat != lastBeat) {
        lastBeat = beat;
        w = (r.nextDouble() * 2 - 1) * jit;
      }
      var p = (t / gb + w) % 1.0;
      if (p < 0) p += 1;
      if (c.onFrame(nowMs: t, phase: p, bpm: bpm, leadMs: lead) && n++ > 20) {
        var e = (t / gb) % 1.0 - (1 - lead / gb);
        if (e > 0.5) e -= 1;
        if (e < -0.5) e += 1;
        errs.add(e * gb);
      }
    }
    errs.sort();
    return errs[errs.length ~/ 2];
  }

  test('no frame-quantisation lag: 43 ms frames land on the fire point', () {
    // Before: the flywheel settled one whole frame late (+39 ms).
    expect(timingErrMs(bpm: 128, gridBpm: 128, dtMs: 43).abs(), lessThan(10));
  });

  test(
    'grid faster or slower than the reported BPM is tracked, not lagged',
    () {
      // Field cdcd0f32 (1.6.7+74): swaps at grid phase 0.0-0.37 instead of
      // ~0.83. Before the frequency term: +41 ms at 1.5 %, +80 ms at 3 %.
      for (final g in [125.0, 130.0, 132.0]) {
        expect(
          timingErrMs(bpm: 128, gridBpm: g, jit: 0.1).abs(),
          lessThan(15),
          reason: 'grid $g BPM reported as 128',
        );
      }
    },
  );

  /// Swaps vs the TRUE fire point (true beat − lead), with the grid published
  /// [gridOffset] beats away from the truth and heard kicks on the true beat
  /// (plus, with [offBeatBass], on every "and").
  List<double> kickRun({
    required double gridOffset,
    double kickGain = 0.15,
    bool offBeatBass = false,
    bool kicks = true,
  }) {
    const bpm = 120.0;
    const beatMs = 500.0;
    const lead = 80.0;
    final c = BarCadence()..kickGain = kickGain;
    final errs = <double>[];
    var nextKick = 0.0;
    var n = 0;
    for (var t = 0.0; t < 90000; t += 17) {
      while (kicks && t >= nextKick) {
        c.onKick(nowMs: nextKick, leadMs: lead);
        nextKick += offBeatBass ? beatMs / 2 : beatMs;
      }
      var p = (t / beatMs + gridOffset) % 1.0;
      if (p < 0) p += 1;
      if (c.onFrame(nowMs: t, phase: p, bpm: bpm, leadMs: lead) && n++ > 60) {
        var e = ((t + lead) / beatMs) % 1.0;
        if (e > 0.5) e -= 1;
        errs.add(e * beatMs);
      }
    }
    errs.sort();
    return errs;
  }

  double median(List<double> v) => v[v.length ~/ 2];

  test('heard kicks pull the swaps off a grid that runs 117 ms early', () {
    // 40c5a600 at 114 BPM: +117 ms from the heard kick.
    expect(
      median(kickRun(gridOffset: 0.234, kickGain: 0)).abs(),
      greaterThan(90),
    ); // grid only: follows the grid
    expect(median(kickRun(gridOffset: 0.234)).abs(), lessThan(20));
  });

  test('a grid on the "and" is moved onto a lone kick train', () {
    // 40c5a600 at 151 BPM: 43 % of swaps on the "and".
    expect(
      median(kickRun(gridOffset: 0.5, kickGain: 0)).abs(),
      greaterThan(200),
    );
    expect(median(kickRun(gridOffset: 0.5)).abs(), lessThan(20));
  });

  test('an off-beat bass line under the kick never flips it', () {
    final errs = kickRun(gridOffset: 0, offBeatBass: true);
    for (final e in errs) {
      expect(e.abs(), lessThan(60));
    }
  });

  test('kick + off-beat bass: kicks abstain, the grid decides', () {
    // b3_124_house.dev0: equal trains on the beat and on the "and". The swaps
    // follow the grid either way — never the midpoint between the trains.
    expect(
      median(kickRun(gridOffset: 0.05, offBeatBass: true)).abs(),
      lessThan(30),
    );
    final and = median(kickRun(gridOffset: 0.45, offBeatBass: true)).abs();
    expect(and, greaterThan(220)); // on the "and", as the grid says
  });

  test('no kicks: the grid alone steers, as before', () {
    expect(
      median(kickRun(gridOffset: 0.1, kicks: false)).abs(),
      greaterThan(40),
    );
    expect(median(kickRun(gridOffset: 0, kicks: false)).abs(), lessThan(15));
  });

  test(
    'KickEdge: a bass rise is a kick, a held bass is not, refractory holds',
    () {
      final k = KickEdge();
      expect(k.onFrame([0.0, 0.0], 0), isFalse);
      expect(k.onFrame([0.3, 0.2], 17), isTrue);
      expect(k.onFrame([0.3, 0.2], 34), isFalse); // held
      expect(k.onFrame([0.0, 0.0], 51), isFalse);
      expect(k.onFrame([0.3, 0.2], 68), isFalse); // inside 120 ms
      expect(k.onFrame([0.0, 0.0], 200), isFalse);
      expect(k.onFrame([0.3, 0.2], 217), isTrue);
    },
  );

  test('a backward phase jump is not a beat', () {
    final c = BarCadence();
    final swaps = <double>[];
    // Walk to phase 0.9, jump back to 0.6, walk on — no extra swap.
    var phase = 0.0;
    for (var t = 0.0; t < 20000; t += 10) {
      phase += 10 / 600.0;
      if (t == 10010) phase -= 0.3;
      if (c.onFrame(nowMs: t, phase: phase % 1.0, bpm: 100, leadMs: 0)) {
        swaps.add(t);
      }
    }
    for (final g in _gapsInBeats(swaps, 100)) {
      expect(g, greaterThan(0.6));
    }
  });

  test('a frame stall fires once, not a catch-up burst', () {
    final c = BarCadence();
    _run(c, bpm: 100, seconds: 5);
    var n = 0;
    // 3 s later, a single frame arrives.
    if (c.onFrame(nowMs: 8000, phase: 0.1, bpm: 100, leadMs: 0)) n++;
    if (c.onFrame(nowMs: 8010, phase: 0.12, bpm: 100, leadMs: 0)) n++;
    expect(n, lessThanOrEqualTo(1));
  });

  for (final lead in [0.0, 85.0]) {
    test('stride 2 lands on bar beats 1 and 3 (lead ${lead.round()} ms)', () {
      final c = BarCadence();
      const beatMs = 400.0; // 150 BPM
      final swaps = _run(c, bpm: 150, seconds: 20, leadMs: lead);
      expect(swaps, isNotEmpty);
      for (final t in swaps) {
        // The swap aims one lead before its beat.
        final beat = ((t + lead) / beatMs).round() % 4;
        expect(beat.isEven, isTrue, reason: 'swap at bar beat $beat');
      }
    });
  }

  test('reset clears the pattern, pause keeps it', () {
    final c = BarCadence();
    _run(c, bpm: 150, seconds: 5);
    c.pause();
    expect(c.stride, 2);
    c.reset();
    expect(c.stride, 0);
    expect(c.anchorBpm, 0);
  });

  // ── Transitions (bl_coast_ms, bl_acq_*, bl_jump_*, bl_stride_per_song) ──

  /// Feeds a clean grid at [bpm] from [fromMs] for [ms]; returns swap times.
  List<double> feed(
    BarCadence c,
    double bpm,
    double fromMs,
    double ms, {
    double phase0 = 0,
  }) {
    final out = <double>[];
    final beatMs = 60000 / bpm;
    for (var t = fromMs; t < fromMs + ms; t += 17) {
      var p = (t / beatMs + phase0) % 1.0;
      if (p < 0) p += 1;
      if (c.onFrame(nowMs: t, phase: p, bpm: bpm, leadMs: 0)) out.add(t);
    }
    return out;
  }

  test('coast off: coast() never swaps (the +76 behaviour)', () {
    final c = BarCadence();
    feed(c, 110, 0, 5000);
    expect(c.coast(5100), isFalse);
    expect(c.coast(9000), isFalse);
  });

  test('coast keeps the tempo and the phase through a grid dropout', () {
    final c = BarCadence()..coastMs = 8000;
    final before = feed(c, 110, 0, 10000);
    final coasted = <double>[];
    for (var t = 10000.0; t < 14000; t += 17) {
      if (c.coast(t)) coasted.add(t);
    }
    expect(coasted.length, greaterThanOrEqualTo(6)); // ~7 beats at 110
    const beatMs = 60000 / 110;
    for (final t in coasted) {
      // Still on the old grid: whole beats from the last pre-dropout swap.
      final k = (t - before.last) / beatMs;
      expect((k - k.round()).abs(), lessThan(0.06));
    }
  });

  test('grid back at the same tempo after a coast: no re-seed, same phase', () {
    final c = BarCadence()..coastMs = 8000;
    feed(c, 110, 0, 10000);
    for (var t = 10000.0; t < 13000; t += 17) {
      c.coast(t);
    }
    final back = feed(c, 110, 13000, 5000);
    const beatMs = 60000 / 110;
    for (final t in back) {
      final k = t / beatMs;
      expect((k - k.round()).abs(), lessThan(0.06));
    }
    expect(c.stride, 1);
  });

  test('grid back at a new tempo after a coast: re-seeds at once', () {
    final c = BarCadence()
      ..coastMs = 8000
      ..stridePerSong = true;
    feed(c, 110, 0, 10000);
    expect(c.stride, 1);
    for (var t = 10000.0; t < 12000; t += 17) {
      c.coast(t);
    }
    final back = feed(c, 150, 12000, 6000, phase0: 0.3);
    expect(c.anchorBpm, closeTo(150, 1));
    expect(c.stride, 2);
    // From the second swap on, every gap is two beats of the NEW tempo.
    for (final g in _gapsInBeats(back.skip(1).toList(), 150)) {
      expect(g, closeTo(2.0, 0.1));
    }
  });

  test(
    'a silent frame gap (rms gate) keeps the phase instead of restarting',
    () {
      final c = BarCadence()..coastMs = 8000;
      feed(c, 110, 0, 10000);
      // 3.3 s with no frames at all, then the same grid.
      final back = feed(c, 110, 13300, 4000);
      const beatMs = 60000 / 110;
      for (final t in back) {
        final k = t / beatMs;
        expect((k - k.round()).abs(), lessThan(0.06));
      }
    },
  );

  /// Median |phase error| (beats) of swaps 4–8 beats after the grid jumps by
  /// [jump] beats at 10 s.
  double afterJump(BarCadence c, double jump) {
    const beatMs = 500.0;
    final errs = <double>[];
    for (var t = 0.0; t < 20000; t += 17) {
      final shift = t >= 10000 ? jump : 0.0;
      var p = (t / beatMs + shift) % 1.0;
      if (p < 0) p += 1;
      if (c.onFrame(nowMs: t, phase: p, bpm: 120, leadMs: 0) &&
          t > 10000 + 4 * beatMs &&
          t < 10000 + 8 * beatMs) {
        var e = (t / beatMs + shift) % 1.0;
        if (e > 0.5) e -= 1;
        errs.add(e.abs());
      }
    }
    errs.sort();
    return errs[errs.length ~/ 2];
  }

  test('acquisition gear: a lasting 0.35-beat jump is caught faster', () {
    final slow = afterJump(BarCadence(), 0.35);
    final fast = afterJump(BarCadence()..acqBeats = 4, 0.35);
    expect(fast, lessThan(slow * 0.6));
    expect(fast, lessThan(0.1));
  });

  test('acquisition gear does not fire on an alternating wobble', () {
    final a = BarCadence();
    final b = BarCadence()..acqBeats = 4;
    final ga = _gapsInBeats(
      _run(
        a,
        bpm: 110,
        seconds: 60,
        wobble: (k) => k.isEven ? 0.3 : -0.3,
      ).skip(10).toList(),
      110,
    );
    final gb = _gapsInBeats(
      _run(
        b,
        bpm: 110,
        seconds: 60,
        wobble: (k) => k.isEven ? 0.3 : -0.3,
      ).skip(10).toList(),
      110,
    );
    double sd(List<double> v) {
      final m = v.reduce((x, y) => x + y) / v.length;
      return sqrt(
        v.map((x) => (x - m) * (x - m)).reduce((x, y) => x + y) / v.length,
      );
    }

    expect(sd(gb), lessThanOrEqualTo(sd(ga) * 1.05));
  });

  test('tempo jump > 3 % for 3 beats re-seeds; below it the anchor glides', () {
    double anchorAfter(BarCadence c) {
      _run(c, bpm: 124, seconds: 20, bpmAt: (t) => t < 10000 ? 124 : 128);
      return c.anchorBpm;
    }

    // 124 -> 128 is 3.2 %: re-seeded, the anchor IS the new tempo.
    expect(anchorAfter(BarCadence()..jumpPct = 3), closeTo(128, 0.3));
    // Off: the legacy 8 % snap does not see it; 10 s later the 16-beat glide
    // is still more than 1 BPM short.
    expect(anchorAfter(BarCadence()), lessThan(127.2));
    // 2 % never re-seeds with a 3 % threshold.
    final c = BarCadence()..jumpPct = 3;
    _run(c, bpm: 125, seconds: 20, bpmAt: (t) => t < 10000 ? 125 : 127.5);
    expect(c.stride, 1);
  });

  test('stride per song: chosen at the seed, fixed through a drift', () {
    final c = BarCadence()
      ..stridePerSong = true
      ..strideSplit = 128;
    // 131 at the seed -> 2; drifting down to 121 inside the song keeps 2
    // (the legacy thresholds would have gone to 1 below 120 after 8 s).
    _run(c, bpm: 131, seconds: 60, bpmAt: (t) => 131 - 10 * (t / 60000));
    expect(c.stride, 2);
    // A new song below the split, via reset: 1.
    c.reset();
    _run(c, bpm: 125, seconds: 5);
    expect(c.stride, 1);
  });

  test('flywheelPhase agrees with the grid it has been following', () {
    final c = BarCadence();
    _run(c, bpm: 120, seconds: 20, leadMs: 80);
    final fp = c.flywheelPhase(20000, 80)!;
    final grid = (20000 / 500) % 1.0;
    var e = fp - grid;
    e -= e.roundToDouble();
    expect(e.abs(), lessThan(0.05));
    expect(BarCadence().flywheelPhase(0, 80), isNull);
  });

  test('jump rule: not while the owner disallows it (low confidence)', () {
    final c = BarCadence()..jumpPct = 3;
    const bpm1 = 124.0;
    for (var t = 0.0; t < 20000; t += 17) {
      final bpm = t < 10000 ? bpm1 : 128.0;
      var p = (t * bpm / 60000) % 1.0;
      c.onFrame(
        nowMs: t,
        phase: p,
        bpm: bpm,
        leadMs: 0,
        jumpAllowed: t < 10000,
      );
    }
    // Only the slow glide moved the anchor: no re-seed happened.
    expect(c.seeds, 0);
    expect(c.anchorBpm, lessThan(127.2));
  });

  test('jump rule: a wandering tempo (fake lock on speech) never re-seeds', () {
    final c = BarCadence()..jumpPct = 3;
    // 120 steady, then alternating 124.5 / 128.5 — every beat > 3 % off, but
    // never two beats within 1 % of each other.
    _run(
      c,
      bpm: 120,
      seconds: 30,
      bpmAt: (t) =>
          t < 10000 ? 120 : (((t / 500).floor()).isEven ? 124.5 : 128.5),
    );
    expect(c.seeds, 0);
  });

  group('bl_src_consistency', () {
    test('tempiAgree: equal, octave and small drift agree; 3:2 does not', () {
      expect(BarCadence.tempiAgree(128, 128, 0.03), isTrue);
      expect(BarCadence.tempiAgree(130, 128, 0.03), isTrue); // 1.6 %
      expect(BarCadence.tempiAgree(64, 128, 0.03), isTrue); // 1:2
      expect(BarCadence.tempiAgree(256, 128, 0.03), isTrue); // 2:1
      expect(BarCadence.tempiAgree(85, 128, 0.03), isFalse); // 2:3 (t1/t2)
      expect(BarCadence.tempiAgree(174, 116, 0.03), isFalse); // 3:2
      expect(BarCadence.tempiAgree(0, 128, 0.03), isTrue); // no native
    });

    test('an untrusted PLL rotating at 85 BPM does not drag the cadence', () {
      // The true song is 128 and the flywheel was seeded on it; the grid it
      // is then fed is an 85-BPM PLL. Untrusted: swaps stay on the 128 grid.
      List<double> run({required bool trusted}) {
        final c = BarCadence();
        final errs = <double>[];
        const beatMs = 60000 / 128;
        for (var t = 0.0; t < 30000; t += 17) {
          final phase = t < 10000
              ? (t / beatMs) % 1.0
              : (t * 85 / 60000) % 1.0; // the wrong-tempo PLL
          if (c.onFrame(
                nowMs: t,
                phase: phase,
                bpm: 128,
                leadMs: 0,
                pllTrusted: t < 10000 || trusted,
              ) &&
              t > 12000) {
            var e = (t / beatMs) % 1.0;
            if (e > 0.5) e -= 1;
            errs.add(e.abs());
          }
        }
        errs.sort();
        return errs;
      }

      final gated = run(trusted: false);
      final open = run(trusted: true);
      expect(gated.last, lessThan(0.05));
      expect(open[open.length ~/ 2], greaterThan(0.1));
    });

    test('keys are parsed and clamped', () {
      final c = BarCadence()
        ..applyRemoteConfig({'bl_src_consistency': 1, 'bl_src_tol': 0.9});
      expect(c.srcConsistency, isTrue);
      expect(c.srcTol, 0.2);
    });
  });

  test('transition keys are clamped', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_coast_ms': 99999,
        'bl_acq_beats': 99,
        'bl_acq_phase_gain': 5,
        'bl_acq_tempo_alpha': -1,
        'bl_jump_pct': 50,
        'bl_jump_beats': 0,
        'bl_stride_per_song': 1,
        'bl_stride_split': 10,
        'bl_jump_min_conf': 7,
      });
    expect(c.coastMs, 30000);
    expect(c.acqBeats, 16);
    expect(c.acqPhaseGain, 1);
    expect(c.acqTempoAlpha, 0);
    expect(c.jumpPct, 20);
    expect(c.jumpBeats, 1);
    expect(c.stridePerSong, isTrue);
    expect(c.strideSplit, 60);
    expect(c.jumpMinConf, 1);
  });

  test('invalid input never swaps', () {
    final c = BarCadence();
    expect(c.onFrame(nowMs: 0, phase: 0.99, bpm: 0, leadMs: 0), isFalse);
    expect(
      c.onFrame(nowMs: 10, phase: double.nan, bpm: 120, leadMs: 0),
      isFalse,
    );
  });

  test('remote config is clamped', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_slow_bpm': 10,
        'bl_fast_bpm': 5,
        'bl_hold_ms': -1,
        'bl_phase_gain': 7,
        'bl_freq_gain': 1,
        'bl_kick_gain': 9,
        'bl_grid_gain_kick': -1,
        'bl_kick_window': 0.9,
      });
    expect(c.slowBpm, 60);
    expect(c.fastBpm, 60);
    expect(c.holdMs, 0);
    expect(c.phaseGain, 1);
    expect(c.freqGain, 0.05);
    expect(c.kickGain, 0.5);
    expect(c.gridGainWithKicks, 0);
    expect(c.kickWindow, 0.25);
  });

  group('sl_stride (section level → stride, bar-aligned)', () {
    /// 10 ms frames of a steady grid; [override] gives the section stride at
    /// time t. Returns (swap time, beat index) pairs.
    List<(double, int)> runSection(
      BarCadence c, {
      required double bpm,
      required double seconds,
      required int? Function(double t) override,
    }) {
      c.sectionStride = true;
      final out = <(double, int)>[];
      final beatMs = 60000.0 / bpm;
      for (var t = 0.0; t < seconds * 1000; t += 10) {
        final beatPos = t / beatMs;
        c.strideOverride = override(t);
        if (c.onFrame(
          nowMs: t,
          phase: beatPos % 1.0,
          bpm: bpm,
          leadMs: 0,
          beatInBar: beatPos.floor() % 4,
        )) {
          out.add((t, (t / beatMs).round()));
        }
      }
      return out;
    }

    test('random level changes: every gap is 1, 2, 4 or 8 beats', () {
      final rng = Random(5);
      // A new wish every 0.5–6 s, anywhere in the bar.
      final wishes = <(double, int?)>[];
      for (var t = 0.0; t < 300000; t += 500 + rng.nextInt(5500)) {
        wishes.add((t, [1, 4, 8, null][rng.nextInt(4)]));
      }
      int? wish(double t) {
        int? w;
        for (final (at, v) in wishes) {
          if (at <= t) w = v;
        }
        return w;
      }

      for (final bpm in [96.0, 128.0, 150.0]) {
        final c = BarCadence();
        final swaps = runSection(c, bpm: bpm, seconds: 300, override: wish);
        final beats = [for (final s in swaps) s.$2];
        for (var i = 1; i < beats.length; i++) {
          expect(
            [1, 2, 4, 8],
            contains(beats[i] - beats[i - 1]),
            reason: 'gap ${beats[i] - beats[i - 1]} beats at $bpm BPM',
          );
        }
      }
    });

    test('stride 4 swaps on beat 1 of the bar only', () {
      final c = BarCadence();
      final swaps = runSection(c, bpm: 120, seconds: 60, override: (_) => 4);
      expect(swaps.length, greaterThan(20));
      for (final (_, beat) in swaps.skip(1)) {
        expect(beat % 4, 0);
      }
    });

    test('a change mid-bar waits for the next bar', () {
      final c = BarCadence();
      // 1 until 10.3 s (mid-bar at 120 BPM: bar = 2 s), then 4.
      final swaps = runSection(
        c,
        bpm: 120,
        seconds: 20,
        override: (t) => t < 10300 ? 1 : 4,
      );
      final after = swaps.where((s) => s.$1 > 10300).toList();
      // Beats 21, 22, 23 still every beat, then bar starts at 24.
      expect(after.first.$2, 21);
      expect(
        after.map((s) => s.$2).where((b) => b >= 24).every((b) => b % 4 == 0),
        isTrue,
      );
    });

    test('flag off: the override is ignored (tempo rule, as before)', () {
      final c = BarCadence();
      final swaps = <double>[];
      for (var t = 0.0; t < 20000; t += 10) {
        c.strideOverride = 4;
        if (c.onFrame(nowMs: t, phase: (t / 500) % 1.0, bpm: 120, leadMs: 0)) {
          swaps.add(t);
        }
      }
      expect(c.stride, isNot(4));
    });
  });

  group('bl_steady_gain (heavier flywheel in a steady song)', () {
    test('random grid wobble ±0.12 beat: steady swaps jitter less', () {
      final rng = Random(9);
      final w = List.generate(400, (_) => (rng.nextDouble() - 0.5) * 0.24);
      final off = BarCadence();
      final on = BarCadence()..steadyGain = true;
      final a = _run(off, bpm: 110, seconds: 60, wobble: (b) => w[b % 400]);
      final b = _run(on, bpm: 110, seconds: 60, wobble: (b) => w[b % 400]);
      expect(on.steadyWeight, 1.0);
      // Where the swaps land against the TRUE beat (the grid wobbles around
      // it): the spread is what the owner sees as early / late.
      double phaseSd(List<double> sw) {
        const beat = 60000 / 110;
        final e = [
          for (final t in sw)
            if (t > 30000) (t / beat - (t / beat).roundToDouble()) * beat,
        ];
        final m = e.reduce((x, y) => x + y) / e.length;
        return sqrt(
          e.map((x) => (x - m) * (x - m)).reduce((x, y) => x + y) / e.length,
        );
      }

      expect(
        phaseSd(b),
        lessThan(phaseSd(a) * 0.7),
        reason: 'off ${phaseSd(a)} ms, on ${phaseSd(b)} ms',
      );
    });

    test('a tempo change drops back to the normal gain at once', () {
      final c = BarCadence()..steadyGain = true;
      _run(c, bpm: 120, seconds: 40);
      expect(c.steadyWeight, 1.0);
      _run(c, bpm: 124, seconds: 2, startMs: 40000);
      expect(c.steadyWeight, 0.0);
    });

    test('three big phase errors in a row drop back too', () {
      final c = BarCadence()..steadyGain = true;
      _run(c, bpm: 120, seconds: 40);
      expect(c.steadyWeight, 1.0);
      // The grid jumps 0.4 beat and stays there.
      _run(c, bpm: 120, seconds: 3, startMs: 40000, wobble: (_) => 0.4);
      expect(c.steadyWeight, 0.0);
    });

    test('flag off: identical to before (no steady weight ever)', () {
      final c = BarCadence();
      _run(c, bpm: 120, seconds: 60);
      expect(c.steadyWeight, 0.0);
    });

    test('remote config: numeric flag, clamped gain', () {
      final c = BarCadence()
        ..applyRemoteConfig({'bl_steady_gain': 1, 'bl_steady_phase_gain': 0.5});
      expect(c.steadyGain, isTrue);
      expect(c.steadyPhaseGain, 0.15);
    });
  });

  group('bl_snap_hold_freq (a snap is a phase step, not period evidence)', () {
    // Closed loop, work/issue-16.md: a perfect phase source on a 128 BPM song,
    // BarCadence told 129.28 BPM (+1 % period error, the integral has to
    // carry it). 60 s steady, then the source steps +[stepMs] with a snap
    // (a re-entry from coast / a heard-hit snap) and steps back 4 s later
    // with another snap. Returns every fire time and the instant of the
    // second snap.
    const trueBpm = 128.0;
    const beatMs = 60000.0 / trueBpm;
    const lead = 40.0;

    ({List<double> fires, double backMs}) snapLoop(
      BarCadence c, {
      double stepMs = 200,
      bool snaps = true,
      bool phaseOnly = false,
    }) {
      var offset = 0.0;
      var stepAt = -1.0;
      var backAt = -1.0;
      final fires = <double>[];
      for (var t = 0.0; t < 160000; t += 16.0) {
        if (stepAt < 0 && t >= 60000) {
          offset = stepMs;
          if (snaps) c.snapNextObservation(phaseOnly: phaseOnly);
          stepAt = t;
        }
        if (backAt < 0 && stepAt > 0 && t >= stepAt + 4000) {
          offset = 0;
          if (snaps) c.snapNextObservation(phaseOnly: phaseOnly);
          backAt = t;
        }
        var ph = ((t - offset) / beatMs) % 1.0;
        if (ph < 0) ph += 1.0;
        if (c.onFrame(nowMs: t, phase: ph, bpm: trueBpm * 1.01, leadMs: lead)) {
          fires.add(t);
        }
      }
      return (fires: fires, backMs: backAt);
    }

    /// Worst |fire error| (ms, against one lead before a true beat) over
    /// beats [from, to) after [backMs].
    double worstAfter(
      List<double> fires,
      double backMs, {
      int from = 8,
      int to = 60,
    }) {
      var worst = 0.0;
      for (final f in fires) {
        final k = (f - backMs) / beatMs;
        if (k < from || k >= to) continue;
        var e = (f + lead) % beatMs;
        if (e > beatMs / 2) e -= beatMs;
        worst = max(worst, e.abs());
      }
      return worst;
    }

    test('steady flywheel, +1 % period error, +200 ms snap and back: '
        'on stays on the beat, off documents the windup', () {
      final off = BarCadence()..steadyGain = true;
      final on = BarCadence()
        ..steadyGain = true
        ..applyRemoteConfig({'bl_snap_hold_freq': 1});
      final a = snapLoop(off);
      final b = snapLoop(on);
      final worstOff = worstAfter(a.fires, a.backMs);
      final worstOn = worstAfter(b.fires, b.backMs);
      // Measured when written: off 141.75 ms, on 13.25 ms.
      expect(worstOn, lessThan(40), reason: 'on $worstOn ms');
      expect(worstOff, greaterThan(100), reason: 'off $worstOff ms (the bug)');
      // Before the first snap the two are the same loop.
      expect(
        [
          for (final f in b.fires)
            if (f < 60000) f,
        ],
        [
          for (final f in a.fires)
            if (f < 60000) f,
        ],
      );
    });

    test('phaseOnly snap holds the integral with bl_snap_hold_freq off', () {
      // PhaseResolver (bl_pr) flips must never wind the period, whatever the
      // row says about bl_snap_hold_freq.
      final flagOn = BarCadence()
        ..steadyGain = true
        ..snapHoldFreq = true;
      final phaseOnly = BarCadence()..steadyGain = true;
      final a = snapLoop(flagOn);
      final b = snapLoop(phaseOnly, phaseOnly: true);
      expect(phaseOnly.snapHoldFreq, isFalse);
      expect(b.fires, a.fires, reason: 'same rule, two ways to ask for it');
      expect(worstAfter(b.fires, b.backMs), lessThan(40));
    });

    test('a phaseOnly request does not outlive its observation', () {
      // Phase source on a true 120 BPM grid; two +100 ms steps, the first
      // with a phase-only snap, the second with a plain one. Only the plain
      // one may move the integral.
      final c = BarCadence();
      const bMs = 500.0;
      var offset = 0.0;
      void run(double from, double to) {
        for (var t = from; t < to; t += 16.0) {
          var ph = ((t - offset) / bMs) % 1.0;
          if (ph < 0) ph += 1.0;
          c.onFrame(nowMs: t, phase: ph, bpm: 120, leadMs: lead);
        }
      }

      run(0, 20000);
      final adj0 = c.periodAdjMs;
      c.snapNextObservation(phaseOnly: true);
      offset = 100;
      run(20000, 24000);
      final adj1 = c.periodAdjMs;
      c.snapNextObservation();
      offset = 200;
      run(24000, 28000);
      final adj2 = c.periodAdjMs;
      expect((adj1 - adj0).abs(), lessThan(0.05), reason: '$adj0 -> $adj1');
      expect((adj2 - adj1).abs(), greaterThan(0.3), reason: '$adj1 -> $adj2');
    });

    test('the integral still learns the period from normal observations', () {
      // No snaps at all: the +1 % error must still be absorbed, the same
      // way with the flag on as off (bit-identical).
      final off = BarCadence()..steadyGain = true;
      final on = BarCadence()
        ..steadyGain = true
        ..snapHoldFreq = true;
      final a = snapLoop(off, snaps: false);
      final b = snapLoop(on, snaps: false);
      expect(b.fires, a.fires);
      // Long after the unsnapped +200 ms step the period error is carried by
      // the integral: an uncarried +1 % would sit ~115 ms off (slip 4.6 ms
      // per beat / steady gain 0.04); 16 ms frames quantise by up to ±8.
      expect(worstAfter(b.fires, b.backMs, from: 150, to: 180), lessThan(25));
    });

    test('snap at steady weight 0: regression guard, both ways settle the same', () {
      // Without the steady gain the old update on a snap is only
      // freqGain · e (r = 1), so skipping it changes little.
      final off = BarCadence();
      final on = BarCadence()..snapHoldFreq = true;
      final a = snapLoop(off);
      final b = snapLoop(on);
      expect(off.steadyWeight, 0.0);
      final wa = worstAfter(a.fires, a.backMs);
      final wb = worstAfter(b.fires, b.backMs);
      expect(wa, lessThan(40), reason: 'off $wa ms');
      expect(wb, lessThan(40), reason: 'on $wb ms');
      expect((wa - wb).abs(), lessThan(15), reason: 'off $wa, on $wb');
    });

    test('flag absent and flag 0: bit-identical outputs', () {
      final absent = BarCadence()..steadyGain = true;
      final zero = BarCadence()
        ..steadyGain = true
        ..applyRemoteConfig({'bl_snap_hold_freq': 0});
      final a = snapLoop(absent);
      final b = snapLoop(zero);
      expect(b.fires, a.fires);
      expect(
        zero.flywheelPhase(160000, lead),
        absent.flywheelPhase(160000, lead),
      );
    });

    test('remote config: numeric enable at 0.5, NaN and absent ignored', () {
      final c = BarCadence();
      expect(c.snapHoldFreq, isFalse);
      c.applyRemoteConfig({'bl_snap_hold_freq': 0.49});
      expect(c.snapHoldFreq, isFalse);
      c.applyRemoteConfig({'bl_snap_hold_freq': 0.5});
      expect(c.snapHoldFreq, isTrue);
      c.applyRemoteConfig({'bl_snap_hold_freq': double.nan});
      expect(c.snapHoldFreq, isTrue);
      c.applyRemoteConfig(const {});
      expect(c.snapHoldFreq, isTrue);
      c.applyRemoteConfig({'bl_snap_hold_freq': 1e9});
      expect(c.snapHoldFreq, isTrue);
      c.applyRemoteConfig({'bl_snap_hold_freq': -3});
      expect(c.snapHoldFreq, isFalse);
      // A hand-written bool or string is ignored and does not stop the keys
      // after it from being applied.
      c.applyRemoteConfig({'bl_snap_hold_freq': true, 'bl_steady_phase_gain': 0.1});
      expect(c.snapHoldFreq, isFalse);
      expect(c.steadyPhaseGain, 0.1);
      c.applyRemoteConfig({'bl_snap_hold_freq': '1'});
      expect(c.snapHoldFreq, isFalse);
    });
  });

  group('strideWhy (telemetry: which rule chose the stride)', () {
    test('133 BPM steady: every second beat, picked inside the dead band', () {
      // 2b6e9cd5: native bank and bex both at 133-134, stride 2 in 95 % of
      // windows. The tempo was right; the dead band's first pick was the rule.
      final c = BarCadence();
      _run(c, bpm: 133, seconds: 20);
      expect(c.stride, 2);
      expect(c.strideWhy, 'band');
      final fresh = BarCadence();
      var first = '';
      var t = 0.0;
      while (fresh.stride == 0 && t < 5000) {
        fresh.onFrame(nowMs: t, phase: (t / (60000 / 133)) % 1.0, bpm: 133,
            leadMs: 0, beatInBar: 0);
        first = fresh.strideWhy;
        t += 10;
      }
      expect(first, 'band0', reason: 'the stride-2 choice at 133 is the pick');
    });

    test('slow and fast name their thresholds', () {
      final slow = BarCadence();
      _run(slow, bpm: 100, seconds: 10);
      expect(slow.strideWhy, 'slow');
      final fast = BarCadence();
      _run(fast, bpm: 150, seconds: 10);
      expect(fast.strideWhy, 'fast');
    });

    test('very slow BPM uses stride 2 when verySlowBpm is configured', () {
      final c = BarCadence()
        ..applyRemoteConfig({'bl_very_slow_bpm': 85.0});
      _run(c, bpm: 70, seconds: 10);
      expect(c.stride, 2);
      expect(c.strideWhy, 'veryslow');

      final withCap = BarCadence()
        ..applyRemoteConfig({'bl_stride_cap': 1.0, 'bl_very_slow_bpm': 85.0});
      _run(withCap, bpm: 70, seconds: 10);
      expect(withCap.stride, 2);
      expect(withCap.strideWhy, 'veryslow');
    });

    test('an override names itself; per-song names itself', () {
      final c = BarCadence()
        ..sectionStride = true
        ..strideOverride = 8;
      _run(c, bpm: 120, seconds: 10);
      expect(c.strideWhy, 'ovr');
      final s = BarCadence()..stridePerSong = true;
      _run(s, bpm: 120, seconds: 10);
      expect(s.strideWhy, 'song');
    });

    test('reporting the reason changes no swap', () {
      final a = _run(BarCadence(), bpm: 133, seconds: 30);
      final b = BarCadence();
      final swaps = _run(b, bpm: 133, seconds: 30);
      expect(swaps, a);
      expect(b.lastObservedMs, greaterThan(0));
      b.reset();
      expect(b.strideWhy, '');
      expect(b.lastObservedMs, -1);
    });
  });

  group('bl_stride_cap (every beat up to the cap)', () {
    BarCadence capped() => BarCadence()
      ..applyRemoteConfig({'bl_stride_cap': 1, 'bl_stride_cap_bpm': 178});

    test('133 BPM: every beat, no band0 — the 2b6e9cd5 case', () {
      final c = capped();
      final gaps = _gapsInBeats(_run(c, bpm: 133, seconds: 30), 133);
      expect(c.stride, 1);
      expect(c.strideWhy, 'cap1');
      for (final g in gaps.skip(2)) {
        expect(g, closeTo(1.0, 0.05));
      }
    });

    test('150 and 175 BPM every beat; 185 every second beat', () {
      for (final bpm in [150.0, 175.0]) {
        final c = capped();
        _run(c, bpm: bpm, seconds: 20);
        expect(c.stride, 1, reason: '$bpm');
      }
      final c = capped();
      _run(c, bpm: 185, seconds: 20);
      expect(c.stride, 2);
      expect(c.strideWhy, 'cap2');
    });

    test('at 170 BPM no gap reaches the 334 ms safety floor, 10–23 ms frames', () {
      // Measured 2026-09-28 on a clean grid: 0 % of gaps under 334 ms up to
      // 172 BPM for 10 / 20 / 23 ms frames; at 178 BPM 15–35 % are (the
      // flywheel fires on the nearest frame, a 337 ms beat has no margin),
      // and the floor then DROPS those swaps. The cap value is config.
      for (final frame in [10.0, 20.0, 23.0]) {
        final c = capped();
        final sw = <double>[];
        var pos = 0.0;
        var prev = 0.0;
        for (var t = 0.0; t < 60000; t += frame) {
          pos += (t - prev) / (60000 / 170);
          prev = t;
          if (c.onFrame(nowMs: t, phase: pos % 1.0, bpm: 170, leadMs: 80,
              beatInBar: pos.floor() % 4)) {
            sw.add(t);
          }
        }
        expect(c.stride, 1);
        for (var i = 11; i < sw.length; i++) {
          expect(sw[i] - sw[i - 1], greaterThanOrEqualTo(334),
              reason: 'frame $frame ms');
        }
      }
    });

    test('a tempo sitting just under the cap after a fast part does not flap', () {
      // 190 for 20 s (stride 2), then 174 — inside the band: stays 2.
      final c = capped();
      _run(c, bpm: 190, seconds: 20);
      expect(c.stride, 2);
      _run(c, bpm: 174, seconds: 30, startMs: 20000);
      expect(c.stride, 2);
      expect(c.strideWhy, 'capband');
      // Well under the band: back to every beat.
      _run(c, bpm: 160, seconds: 30, startMs: 50000);
      expect(c.stride, 1);
    });

    test('an override still wins over the cap', () {
      final c = capped()
        ..sectionStride = true
        ..strideOverride = 8;
      _run(c, bpm: 120, seconds: 10);
      expect(c.strideWhy, 'ovr');
    });

    test('off by default, default cap 170, and the clamp holds', () {
      final off = BarCadence();
      expect(off.strideCap, isFalse);
      expect(off.capBpm, 170);
      _run(off, bpm: 133, seconds: 20);
      expect(off.stride, 2, reason: 'off = the old band0 behaviour');
      final on = BarCadence()..applyRemoteConfig({'bl_stride_cap': 1});
      _run(on, bpm: 172, seconds: 20);
      expect(on.stride, 2, reason: 'default cap 170: 172 is over it');
      expect((BarCadence()..applyRemoteConfig({'bl_stride_cap_bpm': 999}))
          .capBpm, 220);
      expect((BarCadence()..applyRemoteConfig({'bl_stride_cap_bpm': 50}))
          .capBpm, 100);
    });
  });

  test('overrideCapMs: an override stride halves while its gap at the anchor exceeds the cap', () {
    for (final (bpm, want) in [(120.0, 4), (50.0, 2), (28.0, 1)]) {
      final c = BarCadence()
        ..sectionStride = true
        ..strideOverride = 4
        ..overrideCapMs = 4000;
      _run(c, bpm: bpm);
      expect(c.stride, want, reason: '$bpm BPM');
      final g = _gapsInBeats(_run(c, bpm: bpm), bpm);
      expect(g.every((x) => x * 60000 / bpm <= 4000 + 1), isTrue,
          reason: '$bpm BPM gaps $g');
    }
    final off = BarCadence()
      ..sectionStride = true
      ..strideOverride = 4;
    _run(off, bpm: 50);
    expect(off.stride, 4, reason: 'cap 0 = off: the override stands');
  });

  test('calm: stride 4 at 120 BPM, stride 2 when 4 beats exceed 4.5 s (45 BPM)', () {
    final fast = BarCadence()..calm = true;
    final g1 = _gapsInBeats(_run(fast, bpm: 120), 120);
    expect(fast.stride, 4);
    for (final g in g1.skip(1)) {
      expect(g, closeTo(4.0, 0.05));
    }
    final slow = BarCadence()..calm = true;
    final g2 = _gapsInBeats(_run(slow, bpm: 45, seconds: 60), 45);
    expect(slow.stride, 2);
    for (final g in g2.skip(1)) {
      expect(g, closeTo(2.0, 0.05));
      expect(g * 60 / 45, lessThanOrEqualTo(4.5));
    }
  });

  test('bl_symmetry_guard pushes nextMs on external swap, preventing sub-beat bounce back', () {
    final c = BarCadence();
    c.applyRemoteConfig({'bl_symmetry_guard': 1});
    expect(c.symmetryGuard, isTrue);

    // Run until locked/running at 120 BPM (500ms period)
    for (var t = 0.0; t < 2000.0; t += 20.0) {
      c.onFrame(nowMs: t, phase: (t / 500.0) % 1.0, bpm: 120, leadMs: 0.0);
    }
    expect(c.running, isTrue);

    // External swap arrives at t = 2100 ms (an arbitrary mid-beat instant)
    c.noteExternalSwap(2100.0, bpm: 120);

    // Over the next 400 ms (up to t = 2500 ms, within 0.85 period), no BarCadence edge should fire
    bool edgeFired = false;
    for (var t = 2100.0; t < 2500.0; t += 20.0) {
      if (c.onFrame(nowMs: t, phase: (t / 500.0) % 1.0, bpm: 120, leadMs: 0.0)) {
        edgeFired = true;
      }
    }
    expect(edgeFired, isFalse, reason: 'External swap must be protected against sub-beat bounce back');
  });

  test('bl_symmetry_guard + stridePerSong keeps stride 2 on main beats after external swap', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_symmetry_guard': 1,
        'bl_stride_cap': 1,
        'bl_stride_cap_bpm': 148,
        'bl_stride_per_song': 1,
      });
    const bpm = 175.0;
    const period = 60000.0 / bpm;

    // External swap (blh) anchors Main Beat 0 at t = 0 before BarCadence's first beat
    c.noteExternalSwap(0.0, bpm: bpm);
    final swaps = <double>[];
    for (var t = 0.0; t < 2500.0; t += 10.0) {
      if (c.onFrame(
        nowMs: t,
        phase: (t / period) % 1.0,
        bpm: bpm,
        leadMs: 0.0,
        beatInBar: 0,
      )) {
        swaps.add(t);
      }
    }
    expect(c.stride, 2);
    // Tick 1 (~343 ms, the off-beat) must be skipped; Tick 2 (~686 ms, Main Beat 2) must swap.
    expect(swaps, isNotEmpty);
    expect(swaps.first, greaterThan(period * 1.5),
        reason: 'Must skip the first off-beat tick after external swap and land on Main Beat 2');
  });

  test('bl_symmetry_guard + strideCap transitions 1x <-> 2x octave without phase hitch', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_symmetry_guard': 1,
        'bl_stride_cap': 1,
        'bl_stride_cap_bpm': 155,
        'bl_stride_cap_band': 15,
        'bl_jump_pct': 6.0,
        'bl_jump_beats': 6.0,
        'bl_jump_min_conf': 0.60,
      });
    final swaps = <double>[];
    // 0..4000ms at 89 BPM (stride 1, ~674ms), 4000..8000ms at 178 BPM (stride 2, ~674ms),
    // 8000..12000ms back to 89 BPM (stride 1, ~674ms).
    for (var t = 0.0; t < 12000.0; t += 10.0) {
      final bpm = (t >= 4000.0 && t < 8000.0) ? 178.0 : 89.0;
      final period = 60000.0 / bpm;
      if (c.onFrame(
        nowMs: t,
        phase: (t / period) % 1.0,
        bpm: bpm,
        leadMs: 0.0,
        jumpAllowed: true,
      )) {
        swaps.add(t);
      }
      if (t == 4500.0) {
        expect(c.stride, 2);
      }
    }
    expect(c.stride, 1);
    for (var i = 1; i < swaps.length; i++) {
      final dt = swaps[i] - swaps[i - 1];
      expect(dt, closeTo(674.0, 45.0),
          reason: 'Octave transition must keep ~674ms cadence without 337ms or 1011ms hitch (at i=$i, dt=$dt)');
    }
  });

  test('bl_symmetry_guard reseeds stride 2 -> 1 when tempo drops to 120 BPM below jumpMinConf', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_symmetry_guard': 1,
        'bl_stride_cap': 1,
        'bl_stride_cap_bpm': 155,
        'bl_stride_cap_band': 15,
        'bl_jump_pct': 6.0,
        'bl_jump_beats': 6.0,
        'bl_jump_min_conf': 0.75,
      });
    // Start at 172 BPM (stride 2)
    for (var t = 0.0; t < 3000.0; t += 10.0) {
      c.onFrame(
        nowMs: t,
        phase: (t / (60000.0 / 172.0)) % 1.0,
        bpm: 172.0,
        leadMs: 0.0,
        jumpAllowed: true,
      );
    }
    expect(c.stride, 2);
    // Drop to 120 BPM with jumpAllowed = false (conf < jumpMinConf 0.75)
    for (var t = 3000.0; t < 7000.0; t += 10.0) {
      c.onFrame(
        nowMs: t,
        phase: (t / 500.0) % 1.0,
        bpm: 120.0,
        leadMs: 0.0,
        jumpAllowed: false,
      );
    }
    expect(c.stride, 1,
        reason: 'Must not stay trapped in stride 2 at 120 BPM when conf < jumpMinConf');
  });

  test('bl_symmetry_guard preserves beatInBar bar alignment on restart without external anchor', () {
    final c = BarCadence()
      ..applyRemoteConfig({
        'bl_symmetry_guard': 1,
        'bl_stride_cap': 1,
        'bl_stride_cap_bpm': 148,
      });
    const bpm = 180.0;
    const period = 60000.0 / bpm; // ~333.3 ms

    // First beat arriving is Beat 1 (odd beat).
    // With stride 2, Beat 1 must NOT swap; it must align to even beats (0, 2),
    // so the first swap must occur when Beat 2 arrives at ~666 ms.
    final swaps = <double>[];
    for (var t = 0.0; t < 2000.0; t += 10.0) {
      final beatNum = (t / period).floor();
      final beatInBar = beatNum % 4; // Beat 0 during [0, 333ms), next is Beat 1
      if (c.onFrame(
        nowMs: t,
        phase: (t / period) % 1.0,
        bpm: bpm,
        leadMs: 0.0,
        beatInBar: beatInBar,
      )) {
        swaps.add(t);
      }
    }
    expect(c.stride, 2);
    expect(swaps, isNotEmpty);
    expect(swaps.first, greaterThan(period * 1.5),
        reason: 'Must not swap on off-beat (Beat 1); must align stride 2 to even beats (Beat 2 at ~666ms)');
  });

  group('bl_prefer_stride_2 (Issue 47)', () {
    test('defaults to false and 75 min BPM', () {
      final c = BarCadence();
      expect(c.preferStride2, isFalse);
      expect(c.preferStride2MinBpm, 75.0);
    });

    test('remote config parses numeric flag and clamps min BPM', () {
      final c = BarCadence()
        ..applyRemoteConfig({
          'bl_prefer_stride_2': 1.0,
          'bl_prefer_stride_2_min_bpm': 70.0,
        });
      expect(c.preferStride2, isTrue);
      expect(c.preferStride2MinBpm, 70.0);

      // Clamp testing
      c.applyRemoteConfig({
        'bl_prefer_stride_2': 0,
        'bl_prefer_stride_2_min_bpm': 10.0, // below min 40
      });
      expect(c.preferStride2, isFalse);
      expect(c.preferStride2MinBpm, 40.0);

      c.applyRemoteConfig({
        'bl_prefer_stride_2_min_bpm': 200.0, // above max 120
      });
      expect(c.preferStride2MinBpm, 120.0);
    });

    test('80, 100, 120, 140, 160 BPM all select stride 2 with strideWhy pref2', () {
      for (final bpm in [80.0, 100.0, 120.0, 140.0, 160.0]) {
        final c = BarCadence()..preferStride2 = true;
        final period = 60000.0 / bpm;
        for (var t = 0.0; t < 2000.0; t += 10.0) {
          c.onFrame(
            nowMs: t,
            phase: (t / period) % 1.0,
            bpm: bpm,
            leadMs: 0.0,
          );
        }
        expect(c.stride, 2, reason: 'At $bpm BPM stride must be 2');
        expect(c.strideWhy, 'pref2', reason: 'At $bpm BPM strideWhy must be pref2');
      }
    });

    test('tempo below preferStride2MinBpm returns stride 1 with strideWhy slow', () {
      final c = BarCadence()..preferStride2 = true;
      const bpm = 60.0; // below default 75.0
      const period = 60000.0 / bpm;
      for (var t = 0.0; t < 2500.0; t += 10.0) {
        c.onFrame(
          nowMs: t,
          phase: (t / period) % 1.0,
          bpm: bpm,
          leadMs: 0.0,
        );
      }
      expect(c.stride, 1);
      expect(c.strideWhy, 'slow');
    });

    test('very slow tempo with verySlowBpm configured returns stride 2 with strideWhy veryslow', () {
      final c = BarCadence()
        ..preferStride2 = true
        ..verySlowBpm = 50.0;
      const bpm = 45.0; // below verySlowBpm
      const period = 60000.0 / bpm;
      for (var t = 0.0; t < 3000.0; t += 10.0) {
        c.onFrame(
          nowMs: t,
          phase: (t / period) % 1.0,
          bpm: bpm,
          leadMs: 0.0,
        );
      }
      expect(c.stride, 2);
      expect(c.strideWhy, 'veryslow');
    });

    test('calm mode overrides preferStride2 to stride 4', () {
      final c = BarCadence()
        ..preferStride2 = true
        ..calm = true;
      const bpm = 120.0;
      const period = 60000.0 / bpm;
      for (var t = 0.0; t < 2500.0; t += 10.0) {
        c.onFrame(
          nowMs: t,
          phase: (t / period) % 1.0,
          bpm: bpm,
          leadMs: 0.0,
        );
      }
      expect(c.stride, 4);
      expect(c.strideWhy, 'calm');
    });

    test('strideOverride takes precedence over preferStride2', () {
      final c = BarCadence()
        ..preferStride2 = true
        ..sectionStride = true
        ..strideOverride = 1;
      const bpm = 120.0;
      const period = 60000.0 / bpm;
      for (var t = 0.0; t < 2000.0; t += 10.0) {
        c.onFrame(
          nowMs: t,
          phase: (t / period) % 1.0,
          bpm: bpm,
          leadMs: 0.0,
        );
      }
      expect(c.stride, 1);
      expect(c.strideWhy, 'ovr');
    });

    test('bl_accent_cadence (Issue 47): defaults to false, min contrast 1.35', () {
      final c = BarCadence();
      expect(c.accentCadence, isFalse);
      expect(c.minAccentContrast, closeTo(1.35, 1e-6));
    });

    test('bl_accent_cadence (Issue 47): remote config parses numeric flags and clamps contrast', () {
      final c = BarCadence();
      c.applyRemoteConfig({
        'bl_accent_cadence': 1.0,
        'bl_accent_min_contrast': 1.8,
      });
      expect(c.accentCadence, isTrue);
      expect(c.minAccentContrast, closeTo(1.8, 1e-6));

      // Clamps
      c.applyRemoteConfig({'bl_accent_min_contrast': 0.5});
      expect(c.minAccentContrast, closeTo(1.1, 1e-6));
      c.applyRemoteConfig({'bl_accent_min_contrast': 5.0});
      expect(c.minAccentContrast, closeTo(3.0, 1e-6));
    });

    test('bl_accent_cadence (Issue 47): 3-beat rhythm (2 intermediate beats) selects stride 3 and swaps on beat 0', () {
      final c = BarCadence()..accentCadence = true;
      const bpm = 120.0;
      const period = 500.0; // 500 ms / beat
      final swapsOnBeat = <int>[];

      // Simulate 12 beats of 3/4 waltz (cycle = 3, contrast = 1.75)
      for (var beat = 0; beat < 12; beat++) {
        final phaseInCycle = beat % 3;
        final beatStartTime = beat * period;
        var swapped = false;
        for (var dt = 0.0; dt < period; dt += 10.0) {
          final t = beatStartTime + dt;
          final ph = dt / period;
          if (c.onFrame(
            nowMs: t,
            phase: ph,
            bpm: bpm,
            leadMs: 0.0,
            accentCycle: 3,
            accentPhase: phaseInCycle,
            accentContrast: 1.75,
          )) {
            swapped = true;
          }
        }
        if (swapped) swapsOnBeat.add(beat);
      }

      expect(c.stride, 3);
      expect(c.strideWhy, 'accent3');
      // After initial flywheel seeding, swaps land on beats 3, 6, 9, 12 — exactly 3 beats apart (2 intermediate beats)!
      expect(swapsOnBeat, [3, 6, 9]);
      for (var i = 1; i < swapsOnBeat.length; i++) {
        expect(swapsOnBeat[i] - swapsOnBeat[i - 1], 3,
            reason: 'Every swap must be exactly 3 beats apart (2 intermediate beats)');
      }
    });

    test('bl_accent_cadence (Issue 47): low contrast falls back to tempo rule', () {
      final c = BarCadence()..accentCadence = true;
      const bpm = 100.0; // slow tempo -> stride 1 normally
      const period = 600.0;

      for (var t = 0.0; t < 2500.0; t += 10.0) {
        c.onFrame(
          nowMs: t,
          phase: (t / period) % 1.0,
          bpm: bpm,
          leadMs: 0.0,
          accentCycle: 3,
          accentPhase: ((t / period).floor()) % 3,
          accentContrast: 1.10, // below 1.35 min contrast!
        );
      }

      // Contrast below threshold: does NOT adopt stride 3, falls back to normal tempo rule
      expect(c.stride, 1);
      expect(c.strideWhy, isNot('accent3'));
    });

    test('bl_accent_cadence (Issue 47): calm mode preserves calmStride 4 and never gets hijacked', () {
      final c = BarCadence()
        ..accentCadence = true
        ..calm = true;
      const bpm = 120.0;
      const period = 500.0;

      final swapsOnBeat = <int>[];
      var beatIndex = 0;
      var lastPhase = 0.0;

      for (var t = 0.0; t < 12000.0; t += 10.0) {
        final ph = (t / period) % 1.0;
        if (ph < lastPhase) {
          beatIndex++;
        }
        lastPhase = ph;

        final isSwap = c.onFrame(
          nowMs: t,
          phase: ph,
          bpm: bpm,
          leadMs: 0.0,
          accentCycle: 3,
          accentPhase: beatIndex % 3,
          accentContrast: 1.80,
        );

        if (isSwap && ph < 0.1 && (swapsOnBeat.isEmpty || swapsOnBeat.last != beatIndex)) {
          swapsOnBeat.add(beatIndex);
        }
      }

      // Calm mode must strictly enforce calmStride (4) and never 3!
      expect(c.stride, 4);
      expect(c.strideWhy, 'calm');
      for (var i = 1; i < swapsOnBeat.length; i++) {
        expect(swapsOnBeat[i] - swapsOnBeat[i - 1], 4,
            reason: 'calm mode swaps must strictly stay 4 beats apart');
      }
    });

    test('bl_accent_cadence (Issue 50): jittering accentPhase==0 on guitar strums never fires premature (< stride) swaps', () {
      final c = BarCadence()..accentCadence = true;
      const bpm = 120.0;
      const period = 500.0;

      final swapsOnBeat = <int>[];
      // Simulate guitar strumming where accentPhase flips to 0 on every single beat
      for (var beat = 0; beat < 12; beat++) {
        var swapped = false;
        for (var step = 0; step < 50; step++) {
          final t = beat * period + step * 10.0;
          final ph = (step * 10.0) / period;
          if (c.onFrame(
            nowMs: t,
            phase: ph,
            bpm: bpm,
            leadMs: 0.0,
            accentCycle: 3,
            accentPhase: 0, // Every beat claims to be accentPhase 0!
            accentContrast: 1.80,
          )) {
            swapped = true;
          }
        }
        if (swapped) swapsOnBeat.add(beat);
      }

      for (var i = 1; i < swapsOnBeat.length; i++) {
        expect(swapsOnBeat[i] - swapsOnBeat[i - 1], greaterThanOrEqualTo(3),
            reason: 'accentPhase==0 jitter must never cause <3 beat stutter swaps');
      }
    });

    test('exiting calm mode restores strideOverride instead of dropping to tempoStride=1', () {
      final c = BarCadence()
        ..strideCap = true
        ..sectionStride = true
        ..strideOverride = 2;
      const bpm = 125.0;
      const period = 480.0;

      // Seed at stride 2 via strideOverride (while tempoStride is 1 under strideCap at 125 BPM)
      for (var t = 0.0; t < 4000.0; t += 16.0) {
        c.onFrame(nowMs: t, phase: (t / period) % 1.0, bpm: bpm, leadMs: 0.0);
      }
      expect(c.stride, 2);

      // Enter calm mode -> widens to 4 at bar boundary
      c.calm = true;
      for (var t = 4000.0; t < 8000.0; t += 16.0) {
        c.onFrame(nowMs: t, phase: (t / period) % 1.0, bpm: bpm, leadMs: 0.0);
      }
      expect(c.stride, 4);

      // Exit calm mode -> must restore strideOverride (2), never drop to 1!
      c.calm = false;
      for (var t = 8000.0; t < 9000.0; t += 16.0) {
        c.onFrame(nowMs: t, phase: (t / period) % 1.0, bpm: bpm, leadMs: 0.0);
      }
      expect(c.stride, 2);
    });
  });
}
