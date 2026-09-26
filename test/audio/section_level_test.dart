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
    final bars = _run(sl, fromMs: 0, toMs: 300000, level: (t) {
      final j = 1 + (rng.nextDouble() - 0.5) * 0.4;
      return (0.05 * j, 0.3 * j);
    });
    expect(_changes(bars), 0);
    expect(sl.size, JumpSize.medium);
    expect(sl.intensity, closeTo(0.5, 0.1));
  });

  test('bar-level jitter ±35 % (field-like) stays ≤ 1 change/min', () {
    // field_0926: the fast intensity swings 0.35–0.70 bar to bar in steady
    // music. A step detector on it flapped M→L→M 3×/min.
    final rng = Random(11);
    final perBar = List.generate(400, (_) => 1 + (rng.nextDouble() - 0.5) * 0.7);
    final sl = SectionLevel();
    final bars = _run(sl, fromMs: 0, toMs: 600000, level: (t) {
      final j = perBar[(t ~/ 2000) % perBar.length];
      return (0.05 * j, 0.3 * j);
    });
    expect(_changes(bars), lessThanOrEqualTo(10));
  });

  test('bass returning after a bass-less build-up is a drop on its first bar',
      () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.4));
    // Build-up: level holds (claps), the low end is filtered away.
    _run(sl, fromMs: 60000, toMs: 76000, level: (_) => (0.05, 0.08));
    final bars =
        _run(sl, fromMs: 76000, toMs: 82000, level: (_) => (0.06, 0.45));
    expect(bars[1].$2, JumpSize.large);
    expect(sl.hardCut, isTrue);
  });

  test('slow bar-to-bar breathing (±30 %, 4-bar period) stays ≤ 1 change/min',
      () {
    final sl = SectionLevel();
    final bars = _run(sl, fromMs: 0, toMs: 240000, level: (t) {
      final j = 1 + 0.3 * sin(2 * pi * t / 8000);
      return (0.05 * j, 0.3 * j);
    });
    expect(_changes(bars), lessThanOrEqualTo(4));
  });

  test('a drop (×3 level, ×4 bass) goes large with a hard cut within a bar',
      () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.03, 0.15));
    expect(sl.size, JumpSize.medium);
    final bars =
        _run(sl, fromMs: 60000, toMs: 66000, level: (_) => (0.09, 0.6));
    // bars[0] closes on the drop's first frame: it is the last OLD bar.
    expect(bars[1].$2, JumpSize.large,
        reason: 'the first full bar of the drop must already be large');
    expect(sl.hardCut, isTrue);
  });

  test('a quiet part needs two soft bars and then goes small', () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.06, 0.3));
    final bars =
        _run(sl, fromMs: 60000, toMs: 76000, level: (_) => (0.02, 0.05));
    expect(bars[1].$2, JumpSize.medium, reason: 'one soft bar is not enough');
    expect(sl.size, JumpSize.small);
    expect(sl.hardCut, isFalse, reason: 'going quiet is a crossfade');
  });

  test('one loud bar in a steady song does not flip the size back and forth',
      () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.3));
    // A single fill / hit: one bar ×2.
    final bars = _run(sl,
        fromMs: 60000,
        toMs: 90000,
        level: (t) => t < 62000 ? (0.1, 0.6) : (0.05, 0.3));
    expect(_changes(bars), lessThanOrEqualTo(2),
        reason: 'at most up and back, never oscillating');
    // Down needs the hold (8 bars) — no return inside 16 s.
    final downAt = [
      for (var i = 1; i < bars.length; i++)
        if (bars[i].$2.index < bars[i - 1].$2.index) bars[i].$1
    ];
    for (final t in downAt) {
      expect(t - 60000, greaterThanOrEqualTo(8 * 2000 - 1));
    }
  });

  test('size only ever changes on a frame that closed a bar', () {
    final sl = SectionLevel();
    var last = sl.size;
    _run(sl, fromMs: 0, toMs: 120000, level: (t) {
      final loud = (t ~/ 17000).isOdd;
      return loud ? (0.1, 0.6) : (0.02, 0.05);
    }, onEach: (t, closed) {
      if (sl.size != last) {
        expect(closed, isTrue, reason: 'changed mid-bar at $t ms');
        last = sl.size;
      }
    });
  });

  test('silence keeps the baseline: same level after a pause is still medium',
      () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 60000, level: (_) => (0.05, 0.3));
    final barsBefore = sl.bars;
    _run(sl, fromMs: 60000, toMs: 70000, level: (_) => (0.0005, 0.0));
    // +1: the loud bar in progress closes on the first silent frame.
    expect(sl.bars, barsBefore + 1, reason: 'silent bars are not counted');
    final bars =
        _run(sl, fromMs: 70000, toMs: 80000, level: (_) => (0.05, 0.3));
    expect(bars.every((b) => b.$2 == JumpSize.medium), isTrue);
  });

  test('without bar labels bars close on time (~1.5 bars)', () {
    final sl = SectionLevel();
    final bars = _run(sl,
        fromMs: 0, toMs: 30000, level: (_) => (0.05, 0.3), barLabels: false);
    expect(bars.length, inInclusiveRange(9, 11));
  });

  test('a build-up gives a positive trend', () {
    final sl = SectionLevel();
    _run(sl, fromMs: 0, toMs: 40000, level: (_) => (0.03, 0.15));
    _run(sl,
        fromMs: 40000,
        toMs: 56000,
        level: (t) {
          final g = 1 + (t - 40000) / 8000; // ×3 over 8 bars
          return (0.03 * g, 0.15 * g);
        });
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
            bpm: 120),
        isFalse);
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

  group('SwapEffect rendering', () {
    const a = Color(0xFFFF1060);
    const b = Color(0xFF00EAB0);
    final settings =
        VisualizerSettings(palette: ColorPalette.energy, style: EffectStyle.basic);
    Canvas canvas() => Canvas(ui.PictureRecorder());

    test('large is the palette colour, small stays near A, hue short way', () {
      expect(SwapEffect.jumpColour(a, b, true, JumpSize.small), a);
      expect(SwapEffect.jumpColour(a, b, false, JumpSize.large), b);
      final small = HSVColor.fromColor(
          SwapEffect.jumpColour(a, b, false, JumpSize.small));
      final ha = HSVColor.fromColor(a).hue, hb = HSVColor.fromColor(b).hue;
      var d = (hb - ha) % 360;
      if (d > 180) d -= 360;
      final expected = (ha + 0.4 * d) % 360;
      expect(small.hue, closeTo(expected, 1.0));
      // Red→blue across 0°: never through green.
      final m = HSVColor.fromColor(SwapEffect.hsvLerp(
          const Color(0xFFFF0000), const Color(0xFFFF00FF), 0.5));
      expect(m.hue, closeTo(330, 1.0));
    });

    test('flag off: the fill is exactly the classic A/B colour', () {
      final eff = SwapEffect();
      Color? got;
      eff.drawGate = (c, _) => got = c;
      eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      expect(got, a);
      eff.applyHostSwap(false);
      eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      expect(got, b, reason: 'no crossfade, no depth while off');
    });

    test('client follows the host byte: soft medium jump crossfades', () {
      final eff = SwapEffect()..followerMode = true;
      // medium (2) + enabled (0x08), soft.
      eff.applyHostJump(0x02 | 0x08);
      final seen = <Color>[];
      eff.drawGate = (c, _) {
        seen.add(c);
        return c;
      };
      eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      eff.applyHostSwap(false);
      for (var i = 0; i < 20; i++) {
        eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      }
      final target = SwapEffect.jumpColour(a, b, false, JumpSize.medium);
      expect(seen[1], isNot(target), reason: 'first frame is mid-fade');
      expect(seen.last, target, reason: 'fade ends on the jump colour');
    });

    test('client: hard large jump cuts on the first frame', () {
      final eff = SwapEffect()..followerMode = true;
      eff.applyHostJump(0x03 | 0x04 | 0x08);
      Color? got;
      eff.drawGate = (c, _) => got = c;
      eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      eff.applyHostSwap(false);
      eff.paint(canvas(), const Size(10, 10), a, b, settings, 16.7);
      expect(got, b);
    });

    test('an old host (byte 0) leaves the client on its own flag (off)', () {
      final eff = SwapEffect()..followerMode = true;
      eff.applyHostJump(0);
      expect(eff.jumpEnabled, isFalse);
    });
  });
}
