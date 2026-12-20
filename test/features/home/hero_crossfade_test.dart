import 'dart:ui' as ui;

import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a photo cross-fades into the next, not through bare ground', (
    tester,
  ) async {
    const ground = Color(0xFF000000);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: const HeroBackground(color: ground, heroHeight: 300),
        ),
      ),
    );
    await tester.runAsync(() async {
      for (final photo in HeroBackground.photos) {
        await precacheImage(photo, key.currentContext!);
      }
    });

    Future<double> brightness() async {
      late double sum;
      await tester.runAsync(() async {
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final bytes = data!.buffer.asUint8List();
        sum = 0;
        for (var i = 0; i < bytes.length; i += 4) {
          sum += bytes[i] + bytes[i + 1] + bytes[i + 2];
        }
        sum /= bytes.length * 0.75;
      });
      return sum;
    }

    await tester.pump(const Duration(milliseconds: 6600));
    final before = await brightness();
    // The turn is at 6667 ms, the fade runs to 8267 ms.
    await tester.pump(const Duration(milliseconds: 1600));
    final nearlyDone = await brightness();
    await tester.pump(const Duration(milliseconds: 200));
    final after = await brightness();
    expect(before, greaterThan(1));
    // The last hundredths of the fade must already look like the new photo.
    expect(nearlyDone, closeTo(after, after * 0.1));
    await tester.pumpWidget(const SizedBox());
  });
}
