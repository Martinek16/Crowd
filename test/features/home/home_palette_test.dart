import 'dart:math' as math;

import 'package:crowd/common/crowd_color_math.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void _expectReadable(List<Color> pair, {Color? accentOverride}) {
  final p = HomePalette.of(pair, accentOverride: accentOverride);
  final why = pair.map(colorToHex).join(' / ');
  for (final fill in [p.bg, p.surface, p.raised]) {
    expect(
      _contrast(fill, HomePalette.ink),
      greaterThanOrEqualTo(4.5),
      reason: why,
    );
  }
  expect(_contrast(p.near, p.onNear), greaterThanOrEqualTo(4.5), reason: why);
  expect(_contrast(p.start, p.onStart), greaterThanOrEqualTo(4.5), reason: why);
  // APCA-W3 |Lc| >= 60 on Start CTA (issue-142).
  expect(
    CrowdColorMath.apcaContrast(p.onStart, p.start).abs(),
    greaterThanOrEqualTo(60.0),
    reason: 'APCA |Lc| on Start for $why',
  );
  // The wordmark's dot is large text on the ground.
  expect(_contrast(p.start, p.bg), greaterThanOrEqualTo(3), reason: why);
  // The ground stays dark: Home is dark-only.
  expect(p.bg.computeLuminance(), lessThan(0.03), reason: why);
}

void main() {
  test('copy stays readable on every palette the app knows', () {
    for (final pair in paletteColors.values) {
      _expectReadable(pair);
    }
    for (final entry in curatedPaletteSpecs.entries) {
      _expectReadable(
        entry.value.uiTwin,
        accentOverride: entry.value.uiAccentStart,
      );
    }
  });

  test('copy stays readable on any custom pair', () {
    const steps = [0, 128, 255];
    final all = [
      for (final r in steps)
        for (final g in steps)
          for (final b in steps) Color.fromARGB(255, r, g, b),
    ];
    for (final a in all) {
      for (final b in all) {
        _expectReadable([a, b]);
      }
    }
  });

  test('the app tokens built from a palette keep their text readable', () {
    for (final pair in paletteColors.values) {
      final t = HomePalette.of(pair).tokens();
      final why = pair.map(colorToHex).join(' / ');
      for (final fill in [t.bg, t.surface]) {
        for (final ink in [
          t.text,
          t.textMuted,
          t.textSubtle,
          t.accentStart,
          t.accentJoin,
        ]) {
          expect(_contrast(fill, ink), greaterThanOrEqualTo(4.5), reason: why);
        }
      }
      expect(
        _contrast(t.accentStart, t.onAccentStart),
        greaterThanOrEqualTo(4.5),
        reason: why,
      );
    }
  });

  test('each palette gives Home its own ground and accent', () {
    final live = paletteColors.entries.where(
      (e) => !retiredPalettes.contains(e.key) && e.key != ColorPalette.custom,
    );
    final looks = {
      for (final e in live)
        (HomePalette.of(e.value).bg, HomePalette.of(e.value).start),
    };
    expect(looks, hasLength(live.length));
  });

  test('a grey ground stays grey and a single colour is enough', () {
    final p = HomePalette.of(const [Color(0xFFFFFFFF)]);
    expect((p.bg.r - p.bg.b).abs(), lessThan(0.01));
    expect((p.bg.r - p.bg.g).abs(), lessThan(0.01));
  });
}
