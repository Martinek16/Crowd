// test/audio/section_level_test.dart
//
// SectionLevel: intensity → colour jump size. Written to break it: steady music
// with level jitter must not flap, a drop must be seen within a bar, a quiet
// part must not be declared on one soft bar, silence must not reset the
// baseline, and nothing may change between bar boundaries.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crowd/audio/section_level.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/common/oklab.dart';
import 'package:crowd/features/visualizer/visualizer_effects.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const double _hop = 23.0;

/// Drives [sl] with a 4/4 grid at [bpm]. [level] gives (rms, bass) at time t.
/// Returns the (time, size) of every closed bar.
List<(double, JumpSize)> _run(
  SectionLevel sl, {
  required double fromMs,
  required double toMs,
  required (double, double) Function(double t) level,
  double bpm = 120,
  bool barLabels = true,
  void Function(double t, bool closed)? onEach,
}) {
  final beatMs = 60000 / bpm;
  final out = <(double, JumpSize)>[];
  for (var t = fromMs; t < toMs; t += _hop) {
    final (rms, bass) = level(t);
    final beat = (t / beatMs).floor();
    final inBeat = t - beat * beatMs;
    final closed = sl.onFrame(
      nowMs: t,
      rawRms: rms,
      bassEnergy: bass,
      onset: inBeat < 60 ? 1.0 : 0.0,
      beatInBar: barLabels ? beat % 4 : -1,
      beatsPerBar: 4,
      bpm: bpm,
    );
    onEach?.call(t, closed);
    if (closed) out.add((t, sl.size));
  }
  return out;
}

int _changes(List<(double, JumpSize)> bars) {
  var n = 0;
  for (var i = 1; i < bars.length; i++) {
    if (bars[i].$2 != bars[i - 1].$2) n++;
  }
  return n;
}

