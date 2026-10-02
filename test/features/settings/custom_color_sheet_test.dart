import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/features/settings/setup_cards.dart';

/// The custom-colour sheet: the swap on the seam really swaps, and Apply hands
/// back the pair the preview shows.
void main() {
  testWidgets('swap exchanges the two colours, Apply returns them', (
    tester,
  ) async {
    const a = Color(0xFF4C90D9);
    const b = Color(0xFFD9974C);
    (Color, Color)? applied;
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
                color1: a,
                color2: b,
                color3: Colors.white,
                onConfirm: (c1, c2, _) => applied = (c1, c2),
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

    await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    expect(applied, (b, a));
  });
}
