import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';

/// The Home sheet at the top of the scroll, as `home_screen` stacks it once the
/// hand-off is complete — the same column, with `m.expanded`'s heights and the
/// two gaps that are only used up there.
///
/// What is being tested is the promise the expanded sheet makes: only the
/// primary card has grown, and the build stamp lands on the bottom edge with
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
        backgroundColor: CrowdTokens.light.bg,
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            // Everything under the wordmark row: the window the expanded sheet
            // has to fill exactly.
            height: size.height - topInset - CrowdTokens.wordmarkBand,
            width: size.width,
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  CrowdTokens.gutter,
                  CrowdTokens.gutter,
                  CrowdTokens.gutter,
                  CrowdTokens.gestureBottomReserve(navBarInset),
                ),
                child: Column(
                  children: [
                    StartTile(
                      title: 'Start the Show',
                      meta: 'Turn music into color',
                      height: e.start,
                      onTap: () {},
                    ),
                    const SizedBox(height: CrowdTokens.gap),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: NearbyTile(
                            label: 'Shows nearby',
                            meta: 'Tap to choose',
                            found: true,
                            height: e.row,
                            onTap: () {},
                          ),
                        ),
                        const SizedBox(width: CrowdTokens.gap),
                        Expanded(
                          child: QrTile(
                            label: 'Scan QR Code',
                            height: e.row,
                            onTap: () {},
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: e.sectionGap),
                    Row(
                      children: [
                        for (final label in ['Report', 'Audio', 'Privacy'])
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: label == 'Privacy' ? 0 : CrowdTokens.gap,
                              ),
                              child: OptionTile(
                                icon: Icons.shield_outlined,
                                label: label,
                                height: e.option,
                                color: CrowdTokens.light.optionCard,
                                foreground: CrowdTokens.light.text,
                                onTap: () {},
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: CrowdTokens.gap),
                    BetaTile(
                      title: 'Beta',
                      // Placeholders, not the real copy: the widget tester
                      // draws with a fixed-width fallback font in which every
                      // real line wraps, which would measure the font rather
                      // than the layout. What the card does with copy that
                      // does not fit is its own behaviour — it grows, and the
                      // sheet scrolls.
                      info: const [
                        (Icons.bug_report_outlined, 'a'),
                        (Icons.graphic_eq_rounded, 'b'),
                        (Icons.lock_outline_rounded, 'c'),
                      ],
                      color: CrowdTokens.light.heroBg,
                      foreground: Colors.white,
                      minHeight: e.beta,
                      value: true,
                      onChanged: (_) {},
                    ),
                    SizedBox(height: e.versionGap),
                    Text(
                      'Crowd 1.6.7 (87)',
                      textAlign: TextAlign.center,
                      style: CrowdTokens.footnote.copyWith(
                        color: CrowdTokens.light.textMuted,
                      ),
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

  testWidgets('no card grew — the seam took the slack', (tester) async {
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
      closeTo(m.option, 0.5),
    );
    expect(
      _height(tester, find.byType(BetaTile)),
      closeTo(betaCardHeight(1), 0.5),
    );
    expect(_height(tester, find.byType(StartTile)), closeTo(m.start, 0.5));
    // The slack is in the seam instead, which is the one thing on the sheet
    // that is allowed to change size.
    expect(m.expanded.sectionGap, greaterThan(expSectionGap));
  });

  testWidgets('the build stamp lands on the bottom edge', (tester) async {
    tester.view.physicalSize = baseline;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_harness(size: baseline, scale: 1.0));

    final stamp = find.textContaining('Crowd 1.6.7');
    final bottom = tester.getBottomLeft(stamp).dy;
    final window = baseline.height - 47 - CrowdTokens.wordmarkBand;
    // The same optical reserve used under the primary cards, and nothing else:
    // no extra band of empty canvas under the version.
    expect(
      window - bottom,
      closeTo(CrowdTokens.gestureBottomReserve(24), 1.0),
      reason: 'the sheet must be full to its bottom edge',
    );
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
