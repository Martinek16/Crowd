import 'dart:ui' as ui;

import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'stays static on the selected launch photo with no cycling or zoom',
    (tester) async {
      const ground = Color(0xFF000000);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: const HeroBackground(
              color: ground,
              heroHeight: 300,
              photoIndex: 1,
            ),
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
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final bytes = data!.buffer.asUint8List();
          sum = 0;
          for (var i = 0; i < bytes.length; i += 4) {
            sum += bytes[i] + bytes[i + 1] + bytes[i + 2];
          }
          sum /= bytes.length * 0.75;
        });
        return sum;
      }

      // Past the photo's short fade-in.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      final initial = await brightness();
      await tester.pump(const Duration(seconds: 10));
      final later = await brightness();
      expect(initial, greaterThan(1));
      expect(later, equals(initial));
      expect(find.byType(Transform), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('half way up, the ground covers everything from the card down', (
    tester,
  ) async {
    const ground = Color(0xFF102030);
    const hero = 300.0, offset = 130.0;
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: const HeroBackground(
            color: ground,
            heroHeight: hero,
            progress: 0.5,
            offset: offset,
            child: ColoredBox(color: Colors.white),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      for (final photo in HeroBackground.photos) {
        await precacheImage(photo, key.currentContext!);
      }
    });
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      int red(int x, int y) => data!.getUint8((y * image.width + x) * 4);
      // Still there above the card, gone from its top edge to the screen's end.
      expect(red(400, 20), greaterThan(0x40));
      for (var y = (hero - offset).toInt() + 1; y < image.height; y++) {
        expect(red(400, y), 0x10, reason: 'y=$y');
      }
    });
    await tester.pumpWidget(const SizedBox());
  });
}
