import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_avatar.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/device/device_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The avatar has to be the same picture on every phone in the room, and it
/// has to come from a seed that says nothing about the device.
///
/// The last test writes a sheet of samples to `build/avatar_samples.png` so the
/// style can be judged without running the app.
void main() {
  group('seed', () {
    test('a UUID is random, v4-shaped, and not the same twice', () {
      final seen = <String>{};
      for (var i = 0; i < 500; i++) {
        final uuid = DeviceAvatar.newUuid(Random(i));
        expect(
          RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
                  r'a[0-9a-f]{3}-[0-9a-f]{12}$')
              .hasMatch(uuid),
          isTrue,
          reason: uuid,
        );
        seen.add(uuid);
      }
      expect(seen, hasLength(500));
    });

    test('the seed is six hex characters and stable for a UUID', () {
      const uuid = '8f14e45f-ceea-467a-a3ab-1e9f0b4a7c21';
      final seed = DeviceAvatar.seedFrom(uuid);
      expect(seed, hasLength(DeviceAvatar.seedLength));
      expect(RegExp(r'^[0-9a-f]{6}$').hasMatch(seed), isTrue, reason: seed);
      expect(DeviceAvatar.seedFrom(uuid), seed);
    });

    test('different UUIDs spread across the seed space', () {
      // Not a collision proof — a check that the hash is not degenerate. Six
      // hex characters over 2000 draws should collide rarely, not constantly.
      final rnd = Random(3);
      final seeds = {
        for (var i = 0; i < 2000; i++)
          DeviceAvatar.seedFrom(DeviceAvatar.newUuid(rnd)),
      };
      expect(seeds.length, greaterThan(1900));
    });
  });

  group('identicon', () {
    test('the pattern is mirrored and deterministic', () {
      for (final seed in ['a1b2c3', '000000', 'ffffff', '4d2e91']) {
        final pattern = CrowdAvatar.patternFor(seed);
        expect(pattern, hasLength(CrowdAvatar.cells));
        for (final row in pattern) {
          expect(row, hasLength(CrowdAvatar.cells));
          for (var col = 0; col < CrowdAvatar.cells ~/ 2; col++) {
            expect(
              row[col],
              row[CrowdAvatar.cells - 1 - col],
              reason: 'seed $seed is not mirrored',
            );
          }
        }
        expect(CrowdAvatar.patternFor(seed), pattern);
      }
    });

    test('two seeds do not draw the same picture', () {
      final rnd = Random(9);
      final pictures = <String>{};
      for (var i = 0; i < 200; i++) {
        final seed = DeviceAvatar.seedFrom(DeviceAvatar.newUuid(rnd));
        final pattern = CrowdAvatar.patternFor(seed)
            .map((r) => r.map((b) => b ? '1' : '0').join())
            .join();
        pictures.add('${CrowdAvatar.inkFor(seed).toARGB32()}|$pattern');
      }
      // Some repeats are inevitable in a 5×5 mirrored grid; a painter that had
      // collapsed would give a handful of pictures, not most of 200.
      expect(pictures.length, greaterThan(150));
    });

    testWidgets('an empty seed falls back instead of drawing nothing', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CrowdAvatar(seed: null))),
      );
      expect(find.byIcon(Icons.smartphone_rounded), findsOneWidget);
    });
  });

  testWidgets('write a sheet of samples for review', (tester) async {
    // Eight random seeds, painted side by side and saved. Not an assertion
    // about how they look — the file is there so a human can say.
    const columns = 4;
    const rows = 2;
    final rnd = Random(2026);
    final seeds = [
      for (var i = 0; i < columns * rows; i++)
        DeviceAvatar.seedFrom(DeviceAvatar.newUuid(rnd)),
    ];

    // The widget itself is what is captured, so the file shows exactly what
    // ships — container, radius, inks and all.
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
        ),
        home: Scaffold(
          backgroundColor: CrowdTokens.light.surface,
          body: Center(
            child: RepaintBoundary(
              key: const ValueKey('sheet'),
              child: ColoredBox(
                color: CrowdTokens.light.surface,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var r = 0; r < rows; r++)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var c = 0; c < columns; c++)
                              Padding(
                                padding: const EdgeInsets.all(8),
                                child: CrowdAvatar(
                                  seed: seeds[r * columns + c],
                                  size: 72,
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
    await tester.pump();

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('sheet')),
    );
    // Rasterising and encoding are real async work, which the test binding's
    // fake clock never lets finish — `runAsync` is the only way they complete
    // instead of hanging until the suite times out.
    final out = File('build/avatar_samples.png');
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      await out.parent.create(recursive: true);
      await out.writeAsBytes(bytes!.buffer.asUint8List());
    });
    // ignore: avoid_print
    print('avatar samples: ${out.path} — seeds ${seeds.join(', ')}');
    expect(out.existsSync(), isTrue);
  });

  group('the icon the host picks', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      DeviceAvatar.resetForTest();
    });

    test('a rolled icon is a seed, and a different one each time', () {
      final rolled = {for (var i = 0; i < 20; i++) DeviceAvatar.randomSeed()};
      // Twenty rolls, twenty pictures: a host tapping the avatar must see it
      // change, not land on the same one every other tap.
      expect(rolled.length, greaterThan(15));
      for (final seed in rolled) {
        expect(seed, hasLength(DeviceAvatar.seedLength));
        expect(RegExp(r'^[0-9a-f]+$').hasMatch(seed), isTrue, reason: seed);
      }
    });

    test('a picked icon wins over the one derived from the UUID', () async {
      final derived = await DeviceAvatar.seed();
      final other = DeviceAvatar.randomSeed();
      expect(other, isNot(derived));

      await DeviceAvatar.choose(other);
      // Everything that draws the avatar — the card, the beacon, the guests'
      // list — reads `cachedSeed`, so they all move together.
      expect(DeviceAvatar.cachedSeed, other);

      // And it survives a restart.
      DeviceAvatar.resetForTest();
      expect(await DeviceAvatar.seed(), other);
    });

    test('a malformed pick is ignored rather than stored', () async {
      final derived = await DeviceAvatar.seed();
      await DeviceAvatar.choose('nope');
      expect(DeviceAvatar.cachedSeed, derived);
    });
  });
}
