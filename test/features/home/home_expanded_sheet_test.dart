import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/home_icons.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';

final _palette = HomePalette.of(const [Color(0xFF0F95B0), Color(0xFFF26838)]);

/// The Home sheet at the top of the scroll, as `home_screen` stacks it once the
/// hand-off is complete — the same column, with `m.expanded`'s heights and the
/// two gaps that are only used up there.
///
/// What is being tested is the promise the expanded sheet makes: only the
/// primary card has grown, and the lower row lands on the bottom edge with
/// nothing under it. The column is duplicated here rather than driven through
/// `HomeScreen`, which needs Riverpod, Supabase and three platform channels to
/// build at all; `home_metrics_test` guards the arithmetic behind it.
Widget _harness({
  required Size size,
  required double scale,
  double topInset = 47,
  double navBarInset = 24,
}) {
  final scaler = TextScaler.linear(
    scale,
  ).clamp(maxScaleFactor: CrowdTokens.maxTextScale);
  final m = homeMetrics(
    screen: size,
    topInset: topInset,
    navBarInset: navBarInset,
    textGrow: scaler.scale(100) / 100,
  );
  final e = m.expanded;
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: scaler),
      child: Scaffold(
        backgroundColor: CrowdTokens.dark.bg,
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            // Everything under the wordmark row: the window the expanded sheet
            // has to fill exactly.
            height:
                size.height -
                topInset -
                homeWordmarkBand(scaler.scale(100) / 100),
            width: size.width,
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  homeSidePad,
                  e.topGap,
                  homeSidePad,
                  e.bottomReserve,
                ),
                child: Column(
                  children: [
                    StartTile(
                      palette: _palette,
                      title: 'Start the Show',
                      meta: 'Turn music into color',
                      height: e.start,
                      onTap: () {},
                    ),
                    const SizedBox(height: homeGap),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: NearbyTile(
                            palette: _palette,
                            label: 'Aurora Glow +2',
                            meta: '3 shows',
                            height: e.row,
                            onTap: () {},
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          child: QrTile(
                            palette: _palette,
                            label: 'Scan QR Code',
                            height: e.row,
                            onTap: () {},
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: e.sectionGap),
                    SizedBox(
                      key: const ValueKey('events'),
                      height: 2 * e.row + homeGap,
                    ),
                    const SizedBox(height: homeGap),
                    Row(
                      children: [
                        for (final label in ['Audio', 'Feedback']) ...[
                          Expanded(
                            child: OptionTile(
                              palette: _palette,
                              icon: HomeToolIconKind.audio,
                              label: label,
                              height: e.option,
                              onTap: () {},
                            ),
                          ),
                          const SizedBox(width: homeGap),
                        ],
                        Expanded(
                          child: OptionTile(
                            key: const ValueKey('last-option'),
                            palette: _palette,
                            icon: HomeToolIconKind.audio,
                            label: 'Settings',
                            height: e.option,
                            onTap: () {},
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

double _height(WidgetTester tester, Finder f) => tester.getSize(f).height;

void main() {
  const baseline = Size(390, 844);
  const sizes = [Size(360, 640), baseline, Size(430, 932)];

  testWidgets('primary and compact controls keep separate units', (
    tester,
  ) async {
    tester.view.physicalSize = baseline;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final m = homeMetrics(
      screen: baseline,
      topInset: 47,
      navBarInset: 24,
      textGrow: 1,
    );
    await tester.pumpWidget(_harness(size: baseline, scale: 1.0));

    // Every card is at the height it has at rest.
    expect(_height(tester, find.byType(NearbyTile)), closeTo(m.row, 0.5));
    expect(_height(tester, find.byType(QrTile)), closeTo(m.row, 0.5));
    expect(
      _height(tester, find.byType(OptionTile).first),
      closeTo(m.expanded.option, 0.5),
    );
    // Square: as tall as it is wide.
    final last = tester.getSize(find.byKey(const ValueKey('last-option')));
    expect(last.height, closeTo(last.width, 0.5));
    expect(
      _height(tester, find.byType(StartTile)),
      closeTo(m.expanded.start, 0.5),
    );
    expect(m.expanded.sectionGap, greaterThanOrEqualTo(expSectionGap));
    expect(
      _height(tester, find.byKey(const ValueKey('events'))),
      closeTo(2 * m.row + homeGap, 0.5),
    );
  });

  testWidgets('the complete grid fits at once', (tester) async {
    tester.view.physicalSize = baseline;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(size: baseline, scale: 1.0));

    final last = find.byKey(const ValueKey('last-option'));
    expect(tester.getBottomLeft(last).dy, lessThan(baseline.height));
    expect(tester.takeException(), isNull);
  });

  for (final size in sizes) {
    for (final scale in [1.0, 1.6, 2.0]) {
      testWidgets('no overflow at ${size.width}x${size.height} @ $scale', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(_harness(size: size, scale: scale));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
