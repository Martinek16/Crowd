import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';

/// The Home action area as `home_screen` composes it, minus the Riverpod and
/// platform plumbing. The point of the test is the geometry inside the tiles:
/// their heights are fixed, so copy that does not fit at a large text scale is a
/// shipped visual bug. The column itself scrolls, exactly as it does on Home.
Widget _harness({required double scale, required Size size}) {
  final scaler = TextScaler.linear(
    scale,
  ).clamp(maxScaleFactor: CrowdTokens.maxTextScale);
  final m = homeMetrics(
    screen: size,
    topInset: 24,
    navBarInset: 0,
    textGrow: scaler.scale(100) / 100,
  );
  // The scaler has to be applied *inside* `MaterialApp`: it inserts its own
  // `MediaQuery.fromView`, which would shadow a wrapper placed outside and let
  // the text render at scale 1.0 while the tile heights grow.
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: scaler),
      child: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: m.hero,
                child: const HomeHero(headline: 'Light up\nthe crowd.'),
              ),
              Padding(
                padding: const EdgeInsets.all(CrowdTokens.gutter),
                child: Column(
                  children: [
                    StartTile(
                      title: 'Start the Show',
                      meta: 'Turn music into color',
                      height: m.start,
                      onTap: () {},
                    ),
                    const SizedBox(height: homeGap),
                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: NearbyTile(
                            label: 'Shows nearby',
                            meta: 'Tap to choose',
                            found: true,
                            height: m.row,
                            onTap: () {},
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          flex: 3,
                          child: CodeTile(
                            label: 'Enter code',
                            height: m.row,
                            onTap: () {},
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          flex: 2,
                          child: QrTile(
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
                        for (final label in ['Report', 'Audio', 'Privacy'])
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: label == 'Privacy' ? 0 : homeGap,
                              ),
                              child: OptionTile(
                                icon: Icons.shield_outlined,
                                label: label,
                                height: m.option,
                                color: CrowdTokens.light.optionCard,
                                foreground: CrowdTokens.light.text,
                                onTap: () {},
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: homeGap),
                    BetaTile(
                      title: 'Help improve Crowd',
                      info: const [
                        (Icons.bug_report_outlined, 'Phone model and OS'),
                        (
                          Icons.lock_outline_rounded,
                          'Never your audio or name',
                        ),
                        (Icons.toggle_off_outlined, 'Off whenever you like'),
                      ],
                      color: CrowdTokens.light.optionBeta,
                      foreground: CrowdTokens.light.text,
                      value: true,
                      onChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  // The three reference phones: smallest supported, the design baseline, and a
  // tall device.
  const sizes = [Size(360, 640), Size(390, 844), Size(430, 932)];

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

  testWidgets('a disabled tile reports itself disabled to a11y', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CrowdTile(
            color: Colors.black,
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
}
