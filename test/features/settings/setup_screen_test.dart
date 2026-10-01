import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/settings/setup_cards.dart';
import 'package:crowd/features/settings/setup_screen.dart';

/// Setup's decisions that do not need a device: the guest ceiling the tier
/// allows, the codes handed to guests, and whether the pickers still fit their
/// fixed heights at the largest text scale the page permits.
void main() {
  test('the guest ceiling is a technical constant, not a setting', () {
    // The stepper is gone (2026-09-28). What is left is the number
    // `GroupRepository` rejects joins above, and the one the easter egg
    // unlocks — which must be higher, or the egg changes nothing.
    expect(hostMaxGuests, 20);
    expect(celebrationMaxGuests, greaterThan(hostMaxGuests));
  });

  group('codes', () {
    test('a join code is six characters a guest can type', () {
      final rnd = Random(7);
      final seen = <String>{};
      for (var i = 0; i < 500; i++) {
        final code = generateJoinCode(rnd);
        expect(code, hasLength(6));
        expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(code), isTrue, reason: code);
        // The pairs a guest reads wrong off a screen are not in the alphabet
        // at all, so no code can contain one.
        for (final banned in ['0', 'O', '1', 'I', 'L']) {
          expect(code.contains(banned), isFalse, reason: code);
        }
        seen.addAll(code.split(''));
      }
      // …and the alphabet the codes actually come from is the one declared.
      expect(seen.difference(joinCodeAlphabet.split('').toSet()), isEmpty);
    });
  });

  group('the palettes the grid offers', () {
    // Mirrors `_SetupScreenState._paletteOrder`, which is private. A palette
    // added there and not here is not a failure; one removed here and still
    // shipped is, which is what the retired-palette test below catches.
    const grid = [
      ColorPalette.nature, // Fire & Ice
      ColorPalette.opulence, // Barça
      ColorPalette.prestige, // Electric
      ColorPalette.tenderness, // Berry
      ColorPalette.coral, // Coral
      ColorPalette.monochrome, // Mono
    ];

    test('every tile is the pair the owner specified, in that order', () {
      expect(paletteColors[ColorPalette.nature], [
        const Color(0xFF0F95B0),
        const Color(0xFFF26838),
      ]);
      expect(paletteColors[ColorPalette.opulence], [
        const Color(0xFF3A5BA8),
        const Color(0xFFA8324F),
      ]);
      expect(paletteColors[ColorPalette.prestige], [
        const Color(0xFF6B4FA8),
        const Color(0xFFF4D864),
      ]);
      expect(paletteColors[ColorPalette.tenderness], [
        const Color(0xFFC04E8A),
        const Color(0xFFA9C44A),
      ]);
      expect(paletteColors[ColorPalette.coral], [
        const Color(0xFF2E3A8C),
        const Color(0xFFF0806A),
      ]);
      expect(paletteColors[ColorPalette.monochrome], [
        const Color(0xFF1C1B19),
        const Color(0xFFF6F4E7),
      ]);
    });

    test('Barça is the reason the card cannot sort by luminance', () {
      // The club's blue is *lighter* than its garnet — by 0.0004, which is
      // noise. A luminance sort therefore drew the garnet on the left, and the
      // owner's rule is blue left. The card draws the table's order instead;
      // this is the pair that proves the two rules are not the same rule.
      final pair = paletteColors[ColorPalette.opulence]!;
      expect(
        pair.first.computeLuminance(),
        greaterThan(pair.last.computeLuminance()),
      );
      expect(
        (pair.first.computeLuminance() - pair.last.computeLuminance()).abs(),
        lessThan(0.01),
      );
    });

    test('every other tile really is darker on the left', () {
      for (final palette in grid) {
        if (palette == ColorPalette.opulence) continue;
        final pair = paletteColors[palette]!;
        expect(
          pair.first.computeLuminance(),
          lessThan(pair.last.computeLuminance()),
          reason: '${palette.name} draws its lighter colour on the left',
        );
      }
    });

    test('retired palettes are off the grid but still in the table', () {
      // The org dashboard still offers them, and the group wire sends the
      // palette as an enum INDEX — dropping one would repaint every guest on
      // an older build.
      for (final retired in [
        ColorPalette.energy,
        ColorPalette.sunset,
        ColorPalette.aurora,
      ]) {
        expect(grid, isNot(contains(retired)));
        expect(paletteColors[retired], isNotNull);
      }
      // Coral was appended, never inserted: every index an older guest
      // already knows still means the palette it meant.
      expect(ColorPalette.values.last, ColorPalette.coral);
      expect(ColorPalette.aurora.index, ColorPalette.coral.index - 1);
    });

    test('a retired palette migrates to Fire & Ice, nothing else moves', () {
      expect(migrateRetiredPalette(ColorPalette.energy), ColorPalette.nature);
      expect(migrateRetiredPalette(ColorPalette.sunset), ColorPalette.nature);
      expect(migrateRetiredPalette(ColorPalette.aurora), ColorPalette.nature);
      for (final p in ColorPalette.values) {
        if (retiredPalettes.contains(p)) continue;
        expect(migrateRetiredPalette(p), p);
      }
      expect(retiredPalettes.intersection(grid.toSet()), isEmpty);
    });
  });

  group('pickers at the largest text scale', () {
    Widget harness(Widget child, double scale) => MaterialApp(
      // The cards read their own labels out of the ARBs, so the delegates are
      // part of the harness, not optional plumbing.
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData.light().copyWith(
        extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          textScaler: TextScaler.linear(
            scale,
          ).clamp(maxScaleFactor: CrowdTokens.maxTextScale),
        ),
        child: Scaffold(body: child),
      ),
    );

    testWidgets('four effect cards hold their row', (tester) async {
      // The row is a fixed 104 dp on the page, so a label that grows past its
      // card is a clipped word in the shipped build, not a layout that scrolls.
      await tester.pumpWidget(
        harness(
          SizedBox(
            height: 104,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final style in EffectStyle.values)
                  Expanded(
                    child: EffectCard(
                      effectStyle: style,
                      isSelected: style == EffectStyle.pulse,
                      colors: const [Color(0xFF3366FF), Color(0xFFFFAA33)],
                      onTap: () {},
                    ),
                  ),
              ],
            ),
          ),
          3.0,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(EffectCard), findsNWidgets(4));
    });

    testWidgets('every effect plays its scene when selected', (tester) async {
      // The selected card draws three phones with the effect clipped into
      // each screen (Flash: from the back). Walk each one through a beat and
      // a half so every branch of the scene painter actually paints.
      for (final style in EffectStyle.values) {
        await tester.pumpWidget(
          harness(
            SizedBox(
              width: 90,
              height: 110,
              child: EffectCard(
                key: ValueKey(style),
                effectStyle: style,
                isSelected: true,
                colors: const [Color(0xFF2E3A8C), Color(0xFFF0806A)],
                onTap: () {},
              ),
            ),
            1.0,
          ),
        );
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 90));
        }
        expect(tester.takeException(), isNull, reason: style.name);
      }
    });

    testWidgets('a palette card marks the selected one', (tester) async {
      await tester.pumpWidget(
        harness(
          SizedBox(
            height: 60,
            width: 90,
            child: PaletteCard(
              colors: const [Color(0xFF111111), Color(0xFFEEEEEE)],
              isSelected: true,
              onTap: () {},
            ),
          ),
          1.0,
        ),
      );
      // The check badge is the only selection signal that survives every
      // palette's own colours.
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    });
  });
}
