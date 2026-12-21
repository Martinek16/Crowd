import 'dart:math' as math;

import 'package:crowd/app/app.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('Dark Matte-Glass CrowdTokens (Dark-only)', () {
    test('dark palette matches v2.0 Espresso / Warm Charcoal values', () {
      const t = CrowdTokens.dark;
      expect(t.isDark, isTrue);
      expect(t.bg, equals(const Color(0xFF161513)));
      expect(t.surface, equals(const Color(0xFF211F1C)));
      expect(t.surface1Top, equals(const Color(0xFF262320)));
      expect(t.surface1Bottom, equals(const Color(0xFF1D1B18)));
      expect(t.surface2Top, equals(const Color(0xFF372D2B)));
      expect(t.surface2Bottom, equals(const Color(0xFF302725)));
      expect(t.nearbyActiveTop, equals(const Color(0xFF3A201A)));
      expect(t.nearbyActiveBottom, equals(const Color(0xFF2F1B17)));
      expect(t.accentStart, equals(const Color(0xFFC4472F)));
      expect(t.brandTeal, equals(const Color(0xFF2399A3)));
      expect(t.statusOk, equals(const Color(0xFF49B075)));
      expect(t.statusWarn, equals(const Color(0xFFE3B341)));
      expect(t.statusError, equals(const Color(0xFFE07A64)));
    });

    test('WCAG contrast holds across Dark Matte-Glass surfaces', () {
      const t = CrowdTokens.dark;
      expect(_contrast(t.bg, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.surface, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.surface1Top, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.surface2Top, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.nearbyActiveTop, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.optionCard, t.text), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.bg, t.textMuted), greaterThanOrEqualTo(4.5));
      expect(_contrast(t.surface, t.textMuted), greaterThanOrEqualTo(4.5));
      expect(_contrast(t.heroBg, t.onHero), greaterThanOrEqualTo(7.0));
      expect(_contrast(t.accentStart, t.onAccentStart), greaterThan(3.0));
      expect(_contrast(t.accentJoin, t.onAccentJoin), greaterThan(3.0));
      expect(_contrast(t.accentQr, t.onAccentQr), greaterThan(3.0));
      expect(_contrast(t.nearbyIdle, t.onAccentJoin), greaterThanOrEqualTo(5.5));
      expect(_contrast(t.bg, t.statusError), greaterThan(3.0));
      expect(_contrast(t.surface, t.statusOk), greaterThan(3.0));
      expect(_contrast(t.surface, t.statusWarn), greaterThanOrEqualTo(3.0));
      expect(_contrast(t.optionCard, t.statusWarn), greaterThanOrEqualTo(3.0));
      expect(_contrast(t.bg, t.brandTeal), greaterThanOrEqualTo(4.5));
    });

    test('buildCrowdTheme builds Dark ThemeData from tokens', () {
      final darkTheme = buildCrowdTheme(CrowdTokens.dark);

      expect(darkTheme.brightness, equals(Brightness.dark));
      expect(darkTheme.scaffoldBackgroundColor, equals(CrowdTokens.dark.bg));
      expect(darkTheme.colorScheme.brightness, equals(Brightness.dark));
      expect(darkTheme.colorScheme.surface, equals(CrowdTokens.dark.surface));
      expect(darkTheme.colorScheme.onSurface, equals(CrowdTokens.dark.text));
      expect(darkTheme.extension<CrowdTokens>(), equals(CrowdTokens.dark));
    });

    test('ban pure black, pure white, and legacy AI purple slop', () {
      const banned = [
        Color(0xFF000000),
        Color(0xFFFFFFFF),
        Color(0xFF8B5CF6),
        Color(0xFFD946EF),
        Color(0xFF7C3AED),
      ];
      const t = CrowdTokens.dark;
      for (final color in [
        t.bg,
        t.surface,
        t.surface1Top,
        t.surface1Bottom,
        t.surface2Top,
        t.surface2Bottom,
        t.nearbyActiveTop,
        t.nearbyActiveBottom,
        t.text,
        t.textMuted,
        t.textSubtle,
        t.optionCard,
        t.heroBg,
        t.brandTeal,
        t.accentStart,
        t.accentJoin,
        t.accentQr,
      ]) {
        expect(banned, isNot(contains(color)));
      }
    });

    test('smartBottomPadding matches all 6 device inset classes', () {
      expect(CrowdTokens.smartBottomPadding(0), equals(16.0)); // SE / hidden
      expect(CrowdTokens.smartBottomPadding(24), equals(24.0)); // Android gesture
      expect(CrowdTokens.smartBottomPadding(28), equals(28.0)); // Android gesture
      expect(CrowdTokens.smartBottomPadding(34), equals(24.0)); // iOS Face ID
      expect(CrowdTokens.smartBottomPadding(48), equals(60.0)); // Android 3-btn
    });

    test('legacy option/tile aliases delegate cleanly to optionCard', () {
      const t = CrowdTokens.dark;
      expect(t.optionBeta, equals(t.optionCard));
      expect(t.tileFollow, equals(t.optionCard));
      expect(t.tileWebsite, equals(t.optionCard));
      expect(t.tileAudio, equals(t.optionCard));
      expect(t.tileFeedback, equals(t.optionCard));
      expect(t.tileSettings, equals(t.optionCard));
    });

    test('typography uses Geist for UI/wordmark and JetBrainsMono for code/tags', () {
      expect(CrowdTokens.wordmark.fontFamily, equals('Geist'));
      expect(CrowdTokens.wordmark.fontWeight, equals(FontWeight.w700));
      expect(CrowdTokens.monoFamily, equals('JetBrainsMono'));
      expect(CrowdTokens.monoCode.fontFamily, equals('JetBrainsMono'));
      expect(CrowdTokens.monoTag.fontFamily, equals('JetBrainsMono'));
    });

    test('copyWith and lerp preserve CrowdTokens extension contract', () {
      final patchedByStatus = CrowdTokens.dark.copyWith(
        brandTeal: const Color(0xFF111111),
        statusOk: const Color(0xFF222222),
        statusWarn: const Color(0xFF333333),
        statusError: const Color(0xFF444444),
      );
      expect(patchedByStatus.brandTeal, equals(const Color(0xFF111111)));
      expect(patchedByStatus.statusOk, equals(const Color(0xFF222222)));
      expect(patchedByStatus.statusWarn, equals(const Color(0xFF333333)));
      expect(patchedByStatus.statusError, equals(const Color(0xFF444444)));
      expect(patchedByStatus.error, equals(const Color(0xFF444444)));

      final patchedByError = CrowdTokens.dark.copyWith(
        error: const Color(0xFF555555),
      );
      expect(patchedByError.error, equals(const Color(0xFF555555)));
      expect(patchedByError.statusError, equals(const Color(0xFF555555)));

      final mid = CrowdTokens.dark.lerp(patchedByStatus, 0.5);
      expect(
        mid.brandTeal,
        equals(Color.lerp(CrowdTokens.dark.brandTeal, patchedByStatus.brandTeal, 0.5)),
      );
      expect(
        mid.statusOk,
        equals(Color.lerp(CrowdTokens.dark.statusOk, patchedByStatus.statusOk, 0.5)),
      );
    });
  });
}
