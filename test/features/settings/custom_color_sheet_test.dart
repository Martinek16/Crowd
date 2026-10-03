import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/features/settings/setup_cards.dart';

/// The custom-colour sheet: Apply hands back the pair the slots show, and an
/// unpicked pair cannot be applied — half a palette is not a palette.
void main() {
  Future<void> open(
    WidgetTester tester, {
    required Color? c1,
    required Color? c2,
    required void Function(Color, Color) onApply,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData.light().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CustomColorPickerSheet.show(
                context,
                color1: c1,
                color2: c2,
                color3: Colors.white,
                onConfirm: (a, b, _) => onApply(a, b),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('a set pair applies as it is shown', (tester) async {
    const a = Color(0xFF4C90D9);
    const b = Color(0xFFD9974C);
    (Color, Color)? applied;
    await open(tester, c1: a, c2: b, onApply: (x, y) => applied = (x, y));

    // Switching the slot being edited changes nothing by itself.
    await tester.tap(find.text('Color 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(applied, (a, b));
  });

  testWidgets('the disc between the tiles swaps the pair', (tester) async {
    const a = Color(0xFF4C90D9);
    const b = Color(0xFFD9974C);
    (Color, Color)? applied;
    await open(tester, c1: a, c2: b, onApply: (x, y) => applied = (x, y));

    await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(applied, (b, a));
  });

  testWidgets('an empty pair shows add marks and cannot be applied', (
    tester,
  ) async {
    var applied = false;
    await open(tester, c1: null, c2: null, onApply: (_, _) => applied = true);

    expect(find.byIcon(Icons.add_rounded), findsNWidgets(2));
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(applied, isFalse);
  });
}
