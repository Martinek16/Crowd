import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';

/// The hero's two moving parts: a headline that has to survive a narrow phone
/// on two lines, and a backdrop that has to stop moving when the system says so.
Widget _hero({
  required Size size,
  bool disableAnimations = false,
  Widget? background,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: size, disableAnimations: disableAnimations),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: size.width,
        height: 360,
        child: HomeHero(
          headline: 'Your phone is the light show.',
          background: background,
        ),
      ),
    ),
  ),
);

double _headlineSize(WidgetTester tester) => tester
    .widget<Text>(find.textContaining('light show'))
    .style!
    .fontSize!;

void main() {
  // Absolute sizes are not asserted: the tester draws with a fixed-width
  // fallback font in which the real headline needs four lines at any size, so
  // a number here would measure the font. What must hold whatever the font is
  // — narrower never gets a larger headline, and the floor holds — does.
  testWidgets('a narrower hero never gets a larger headline', (tester) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_hero(size: const Size(430, 932)));
    final wide = _headlineSize(tester);

    await tester.pumpWidget(_hero(size: const Size(300, 640)));
    final narrow = _headlineSize(tester);

    expect(narrow, lessThanOrEqualTo(wide));
    expect(wide, lessThanOrEqualTo(CrowdTokens.display.fontSize!));
    // The floor: past it the headline takes a third line instead of shrinking.
    expect(narrow, greaterThanOrEqualTo(34));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the backdrop paints and stops when motion is off', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _hero(
        size: const Size(390, 844),
        disableAnimations: true,
        background: const HeroBackground(),
      ),
    );

    expect(find.byType(HeroBackground), findsOneWidget);
    // A running controller would leave the tester with a pending frame; a
    // stopped one settles. This is what `disableAnimations` has to buy.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });
}
