import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/features/settings/setup_cards.dart';

/// "Your show" has to hold everything on one screen: the page has a pinned
/// action, and a host who has to scroll to find the switch that shares the show
/// will not find it.
///
/// The column is mirrored here rather than driven through `SetupScreen`, which
/// needs Riverpod, SharedPreferences and three platform channels to build at
/// all — the same trade the Home sheet's test makes. What is measured is the
/// part that can grow: the two picker rows, the section headings, the switch
/// rows and the gaps between them.
/// The show card at its tallest — sharing on: a 48 dp avatar block, the
/// hairline, three _SettingRow minimums, and the card's own padding.
const _showCardHeight = 48.0 + 16.0 + 3 * 48.0 + 2 * 12.0;

Widget _harness({required Size size, required double scale}) {
  final scaler = TextScaler.linear(
    scale,
  ).clamp(maxScaleFactor: CrowdTokens.maxTextScale);
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
    ),
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: scaler),
      child: Scaffold(
        backgroundColor: CrowdTokens.light.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              CrowdTokens.gutter,
              CrowdTokens.s8,
              CrowdTokens.gutter,
              0,
            ),
            child: Column(
              key: const ValueKey('content'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CrowdPageHeader(title: 'Your show'),
                const SizedBox(height: CrowdTokens.s4),
                const SubpageSection('Color palette', rule: false),
                LayoutBuilder(
                  builder: (context, c) {
                    // The page's own arithmetic: four columns at 1.35, two
                    // rows, Custom spanning the last two cells.
                    final side = (c.maxWidth - 3 * CrowdTokens.gap) / 4;
                    final height = side / 1.35;
                    Widget cell({bool wide = false, bool custom = false}) =>
                        SizedBox(
                          width: wide
                              ? 2 * side + CrowdTokens.gap
                              : side,
                          child: PaletteCard(
                            colors: const [
                              Color(0xFF0F95B0),
                              Color(0xFFF26838),
                            ],
                            isSelected: !custom,
                            isCustom: custom,
                            onTap: () {},
                          ),
                        );
                    return Column(
                      children: [
                        SizedBox(
                          height: height,
                          child: Row(
                            children: [
                              for (var i = 0; i < 4; i++) ...[
                                if (i > 0) const SizedBox(width: CrowdTokens.gap),
                                cell(),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: CrowdTokens.gap),
                        SizedBox(
                          height: height,
                          child: Row(
                            children: [
                              cell(),
                              const SizedBox(width: CrowdTokens.gap),
                              cell(),
                              const SizedBox(width: CrowdTokens.gap),
                              cell(wide: true, custom: true),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: CrowdTokens.s16),
                const SubpageSection('Effect style', rule: false),
                LayoutBuilder(
                  builder: (context, c) {
                    final side =
                        (c.maxWidth - 3 * CrowdTokens.gap) /
                        EffectStyle.values.length;
                    return SizedBox(
                      height: side + 18 + CrowdTokens.s4,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final style in EffectStyle.values) ...[
                            if (style != EffectStyle.values.first)
                              const SizedBox(width: CrowdTokens.gap),
                            Expanded(
                              child: EffectCard(
                                effectStyle: style,
                                isSelected: style == EffectStyle.basic,
                                colors: const [
                                  Color(0xFF0F95B0),
                                  Color(0xFFF26838),
                                ],
                                onTap: () {},
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: CrowdTokens.s16),
                const SubpageSection('Guests', rule: false),
                // The show card, sharing on: the name block, the hairline and
                // three setting rows — join, visible nearby, network.
                const SizedBox(height: _showCardHeight),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  // The promise is "no scrolling on a 360x780 phone and up" — the owner's
  // SM-G780G and everything taller. A 360x640 phone is 8 dp short of holding
  // the palette grid the owner asked for on 2026-09-28, and there the page
  // scrolls: the grid was the trade, and the page is a scroll view anyway.
  const sizes = [Size(360, 780), Size(412, 915), Size(430, 932)];

  for (final size in sizes) {
    testWidgets('the page fits ${size.width}x${size.height} without scrolling', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_harness(size: size, scale: 1.0));
      await tester.pump();

      final content = tester.getSize(find.byKey(const ValueKey('content')));
      // Everything under the content: the pinned 52 dp action, its gap, and a
      // system inset generous enough for a three-button bar.
      const bottomBar = 52 + CrowdTokens.s16 + CrowdTokens.s4;
      const inset = 48.0;
      expect(
        content.height + bottomBar + inset,
        lessThanOrEqualTo(size.height),
        reason:
            'the sharing switch must be reachable without a scroll — '
            'content is ${content.height.toStringAsFixed(1)} dp',
      );
      expect(tester.takeException(), isNull);
    });
  }

  // The pinned bar hangs in a `Positioned(left, right, bottom)` inside a
  // Stack: bounded width, unbounded height. The invite tile's reveal is a
  // clipped OverflowBox, and an OverflowBox takes the biggest size it is
  // allowed — so without a stated height the bar sized itself to infinity and
  // the Start button stopped rendering. This mirrors that slot.
  testWidgets('the pinned bar survives an unbounded height slot', (
    tester,
  ) async {
    const barHeight = 52.0;
    const slot = 72.0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: CrowdTokens.s16,
                right: CrowdTokens.s16,
                bottom: CrowdTokens.s4,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: 1),
                  duration: CrowdTokens.medium,
                  builder: (context, v, child) => SizedBox(
                    height: barHeight,
                    child: Row(
                      children: [
                        SizedBox(
                          width: slot * v,
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.centerLeft,
                              minWidth: slot,
                              maxWidth: slot,
                              minHeight: barHeight,
                              maxHeight: barHeight,
                              child: child,
                            ),
                          ),
                        ),
                        const Expanded(child: SizedBox(height: barHeight)),
                      ],
                    ),
                  ),
                  child: const SizedBox(height: barHeight, width: slot),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
