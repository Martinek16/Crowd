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
  group('Warm Signal CrowdTokens', () {
    test('light and dark palettes match MS-01/MS-02 Warm Signal values', () {
      expect(CrowdTokens.light.bg, equals(const Color(0xFFEFE9D3)));
      expect(CrowdTokens.light.surface, equals(const Color(0xFFFBF7EC)));
      expect(CrowdTokens.light.optionCard, equals(const Color(0xFFE0D8BE)));
      expect(CrowdTokens.light.heroBg, equals(const Color(0xFF161B1A)));
      expect(CrowdTokens.light.brandTeal, equals(const Color(0xFF0F7C85)));
      expect(CrowdTokens.light.accentStart, equals(const Color(0xFFC4472F)));
      expect(CrowdTokens.light.accentJoin, equals(const Color(0xFF0F7C85)));
      expect(CrowdTokens.light.accentQr, equals(const Color(0xFFC06F1E)));
      expect(CrowdTokens.light.nearbyIdle, equals(const Color(0xFF3B5F62)));
      expect(CrowdTokens.light.statusOk, equals(const Color(0xFF2E8555)));
      expect(CrowdTokens.light.statusWarn, equals(const Color(0xFF9E680A)));
      expect(CrowdTokens.light.statusError, equals(const Color(0xFFB84239)));

      expect(CrowdTokens.dark.bg, equals(const Color(0xFF161513)));
      expect(CrowdTokens.dark.surface, equals(const Color(0xFF211F1C)));
      expect(CrowdTokens.dark.optionCard, equals(const Color(0xFF2B2824)));
      expect(CrowdTokens.dark.heroBg, equals(const Color(0xFF1E2120)));
      expect(CrowdTokens.dark.brandTeal, equals(const Color(0xFF2399A3)));
      expect(CrowdTokens.dark.accentJoin, equals(const Color(0xFF0F7C85)));
      expect(CrowdTokens.dark.statusOk, equals(const Color(0xFF49B075)));
      expect(CrowdTokens.dark.statusWarn, equals(const Color(0xFFE3B341)));
      expect(CrowdTokens.dark.statusError, equals(const Color(0xFFE07A64)));
    });

    test('WCAG contrast holds across both Light and Dark palettes', () {
      for (final t in [CrowdTokens.light, CrowdTokens.dark]) {
        expect(_contrast(t.bg, t.text), greaterThanOrEqualTo(7.0));
        expect(_contrast(t.surface, t.text), greaterThanOrEqualTo(7.0));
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
      }
      expect(
        _contrast(CrowdTokens.dark.bg, CrowdTokens.dark.brandTeal),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('buildCrowdTheme builds real Light and Dark ThemeData from tokens', () {
      final lightTheme = buildCrowdTheme(CrowdTokens.light);
      final darkTheme = buildCrowdTheme(CrowdTokens.dark);

      expect(lightTheme.brightness, equals(Brightness.light));
      expect(lightTheme.scaffoldBackgroundColor, equals(CrowdTokens.light.bg));
      expect(lightTheme.colorScheme.brightness, equals(Brightness.light));
      expect(lightTheme.colorScheme.secondary, equals(CrowdTokens.light.brandTeal));
      expect(lightTheme.extension<CrowdTokens>(), equals(CrowdTokens.light));

      expect(darkTheme.brightness, equals(Brightness.dark));
      expect(darkTheme.scaffoldBackgroundColor, equals(CrowdTokens.dark.bg));
      expect(darkTheme.colorScheme.brightness, equals(Brightness.dark));
      expect(darkTheme.colorScheme.surface, equals(CrowdTokens.dark.surface));
      expect(darkTheme.colorScheme.onSurface, equals(CrowdTokens.dark.text));
      expect(darkTheme.extension<CrowdTokens>(), equals(CrowdTokens.dark));
    });

    test('ban pure black canvas and legacy AI purple slop', () {
      const pureBlack = Color(0xFF000000);
      const banned = [
        pureBlack,
        Color(0xFF8B5CF6),
        Color(0xFFD946EF),
        Color(0xFF7C3AED),
      ];
      for (final t in [CrowdTokens.light, CrowdTokens.dark]) {
        for (final color in [
          t.bg,
          t.surface,
          t.optionCard,
          t.heroBg,
          t.brandTeal,
          t.accentStart,
          t.accentJoin,
          t.accentQr,
        ]) {
          expect(banned, isNot(contains(color)));
        }
      }
    });

    test('legacy option/tile aliases delegate cleanly to optionCard', () {
      for (final t in [CrowdTokens.light, CrowdTokens.dark]) {
        expect(t.optionBeta, equals(t.optionCard));
        expect(t.tileFollow, equals(t.optionCard));
        expect(t.tileWebsite, equals(t.optionCard));
        expect(t.tileAudio, equals(t.optionCard));
        expect(t.tileFeedback, equals(t.optionCard));
        expect(t.tileSettings, equals(t.optionCard));
      }
    });

    test('typography uses Geist for UI/wordmark and JetBrainsMono for code/tags', () {
      expect(CrowdTokens.wordmark.fontFamily, equals('Geist'));
      expect(CrowdTokens.wordmark.fontWeight, equals(FontWeight.w700));
      expect(CrowdTokens.monoFamily, equals('JetBrainsMono'));
      expect(CrowdTokens.monoCode.fontFamily, equals('JetBrainsMono'));
      expect(CrowdTokens.monoTag.fontFamily, equals('JetBrainsMono'));
    });

    test('copyWith and lerp preserve Warm Signal extension contract', () {
      final patchedByStatus = CrowdTokens.light.copyWith(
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

      final patchedByError = CrowdTokens.light.copyWith(
        error: const Color(0xFF555555),
      );
      expect(patchedByError.error, equals(const Color(0xFF555555)));
      expect(patchedByError.statusError, equals(const Color(0xFF555555)));

      final mid = CrowdTokens.light.lerp(CrowdTokens.dark, 0.5);
      expect(
        mid.brandTeal,
        equals(Color.lerp(CrowdTokens.light.brandTeal, CrowdTokens.dark.brandTeal, 0.5)),
      );
      expect(
        mid.statusOk,
        equals(Color.lerp(CrowdTokens.light.statusOk, CrowdTokens.dark.statusOk, 0.5)),
      );
      expect(
        mid.statusWarn,
        equals(Color.lerp(CrowdTokens.light.statusWarn, CrowdTokens.dark.statusWarn, 0.5)),
      );
      expect(
        mid.statusError,
        equals(Color.lerp(CrowdTokens.light.statusError, CrowdTokens.dark.statusError, 0.5)),
      );
    });
  });
}
