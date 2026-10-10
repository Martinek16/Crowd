import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';

/// The hero's two moving parts: a headline that has to survive a narrow phone
/// on two lines, and a backdrop that paints once and never schedules a frame.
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

double _headlineSize(WidgetTester tester) =>
    tester.widget<Text>(find.textContaining('light show')).style!.fontSize!;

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

  testWidgets('the backdrop paints and settles', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _hero(
        size: const Size(390, 844),
        disableAnimations: true,
        background: const HeroBackground(color: Colors.red),
      ),
    );

    expect(find.byType(HeroBackground), findsOneWidget);
    // Home has no decorative motion: a backdrop that animated would leave the
    // tester with a pending frame and this would time out.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shrunk headline keeps the tracking in proportion', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_hero(size: const Size(300, 640)));
    final style = tester.widget<Text>(find.textContaining('light show')).style!;
    const full = CrowdTokens.display;
    expect(style.fontSize, lessThan(full.fontSize!));
    expect(
      style.letterSpacing! / style.fontSize!,
      closeTo(full.letterSpacing! / full.fontSize!, 1e-9),
    );
  });

  test('the phones light in the palette colour that stands off the room', () {
    const room = Color(0xFF1C1B19);
    // Mono: the first colour is the room itself.
    expect(
      heroLitColor(const [Color(0xFF1C1B19), Color(0xFFF2F0EA)], room),
      const Color(0xFFF2F0EA),
    );
    expect(
      heroLitColor(const [Color(0xFF00E5FF), Color(0xFF2E3A8C)], room),
      const Color(0xFF00E5FF),
    );
  });

  testWidgets('only the second line of the slogan takes the accent', (
    tester,
  ) async {
    const accent = Color(0xFFF26838);
    await tester.pumpWidget(
      const MaterialApp(
        home: SizedBox(
          width: 390,
          height: 360,
          child: HomeHero(
            headline: 'One beat.\nEvery light.',
            accent: accent,
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.textContaining('Every light.'));
    final lines = text.textSpan! as TextSpan;
    final [first, second] = lines.children!.cast<TextSpan>();
    expect(first.text, 'One beat.\n');
    expect(first.style, isNull);
    expect(second.text, 'Every light.');
    expect(second.style!.color, accent);
  });
}