void main() {
  test('steady music with ±20 % level jitter: no size change in 5 min', () {
    final rng = Random(7);
    final sl = SectionLevel();
    final bars = _run(
      sl,
      fromMs: 0,
      toMs: 300000,
      level: (t) {
        final j = 1 + (rng.nextDouble() - 0.5) * 0.4;
        return (0.05 * j, 0.3 * j);
      },
    );
    expect(_changes(bars), 0);
    expect(sl.size, JumpSize.medium);
    expect(sl.intensity, closeTo(0.5, 0.1));
  });

  test('bar-level jitter ±35 % (field-like) stays ≤ 1 change/min', () {
    // field_0926: the fast intensity swings 0.35–0.70 bar to bar in steady
    // music. A step detector on it flapped M→L→M 3×/min.
    final rng = Random(11);
    final perBar = List.generate(
      400,
      (_) => 1 + (rng.nextDouble() - 0.5) * 0.7,
    );
    final sl = SectionLevel();
    final bars = _run(
      sl,
      fromMs: 0,
      toMs: 600000,
      level: (t) {
        final j = perBar[(t ~/ 2000) % perBar.length];
        return (0.05 * j, 0.3 * j);
      },
    );
    expect(_changes(bars), lessThanOrEqualTo(10));
  });

  test(
    'bass returning after a bass-less build-up is a drop on its first bar',
    () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.4));
      // Build-up: level holds (claps), the low end is filtered away.
      _run(sl, fromMs: 60000, toMs: 76000, level: (_) => (0.05, 0.08));
      final bars = _run(
        sl,
        fromMs: 76000,
        toMs: 82000,
        level: (_) => (0.06, 0.45),
      );
      expect(bars[1].$2, JumpSize.large);
      expect(sl.hardCut, isTrue);
    },
  );

  test(
    'slow bar-to-bar breathing (±30 %, 4-bar period) stays ≤ 1 change/min',
    () {
      final sl = SectionLevel();
      final bars = _run(
        sl,
        fromMs: 0,
        toMs: 240000,
        level: (t) {
          final j = 1 + 0.3 * sin(2 * pi * t / 8000);
          return (0.05 * j, 0.3 * j);
        },
      );
      expect(_changes(bars), lessThanOrEqualTo(4));
    },
  );

  test(
    'a drop (×3 level, ×4 bass) goes large with a hard cut within a bar',
    () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.03, 0.15));
      expect(sl.size, JumpSize.medium);
      final bars = _run(
        sl,
        fromMs: 60000,
        toMs: 66000,
        level: (_) => (0.09, 0.6),
      );
      // bars[0] closes on the drop's first frame: it is the last OLD bar.
      expect(
        bars[1].$2,
        JumpSize.large,
        reason: 'the first full bar of the drop must already be large',
      );
      expect(sl.hardCut, isTrue);
    },
  );

  test('a quiet part needs two soft bars and then goes small', () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.06, 0.3));
    final bars = _run(
      sl,
      fromMs: 60000,
      toMs: 76000,
      level: (_) => (0.02, 0.05),
    );
    expect(bars[1].$2, JumpSize.medium, reason: 'one soft bar is not enough');
    expect(sl.size, JumpSize.small);
    expect(sl.hardCut, isFalse, reason: 'going quiet is a crossfade');
  });

  test(
    'one loud bar in a steady song does not flip the size back and forth',
    () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.3));
      // A single fill / hit: one bar ×2.
      final bars = _run(
        sl,
        fromMs: 60000,
        toMs: 90000,
        level: (t) => t < 62000 ? (0.1, 0.6) : (0.05, 0.3),
      );
      expect(
        _changes(bars),
        lessThanOrEqualTo(2),
        reason: 'at most up and back, never oscillating',
      );
      // Down needs the hold (8 bars) — no return inside 16 s.
      final downAt = [
        for (var i = 1; i < bars.length; i++)
          if (bars[i].$2.index < bars[i - 1].$2.index) bars[i].$1,
      ];
      for (final t in downAt) {
        expect(t - 60000, greaterThanOrEqualTo(8 * 2000 - 1));
      }
    },
  );

  test('size only ever changes on a frame that closed a bar', () {
    final sl = SectionLevel();
    var last = sl.size;
    _run(
      sl,
      fromMs: 0,
      toMs: 120000,
      level: (t) {
        final loud = (t ~/ 17000).isOdd;
        return loud ? (0.1, 0.6) : (0.02, 0.05);
      },
      onEach: (t, closed) {
        if (sl.size != last) {
          expect(closed, isTrue, reason: 'changed mid-bar at $t ms');
          last = sl.size;
        }
      },
    );
  });

  test(
    'silence keeps the baseline: same level after a pause is still medium',
    () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.3));
      final barsBefore = sl.bars;
      _run(sl, fromMs: 60000, toMs: 70000, level: (_) => (0.0005, 0.0));
      // +1: the loud bar in progress closes on the first silent frame.
      expect(sl.bars, barsBefore + 1, reason: 'silent bars are not counted');
      final bars = _run(
        sl,
        fromMs: 70000,
        toMs: 80000,
        level: (_) => (0.05, 0.3),
      );
      expect(bars.every((b) => b.$2 == JumpSize.medium), isTrue);
    },
  );

  test('without bar labels bars close on time (~1.5 bars)', () {
    final sl = SectionLevel();
    final bars = _run(
      sl,
      fromMs: 0,
      toMs: 30000,
      level: (_) => (0.05, 0.3),
      barLabels: false,
    );
    expect(bars.length, inInclusiveRange(9, 11));
  });

  test('a build-up gives a positive trend', () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 40000, level: (_) => (0.03, 0.15));
    _run(
      sl,
      fromMs: 40000,
      toMs: 56000,
      level: (t) {
        final g = 1 + (t - 40000) / 8000; // ×3 over 8 bars
        return (0.03 * g, 0.15 * g);
      },
    );
    expect(sl.trend, greaterThan(0.01));
  });

  test('NaN frames are ignored', () {
    final sl = SectionLevel();
    expect(
      sl.onFrame(
        nowMs: 0,
        rawRms: double.nan,
        bassEnergy: 0.3,
        onset: 0,
        beatInBar: 0,
        beatsPerBar: 4,
        bpm: 120,
      ),
      isFalse,
    );
    _run(sl, fromMs: 0, toMs: 20000, level: (_) => (0.05, 0.3));
    expect(sl.intensity.isFinite, isTrue);
  });

  test('reset clears evidence', () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 20000, level: (_) => (0.02, 0.05));
    _run(sl, fromMs: 20000, toMs: 30000, level: (_) => (0.1, 0.6));
    sl.reset();
    expect(sl.size, JumpSize.medium);
    expect(sl.intensity, 0.5);
    expect(sl.bars, 0);
  });

  test('wire byte round-trips; 0 means the host carried nothing', () {
    expect(SectionLevel.fromWire(0), isNull);
    final sl = SectionLevel()..enabled = true;
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.03, 0.15));
    _run(sl, fromMs: 60000, toMs: 64000, level: (_) => (0.09, 0.6));
    final w = SectionLevel.fromWire(sl.toWire())!;
    expect(w.size, JumpSize.large);
    expect(w.hard, isTrue);
    expect(w.enabled, isTrue);
    expect(sl.toWire(), lessThan(16));
  });

  test('remote config: numeric flag, clamped hold', () {
    final sl = SectionLevel();
    sl.applyRemoteConfig({'sl_jump': 0.4, 'sl_hold_bars': 1000});
    expect(sl.enabled, isFalse);
    expect(sl.minHoldBars, 32);
    sl.applyRemoteConfig({'sl_jump': 1, 'sl_hold_bars': -3});
    expect(sl.enabled, isTrue);
    expect(sl.minHoldBars, 2);
    sl.applyRemoteConfig({});
    expect(sl.enabled, isTrue, reason: 'missing key keeps the value');
  });

  group('sl_stride level (stricter than the jump size)', () {
    test('a quiet part needs 4 bars for the stride, 2 for the jump', () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.06, 0.3));
      final seen = <(JumpSize, JumpSize)>[];
      _run(
        sl,
        fromMs: 60000,
        toMs: 90000,
        level: (_) => (0.015, 0.03),
        onEach: (t, closed) {
          if (closed) seen.add((sl.size, sl.strideLevel));
        },
      );
      final jumpAt = seen.indexWhere((s) => s.$1 == JumpSize.small);
      final strideAt = seen.indexWhere((s) => s.$2 == JumpSize.small);
      expect(jumpAt, greaterThanOrEqualTo(0));
      expect(
        strideAt,
        greaterThan(jumpAt),
        reason: 'the stride level must be slower to go quiet',
      );
    });

    test('a drop moves the stride level to large on its first bar', () {
      final sl = SectionLevel();
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.03, 0.15));
      final bars = _run(
        sl,
        fromMs: 60000,
        toMs: 66000,
        level: (_) => (0.09, 0.6),
      );
      expect(bars.length, greaterThan(1));
      expect(sl.strideLevel, JumpSize.large);
    });

    test('breathing ±30 % over 8 bars: ≤ 0.5 stride-level changes/min', () {
      final sl = SectionLevel();
      var last = sl.strideLevel;
      var changes = 0;
      _run(
        sl,
        fromMs: 0,
        toMs: 600000,
        level: (t) {
          final j = 1 + 0.3 * sin(2 * pi * t / 16000);
          return (0.05 * j, 0.3 * j);
        },
        onEach: (_, closed) {
          if (closed && sl.strideLevel != last) {
            changes++;
            last = sl.strideLevel;
          }
        },
      );
      expect(changes / 10, lessThanOrEqualTo(0.5));
    });

    test('sl_stride_l=1: a steady loud song is mostly MEDIUM, not LOUD', () {
      double loudShare(int mode) {
        final rng = Random(21);
        final perBar =
            List.generate(200, (_) => 1 + (rng.nextDouble() - 0.5) * 0.5);
        final sl = SectionLevel()..strideLMode = mode;
        var loud = 0, n = 0;
        _run(sl, fromMs: 0, toMs: 300000, level: (t) {
          final j = perBar[(t ~/ 2000) % perBar.length];
          return (0.06 * j, 0.4 * j);
        }, onEach: (t, closed) {
          if (closed && t > 60000) {
            n++;
            if (sl.strideLevel == JumpSize.large) loud++;
          }
        });
        return loud / n;
      }

      expect(loudShare(1), lessThan(0.25));
      expect(loudShare(1), lessThanOrEqualTo(loudShare(0)));
    });

    test('sl_stride_l=1: a drop is LOUD for 12+ bars, then MEDIUM', () {
      final sl = SectionLevel()..strideLMode = 1;
      _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.03, 0.15));
      final seen = <JumpSize>[];
      _run(sl,
          fromMs: 60000,
          toMs: 150000,
          level: (_) => (0.09, 0.6),
          onEach: (t, closed) {
            if (closed) seen.add(sl.strideLevel);
          });
      final firstL = seen.indexOf(JumpSize.large);
      expect(firstL, lessThanOrEqualTo(1), reason: 'the drop bar itself');
      final lastL = seen.lastIndexOf(JumpSize.large);
      expect(lastL - firstL, greaterThanOrEqualTo(11));
      expect(seen.last, JumpSize.medium,
          reason: 'a new level is the new normal once the drop is over');
    });

    test('strideFor: 1 / tempo rule / 4 with the safety limits', () {
      expect(SectionLevel.strideFor(JumpSize.large, 128, 4), 1);
      expect(
        SectionLevel.strideFor(JumpSize.large, 174, 4),
        2,
        reason: '174 every beat is 2.9 flashes/s — at the 3 Hz floor',
      );
      expect(SectionLevel.strideFor(JumpSize.medium, 128, 4), isNull);
      expect(SectionLevel.strideFor(JumpSize.small, 128, 4), 4);
      expect(
        SectionLevel.strideFor(JumpSize.small, 50, 4),
        2,
        reason: 'a 4-beat gap at 50 BPM is 4.8 s — past the 4.5 s limit',
      );
      expect(SectionLevel.strideFor(JumpSize.small, 128, 3), 2);
      expect(SectionLevel.strideFor(JumpSize.small, 0, 4), isNull);
    });

    test('remote config: sl_stride numeric flag', () {
      final sl = SectionLevel();
      sl.applyRemoteConfig({'sl_stride': 0.4});
      expect(sl.strideEnabled, isFalse);
      sl.applyRemoteConfig({'sl_stride': 1});
      expect(sl.strideEnabled, isTrue);
    });
  });

  group('SwapEffect rendering (sl_jump: two colours only)', () {
    final settings = VisualizerSettings(
      palette: ColorPalette.energy,
      style: EffectStyle.basic,
    );
    Canvas canvas() => Canvas(ui.PictureRecorder());
    const size = Size(10, 10);

    // Every shipping palette, the 2def916a custom pair (orange/blue, the
    // pair that showed yellow/green under the HSV blend) and random pairs.
    final rng = Random(3);
    final pairs = <(Color, Color)>[
      for (final c in paletteColors.values) (c[0], c[1]),
      (const Color(0xFFFF7A00), const Color(0xFF00BFFF)),
      (const Color(0xFFFF0000), const Color(0xFF0000FF)),
      (const Color(0xFF000000), const Color(0xFFFFFFFF)),
      for (var i = 0; i < 40; i++)
        (
          Color(0xFF000000 | rng.nextInt(0xFFFFFF)),
          Color(0xFF000000 | rng.nextInt(0xFFFFFF)),
        ),
    ];

    /// OKLab distance of [c] from the segment A–B.
    double offLine(Oklab p, Oklab a, Oklab b) {
      final d = [b.l - a.l, b.a - a.a, b.b - a.b];
      final v = [p.l - a.l, p.a - a.a, p.b - a.b];
      final dd = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
      final t = dd == 0
          ? 0.0
          : ((v[0] * d[0] + v[1] * d[1] + v[2] * d[2]) / dd).clamp(0.0, 1.0);
      final e = [v[0] - t * d[0], v[1] - t * d[1], v[2] - t * d[2]];
      return sqrt(e[0] * e[0] + e[1] * e[1] + e[2] * e[2]);
    }

    test('soft blends: every frame on the OKLab line A–B, never darker', () {
      for (final (a, b) in pairs) {
        final eff = SwapEffect()..followerMode = true;
        eff.applyHostJump(0x02 | 0x08); // medium, soft, enabled
        final seen = <Color>[];
        eff.drawGate = (c, _) {
          seen.add(c);
          return c;
        };
        var showA = true;
        // Swaps every 5 frames at 16.7 ms: 83 ms < the 150 ms blend, so
        // half the swaps reverse mid-blend.
        for (var f = 0; f < 60; f++) {
          if (f % 5 == 0) {
            showA = !showA;
            eff.applyHostSwap(showA);
          }
          eff.paint(canvas(), size, a, b, settings, 16.7);
        }
        final la = Oklab.fromColor(a), lb = Oklab.fromColor(b);
        final minL = min(la.l, lb.l);
        var blended = 0;
        for (final c in seen) {
          final p = Oklab.fromColor(c);
          expect(
            offLine(p, la, lb),
            lessThan(0.02),
            reason: '$c is off the line $a–$b',
          );
          expect(
            p.l,
            greaterThanOrEqualTo(minL - 0.05),
            reason: '$c is darker than the darker end of $a–$b',
          );
          if (c != a && c != b) blended++;
        }
        if (a != b) expect(blended, greaterThan(0), reason: 'no blend seen');
      }
    });

    test('the old HSV path would have failed: orange→blue midpoint', () {
      // Guard on the test itself: the 2def916a colours through the hue circle
      // at 0.5 are far off the OKLab line.
      const a = Color(0xFFFF7A00), b = Color(0xFF00BFFF);
      final ha = HSVColor.fromColor(a), hb = HSVColor.fromColor(b);
      final hsvMid = HSVColor.fromAHSV(
        1,
        (ha.hue + hb.hue) / 2,
        (ha.saturation + hb.saturation) / 2,
        (ha.value + hb.value) / 2,
      ).toColor();
      expect(
        offLine(
          Oklab.fromColor(hsvMid),
          Oklab.fromColor(a),
          Oklab.fromColor(b),
        ),
        greaterThan(0.05),
      );
      expect(
        offLine(
          Oklab.fromColor(Oklab.lerp(a, b, 0.5)),
          Oklab.fromColor(a),
          Oklab.fromColor(b),
        ),
        lessThan(0.02),
      );
    });

    test('blend ends exactly on the palette colour, within 80–200 ms', () {
      const a = Color(0xFFFF7A00), b = Color(0xFF00BFFF);
      final eff = SwapEffect()..followerMode = true;
      eff.applyHostJump(0x01 | 0x08); // small, soft
      final seen = <Color>[];
      eff.drawGate = (c, _) {
        seen.add(c);
        return c;
      };
      eff.paint(canvas(), size, a, b, settings, 16.7);
      eff.applyHostSwap(false);
      for (var i = 0; i < 15; i++) {
        eff.paint(canvas(), size, a, b, settings, 16.7);
      }
      final firstB = seen.indexOf(b);
      expect(firstB, greaterThan(1), reason: 'blended, not cut');
      expect((firstB - 1) * 16.7, inInclusiveRange(80.0, 200.0 + 16.7));
      expect(seen.last, b);
    });

    test('large jump: hard cut on the first frame', () {
      const a = Color(0xFFFF7A00), b = Color(0xFF00BFFF);
      final eff = SwapEffect()..followerMode = true;
      eff.applyHostJump(0x03 | 0x04 | 0x08);
      Color? got;
      eff.drawGate = (c, _) => got = c;
      eff.paint(canvas(), size, a, b, settings, 16.7);
      eff.applyHostSwap(false);
      eff.paint(canvas(), size, a, b, settings, 16.7);
      expect(got, b);
    });

    test('flag off: exactly the classic A/B fill', () {
      const a = Color(0xFFFF1060), b = Color(0xFF00EAB0);
      final eff = SwapEffect();
      Color? got;
      eff.drawGate = (c, _) => got = c;
      eff.paint(canvas(), size, a, b, settings, 16.7);
      expect(got, a);
      eff.applyHostSwap(false);
      eff.paint(canvas(), size, a, b, settings, 16.7);
      expect(got, b);
    });

    test('an old host (byte 0) leaves the client on its own flag (off)', () {
      final eff = SwapEffect()..followerMode = true;
      eff.applyHostJump(0);
      expect(eff.jumpEnabled, isFalse);
    });

    test('Oklab round-trips sRGB within one 8-bit step', () {
      for (final (a, _) in pairs) {
        final back = Oklab.fromColor(a).toColor();
        expect((back.r - a.r).abs(), lessThan(1.5 / 255));
        expect((back.g - a.g).abs(), lessThan(1.5 / 255));
        expect((back.b - a.b).abs(), lessThan(1.5 / 255));
      }
    });
  });
}
