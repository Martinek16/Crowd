import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/settings/setup_cards.dart';

/// Paints the four effect previews at two points in their loop and writes them
/// to `build/`, so the illustrations can be judged without running the app.
///
/// Not an assertion about how they look — the files are there so a human can
/// say. What is asserted is only that every preview paints at all.
void main() {
  testWidgets('write the effect previews for review', (tester) async {
    const colors = [Color(0xFF0F95B0), Color(0xFFF26838)];
    tester.view.physicalSize = const Size(400, 160);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        // The cards read their own labels out of the ARBs, so the delegates
        // are part of the harness, not optional plumbing.
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData.light().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
        ),
        home: Scaffold(
          backgroundColor: CrowdTokens.light.bg,
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('row'),
              child: ColoredBox(
                color: CrowdTokens.light.bg,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    height: 108,
                    width: 360,
                    child: Row(
                      children: [
                        for (final style in EffectStyle.values) ...[
                          if (style != EffectStyle.values.first)
                            const SizedBox(width: CrowdTokens.gap),
                          Expanded(
                            child: EffectCard(
                              effectStyle: style,
                              // Every card selected: the still is what an
                              // unselected card shows, and the loop is what
                              // this file exists to look at.
                              isSelected: true,
                              colors: colors,
                              onTap: () {},
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> shoot(String name) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('row')),
      );
      // Rasterising is real async work the test binding's fake clock never
      // finishes on its own.
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 3);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final out = File('build/effect_$name.png');
        await out.parent.create(recursive: true);
        await out.writeAsBytes(bytes!.buffer.asUint8List());
        // ignore: avoid_print
        print('effect preview: ${out.path}');
      });
    }

    // Just after a beat, and again between two of them.
    await tester.pump(const Duration(milliseconds: 250));
    await shoot('on_beat');
    await tester.pump(const Duration(milliseconds: 900));
    await shoot('between');

    expect(tester.takeException(), isNull);
  });
}
