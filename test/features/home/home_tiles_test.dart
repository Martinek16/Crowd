import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';
import 'package:crowd/features/home/widgets/home_icons.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';

final _palette = HomePalette.of(const [Color(0xFF0F95B0), Color(0xFFF26838)]);

Widget _harness({
  required double scale,
  required Size size,
  bool compactStart = false,
}) {
  final scaler = TextScaler.linear(
    scale,
  ).clamp(maxScaleFactor: CrowdTokens.maxTextScale);
  final m = homeMetrics(
    screen: size,
    topInset: 24,
    navBarInset: 0,
    textGrow: scaler.scale(100) / 100,
  );
  return MaterialApp(
    theme: ThemeData.dark(
      useMaterial3: true,
    ).copyWith(extensions: const [CrowdTokens.dark]),
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: scaler),
      child: Scaffold(
        backgroundColor: CrowdTokens.dark.bg,
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(homeSidePad),
            child: Column(
              children: [
                const HomeHero(headline: 'One beat.\nEvery light.'),
                const SizedBox(height: CrowdTokens.s16),
                StartTile(
                  palette: _palette,
                  title: 'Start the Show',
                  meta: 'Turn music into color',
                  height: compactStart ? 56.0 : m.start,
                  onTap: () {},
                ),
                const SizedBox(height: homeGap),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: NearbyTile(
                        palette: _palette,
                        label: 'Aurora Glow',
                        meta: '14 joined',
                        height: m.row,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: homeGap),
                    Expanded(
                      flex: 1,
                      child: QrTile(
                        palette: _palette,
                        label: 'Scan QR Code',
                        height: m.row,
                        onTap: () {},
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: homeGap),
                Row(
                  children: [
                    for (final (i, item) in const [
                      (HomeToolIconKind.follow, 'Follow us'),
                      (HomeToolIconKind.website, 'Website'),
                      (HomeToolIconKind.feedback, 'Feedback'),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(width: homeGap),
                      Expanded(
                        child: OptionTile(
                          palette: _palette,
                          icon: item.$1,
                          label: item.$2,
                          height: m.option,
                          onTap: () {},
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: homeGap),
                BetaTile(
                  palette: _palette,
                  title: 'Help improve Crowd',
                  body: 'A short, anonymous report.',
                  points: const ['Better beat detection'],
                  never: '* Never sent: sound.',
                  value: true,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// The carousel starts one photo ahead of the backdrop.
Finder _photo(int i) => find.byWidgetPredicate(
  (w) => w is Image && w.image == HeroBackground.photos[(i + 1) % 3],
);

void main() {
  const sizes = [
    Size(360, 640),
    Size(375, 667),
    Size(393, 852),
    Size(430, 932),
  ];

  for (final size in sizes) {
    for (final scale in [1.0, 1.3, 1.6, 2.0]) {
      testWidgets('no overflow at ${size.width}x${size.height} @ $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(_harness(scale: scale, size: size));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'compact 56 px StartTile bar renders cleanly on SE-class screens',
    (tester) async {
      const size = Size(375, 667);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _harness(scale: 1.0, size: size, compactStart: true),
      );
      expect(find.text('Start the Show'), findsOneWidget);
      // A bar has room for one line.
      expect(find.text('Turn music into color'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a disabled tile reports itself disabled to a11y', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CrowdTile(
            color: Color(0xFF211F1C),
            height: 80,
            semanticLabel: 'Nearby',
            child: SizedBox.shrink(),
          ),
        ),
      ),
    );

    final node = tester.getSemantics(find.bySemanticsLabel('Nearby'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
  });

  testWidgets(
    'events block shows only a photo per slide, turns on swipe and ignores taps',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 237,
              child: HomeEventCarousel(palette: _palette, height: 236),
            ),
          ),
        ),
      );
      expect(find.byType(Text), findsNothing);
      expect(_photo(0), findsOneWidget);
      await tester.tap(find.byType(HomeEventCarousel));
      await tester.pumpAndSettle();
      expect(_photo(0), findsOneWidget);
      for (final next in [1, 2, 0]) {
        await tester.drag(
          find.byType(HomeEventCarousel),
          const Offset(-200, 0),
        );
        await tester.pumpAndSettle();
        expect(_photo(next), findsOneWidget);
      }
      // And on its own.
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(_photo(1), findsOneWidget);
    },
  );

  testWidgets('events block stands still under Reduce motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: HomeEventCarousel(palette: _palette, height: 236),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 20));
    expect(_photo(0), findsOneWidget);
  });

  testWidgets('a long one-word label shrinks instead of breaking mid-word', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 92,
            child: OptionTile(
              palette: _palette,
              icon: HomeToolIconKind.settings,
              label: 'Einstellungen',
              height: 92,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    final label = tester.renderObject<RenderParagraph>(
      find.text('Einstellungen'),
    );
    // One line high, wider than the tile, scaled down to fit it.
    expect(label.size.width, greaterThan(92));
    expect(label.size.height, lessThan(24));
    expect(tester.takeException(), isNull);
  });
}
