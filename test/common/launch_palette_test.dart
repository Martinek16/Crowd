import 'dart:math' as math;

import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'every launch picks a curated palette different from the stored one',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final rnd = math.Random(7);
      var last = AppStateNotifier.loadShowSettings(prefs).palette;
      final seen = <ColorPalette>{};
      for (var i = 0; i < 60; i++) {
        final next = AppStateNotifier.shuffleLaunchPalette(prefs, random: rnd);
        expect(next, isNot(last));
        expect(curatedPaletteSpecs.containsKey(next), isTrue);
        expect(AppStateNotifier.loadShowSettings(prefs).palette, next);
        seen.add(next);
        last = next;
      }
      expect(seen.length, curatedPaletteSpecs.length);
    },
  );

  test('a custom palette is left alone', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    AppStateNotifier(
      prefs,
    ).setCustomColors(const Color(0xFFFF0000), const Color(0xFF0000FF));
    await Future<void>.delayed(Duration.zero);
    final r = AppStateNotifier.shuffleLaunchPalette(prefs);
    expect(r, ColorPalette.custom);
  });

  test('every palette gets a valid photo, blue/red ones their own', () {
    for (final p in ColorPalette.values) {
      for (var launch = 0; launch < 5; launch++) {
        final i = HeroBackground.photoIndexFor(p, launch);
        expect(i, inInclusiveRange(0, HeroBackground.photos.length - 1));
      }
    }
    expect(HeroBackground.photoIndexFor(ColorPalette.opulence, 0), 1);
    expect(HeroBackground.photoIndexFor(ColorPalette.nature, 3), 2);
  });

  testWidgets('warm() puts every Home photo into the image cache', (
    tester,
  ) async {
    PaintingBinding.instance.imageCache.clear();
    await tester.runAsync(HeroBackground.warm);
    for (final photo in HeroBackground.photos) {
      final key = await tester.runAsync(
        () => photo.obtainKey(ImageConfiguration.empty),
      );
      expect(
        PaintingBinding.instance.imageCache.containsKey(key!),
        isTrue,
        reason: 'decoded before the first frame',
      );
    }
  });
}
