import 'dart:math' as math;

import 'package:crowd/common/crowd_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  for (final (name, t) in [
    ('light', CrowdTokens.light),
    ('dark', CrowdTokens.dark),
  ]) {
    test('$name: every card carries readable copy', () {
      for (final fill in [
        t.tileFollow,
        t.tileWebsite,
        t.tileAudio,
        t.tileFeedback,
        t.tileSettings,
      ]) {
        expect(_contrast(fill, t.text), greaterThanOrEqualTo(4.0));
      }
      // The primary cards' titles are 17-24 pt semibold: the large-text bar.
      expect(_contrast(t.accentStart, t.onAccentStart), greaterThan(3.0));
      expect(_contrast(t.accentJoin, t.onAccentJoin), greaterThan(3.0));
      expect(_contrast(t.nearbyIdle, t.onAccentJoin), greaterThan(3.0));
      // A 40 dp glyph: the 3:1 bar for graphics, not the text bar.
      expect(_contrast(t.accentQr, t.onAccentQr), greaterThan(3.0));
      expect(_contrast(t.bg, t.textMuted), greaterThan(4.5));
      expect(_contrast(t.bg, t.error), greaterThan(3.0));
    });
  }

  test('the palette says which way the system bars go', () {
    expect(CrowdTokens.light.isDark, isFalse);
    expect(CrowdTokens.dark.isDark, isTrue);
  });
}
