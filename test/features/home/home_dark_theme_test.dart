import 'dart:math' as math;

import 'package:crowd/common/crowd_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('dark-only: every Home surface carries readable copy', () {
    const t = CrowdTokens.dark;
    for (final fill in [
      t.surface1Top,
      t.surface1Bottom,
      t.surface2Top,
      t.surface2Bottom,
      t.nearbyActiveTop,
      t.nearbyActiveBottom,
      t.tileFollow,
      t.tileWebsite,
      t.tileAudio,
      t.tileFeedback,
      t.tileSettings,
    ]) {
      expect(_contrast(fill, t.text), greaterThanOrEqualTo(4.5));
    }
    expect(_contrast(t.accentStart, t.onAccentStart), greaterThan(3.0));
    expect(_contrast(t.accentJoin, t.onAccentJoin), greaterThan(3.0));
    expect(_contrast(t.nearbyIdle, t.onAccentJoin), greaterThan(3.0));
    expect(_contrast(t.accentQr, t.onAccentQr), greaterThan(3.0));
    expect(_contrast(t.bg, t.textMuted), greaterThan(4.5));
    expect(_contrast(t.bg, t.error), greaterThan(3.0));
  });

  test('the palette is strictly dark-only for system bars', () {
    expect(CrowdTokens.dark.isDark, isTrue);
  });
}
