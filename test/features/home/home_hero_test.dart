import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';

void main() {
  testWidgets(
    'the headline shrinks to fit a 360 dp phone, not past its floor',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 328,
              height: 200,
              child: HomeHero(headline: 'One beat.\nEvery light.'),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(find.textContaining('Every light.'));
      expect(text.style!.color, HomePalette.ink);
      expect(text.style!.fontSize, greaterThanOrEqualTo(34));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the backdrop paints and settles when animations are disabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(
          useMaterial3: true,
        ).copyWith(extensions: const [CrowdTokens.dark]),
        home: const MediaQuery(
          data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
          child: HeroBackground(color: Colors.red, heroHeight: 456),
        ),
      ),
    );

    expect(find.byType(HeroBackground), findsOneWidget);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}
