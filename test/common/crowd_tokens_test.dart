import 'dart:math' as math;

import 'package:crowd/app/app.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/common/oklch.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Largest per-channel difference, in 0..255 steps.
int _diff(Color a, Color b) => [
  (a.r - b.r).abs(),
  (a.g - b.g).abs(),
  (a.b - b.b).abs(),
].map((d) => (d * 255).round()).reduce(math.max);

CrowdTokens _regenerate(CrowdTokens t) => CrowdTokens.generate(
  hue: t.hue,
  stageAccent: t.stageAccent,
  uiAccent: t.uiAccent,
  pressedAccent: t.pressedAccent,
  nearbyActiveTop: t.nearbyActiveTop,
  nearbyActiveBottom: t.nearbyActiveBottom,
);

void main() {
  group('Design System v1.0 tonal themes', () {
    test('five presets, terracotta is the default', () {
      expect(CrowdTokens.themes, hasLength(5));
      expect(CrowdTokens.dark, same(CrowdTokens.terracotta));
      expect(
        CrowdTokens.themes.map((t) => t.hue),
        orderedEquals([34.0, 266.0, 152.0, 74.0, 14.0]),
      );
    });

    test('spec table values (terracotta row) are pinned', () {
      const t = CrowdTokens.terracotta;
      expect(t.surface0, const Color(0xFF140F0E));
      expect(t.surface1, const Color(0xFF231C1A));
      expect(t.surface2, const Color(0xFF322927));
      expect(t.text1, const Color(0xFFEBE5E3));
      expect(t.text2, const Color(0xFFBBB2B0));
      expect(t.text3, const Color(0xFF807876));
      expect(t.stageAccent, const Color(0xFFE4583A));
      expect(t.uiAccent, const Color(0xFFC34E35));
      expect(t.pressedAccent, const Color(0xFFB2452D));
    });

    test('OKLCH generator reproduces every preset within one step', () {
      for (final t in CrowdTokens.themes) {
        final g = _regenerate(t);
        final pairs = {
          'S0': (t.surface0, g.surface0),
          'S1': (t.surface1, g.surface1),
          'S2': (t.surface2, g.surface2),
          'S1 top': (t.surface1Top, g.surface1Top),
          'S1 bottom': (t.surface1Bottom, g.surface1Bottom),
          'S2 top': (t.surface2Top, g.surface2Top),
          'S2 bottom': (t.surface2Bottom, g.surface2Bottom),
          'T1': (t.text1, g.text1),
          'T2': (t.text2, g.text2),
          'T3': (t.text3, g.text3),
          'on-accent': (t.onAccent, g.onAccent),
        };
        pairs.forEach((name, p) {
          expect(
            _diff(p.$1, p.$2),
            lessThanOrEqualTo(1),
            reason: 'hue ${t.hue} $name: ${p.$1} vs ${p.$2}',
          );
        });
      }
    });

    test('gradients are lit from above: top lighter than bottom', () {
      for (final t in CrowdTokens.themes) {
        expect(
          t.surface1Top.computeLuminance(),
          greaterThan(t.surface1Bottom.computeLuminance()),
        );
        expect(
          t.surface2Top.computeLuminance(),
          greaterThan(t.surface2Bottom.computeLuminance()),
        );
        expect(
          t.surface2.computeLuminance(),
          greaterThan(t.surface1.computeLuminance()),
        );
        expect(
          t.surface1.computeLuminance(),
          greaterThan(t.surface0.computeLuminance()),
        );
      }
    });

    test('APCA polarity: only amber takes dark text on its accent', () {
      for (final t in CrowdTokens.themes) {
        final dark = Oklch.fromColor(t.uiAccent).l >= 0.665;
        expect(t.onAccent, dark ? t.surface0 : t.text1, reason: '${t.hue}');
      }
      expect(CrowdTokens.amber.onAccent, CrowdTokens.amber.surface0);
    });

    test('contrast holds in every theme', () {
      for (final t in CrowdTokens.themes) {
        for (final s in [t.surface0, t.surface1, t.surface2]) {
          expect(_contrast(s, t.text1), greaterThanOrEqualTo(10.0));
        }
        expect(_contrast(t.surface1, t.text2), greaterThanOrEqualTo(6.5));
        expect(_contrast(t.surface0, t.text2), greaterThanOrEqualTo(7.0));
        expect(_contrast(t.surface0, t.text3), greaterThanOrEqualTo(4.0));
        // Primary CTA titles are 20 pt semibold: the large-text bar.
        expect(_contrast(t.uiAccent, t.onAccent), greaterThanOrEqualTo(3.0));
        expect(_contrast(t.surface0, t.statusError), greaterThan(3.0));
        expect(_contrast(t.surface1, t.statusOk), greaterThan(3.0));
        expect(_contrast(t.surface1, t.statusWarn), greaterThanOrEqualTo(3.0));
      }
    });

    test('no pure black or white, no purple slop, no card borders', () {
      const banned = [
        Color(0xFF000000),
        Color(0xFFFFFFFF),
        Color(0xFF8B5CF6),
        Color(0xFFD946EF),
        Color(0xFF7C3AED),
      ];
      for (final t in CrowdTokens.themes) {
        for (final c in [
          t.surface0,
          t.surface1,
          t.surface2,
          t.text1,
          t.text2,
          t.text3,
          t.stageAccent,
          t.uiAccent,
          t.onAccent,
        ]) {
          expect(banned, isNot(contains(c)));
        }
        expect(t.hairline.a, 0, reason: 'borders are banned (§0)');
        expect(t.divider, t.text1.withValues(alpha: 0.08));
        expect(t.isDark, isTrue);
      }
    });

    test('role names map onto the v1.0 levels', () {
      for (final t in CrowdTokens.themes) {
        expect(t.bg, t.surface0);
        expect(t.heroBg, t.surface0);
        expect(t.text, t.text1);
        expect(t.textMuted, t.text2);
        expect(t.accentStart, t.uiAccent);
        expect(t.onAccentStart, t.onAccent);
        expect(t.accentQr, t.surface2);
        expect(t.onAccentQr, t.text1);
        for (final c in [
          t.optionCard,
          t.optionBeta,
          t.tileFollow,
          t.tileWebsite,
          t.tileAudio,
          t.tileFeedback,
          t.tileSettings,
          t.nearbyIdle,
          t.cardFill,
        ]) {
          expect(c, t.surface1);
        }
      }
    });
  });

  group('Living Brand: theme follows the show palette', () {
    CrowdTokens themeFor(ColorPalette p) => CrowdTokens.forColor(
      heroLitColor(paletteColors[p]!, CrowdTokens.dark.surface0),
    );

    test('each preset palette lands on the nearest hue', () {
      expect(themeFor(ColorPalette.nature), same(CrowdTokens.terracotta));
      expect(themeFor(ColorPalette.opulence), same(CrowdTokens.indigo));
      expect(themeFor(ColorPalette.prestige), same(CrowdTokens.amber));
      expect(themeFor(ColorPalette.coral), same(CrowdTokens.terracotta));
      expect(themeFor(ColorPalette.lagoon), same(CrowdTokens.carmine));
      expect(themeFor(ColorPalette.aurora), same(CrowdTokens.sage));
    });

    test('a colour without real hue keeps the default theme', () {
      expect(themeFor(ColorPalette.monochrome), same(CrowdTokens.dark));
      expect(
        CrowdTokens.forColor(const Color(0xFF808080)),
        same(CrowdTokens.dark),
      );
      expect(
        CrowdTokens.forColor(const Color(0xFFFFFFFF)),
        same(CrowdTokens.dark),
      );
    });

    test('hue wraps around 360°', () {
      // A pink near 355° is 19° from carmine (14°), not 339° away.
      final pink = const Oklch(0.7, 0.12, 355).toColor();
      expect(CrowdTokens.forColor(pink), same(CrowdTokens.carmine));
      expect(Oklch.hueDistance(355, 14), closeTo(19, 1e-9));
      expect(Oklch.hueDistance(10, 350), closeTo(20, 1e-9));
    });

    test('OKLCH round trip is stable', () {
      for (final t in CrowdTokens.themes) {
        for (final c in [t.surface1, t.text2, t.uiAccent]) {
          final back = Oklch.fromColor(c).toColor();
          expect(_diff(c, back), lessThanOrEqualTo(1));
        }
      }
    });
  });

  group('smartBottomPadding (§2.2, stable viewPadding inset)', () {
    test('every device row of the spec table', () {
      // iOS home button / hidden Android bar.
      expect(CrowdTokens.smartBottomPadding(0), 16);
      // Android gesture nav: max(22, b + 4).
      expect(CrowdTokens.smartBottomPadding(16), 22);
      expect(CrowdTokens.smartBottomPadding(24), 28);
      expect(CrowdTokens.smartBottomPadding(32), 36);
      // iOS Face ID: max(22, b - 10) -> 24 at 34 pt.
      expect(CrowdTokens.smartBottomPadding(34, isIOS: true), 24);
      expect(CrowdTokens.smartBottomPadding(30, isIOS: true), 22);
      expect(CrowdTokens.smartBottomPadding(0, isIOS: true), 16);
      // Android 3-button: b + 12.
      expect(CrowdTokens.smartBottomPadding(48), 60);
      expect(CrowdTokens.smartBottomPadding(36), 48);
    });

    test('never below 16 and never decreasing as the inset grows', () {
      for (final ios in [false, true]) {
        var last = 0.0;
        for (var b = 0.0; b <= 80; b += 0.5) {
          final p = CrowdTokens.smartBottomPadding(b, isIOS: ios);
          expect(p, greaterThanOrEqualTo(16));
          expect(p, greaterThanOrEqualTo(last), reason: 'ios $ios inset $b');
          // Content always clears the system bar itself.
          expect(p, greaterThanOrEqualTo(ios ? b - 10 : b), reason: '$b');
          last = p;
        }
      }
    });

    test('gestureBottomReserve is the same rule', () {
      for (final b in [0.0, 16.0, 24.0, 34.0, 48.0]) {
        expect(
          CrowdTokens.gestureBottomReserve(b),
          CrowdTokens.smartBottomPadding(b),
        );
      }
    });

    testWidgets('reads viewPadding, not viewInsets (keyboard)', (t) async {
      late double padding;
      await t.pumpWidget(
        Theme(
          data: ThemeData(platform: TargetPlatform.iOS),
          child: MediaQuery(
            data: const MediaQueryData(
              viewPadding: EdgeInsets.only(bottom: 34),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
            child: Builder(
              builder: (context) {
                padding = CrowdTokens.smartBottomPaddingOf(context);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(padding, 24);
    });
  });

  group('theme, type and motion contract', () {
    test('buildCrowdTheme is dark for every preset', () {
      for (final t in CrowdTokens.themes) {
        final theme = buildCrowdTheme(t);
        expect(theme.brightness, Brightness.dark);
        expect(theme.scaffoldBackgroundColor, t.surface0);
        expect(theme.colorScheme.primary, t.uiAccent);
        expect(theme.colorScheme.surface, t.surface1);
        expect(theme.colorScheme.onSurface, t.text1);
        expect(theme.extension<CrowdTokens>(), same(t));
      }
    });

    test('one font family, named once', () {
      for (final s in [
        CrowdTokens.wordmark,
        CrowdTokens.pageTitle,
        CrowdTokens.body,
        CrowdTokens.specWordmark,
        CrowdTokens.specScreenTitle,
        CrowdTokens.specCta,
        CrowdTokens.specBody,
        CrowdTokens.specOverline,
      ]) {
        expect(s.fontFamily, CrowdTokens.fontFamily);
      }
      expect(CrowdTokens.monoCode.fontFamily, CrowdTokens.monoFamily);
    });

    test('spec type scale (§4)', () {
      expect(CrowdTokens.specWordmark.fontSize, 40);
      expect(CrowdTokens.specWordmark.letterSpacing, closeTo(-1.4, 1e-9));
      expect(CrowdTokens.specScreenTitle.fontSize, 28);
      expect(CrowdTokens.specCta.fontSize, 20);
      expect(CrowdTokens.specOverline.fontSize, 11);
      expect(CrowdTokens.specOverline.letterSpacing, closeTo(0.77, 1e-9));
      expect(
        CrowdTokens.specSubtitle.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('squircle radii', () {
      expect(CrowdTokens.rTileLarge, 26);
      expect(CrowdTokens.rTile, 22);
      expect(CrowdTokens.rEffect, 20);
      expect(CrowdTokens.squircle(22), isA<RoundedSuperellipseBorder>());
    });

    test('lerp cross-fades every colour; copyWith patches', () {
      final mid = CrowdTokens.terracotta.lerp(CrowdTokens.indigo, 0.5);
      expect(
        mid.surface1,
        Color.lerp(
          CrowdTokens.terracotta.surface1,
          CrowdTokens.indigo.surface1,
          0.5,
        ),
      );
      expect(
        mid.uiAccent,
        Color.lerp(
          CrowdTokens.terracotta.uiAccent,
          CrowdTokens.indigo.uiAccent,
          0.5,
        ),
      );
      expect(
        CrowdTokens.terracotta.lerp(null, 0.5),
        same(CrowdTokens.terracotta),
      );
      final patched = CrowdTokens.dark.copyWith(
        statusError: const Color(0xFF123456),
      );
      expect(patched.statusError, const Color(0xFF123456));
      expect(patched.error, const Color(0xFF123456));
      expect(patched.surface0, CrowdTokens.dark.surface0);
    });
  });
}
