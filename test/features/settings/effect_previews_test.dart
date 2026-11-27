import 'dart:io';
import 'dart:ui' as ui;

import 'package:crowd/app/di.dart';
import 'package:crowd/common/color_safety.dart';
import 'package:crowd/common/crowd_button.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';
import 'package:crowd/features/settings/setup_cards.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:crowd/platform/torch_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ui.Image> _renderPainter(CustomPainter painter, Size size) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Offset.zero & size);
  painter.paint(canvas, size);
  final picture = recorder.endRecording();
  return picture.toImage(size.width.toInt(), size.height.toInt());
}

Future<Color> _pixelAt(ui.Image image, int x, int y) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final offset = (y * image.width + x) * 4;
  return Color.fromARGB(
    data!.getUint8(offset + 3),
    data.getUint8(offset),
    data.getUint8(offset + 1),
    data.getUint8(offset + 2),
  );
}

Widget _app(
  Widget child, {
  bool disableAnimations = true,
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
    ),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: disableAnimations,
      ),
      child: child,
    ),
  );
}

void main() {
  testWidgets('BasicCutPainter renders both c1 and c2 and swaps on second beat', (
    tester,
  ) async {
    const c1 = Color(0xFF0F95B0);
    const c2 = Color(0xFFF26838);

    await tester.runAsync(() async {
      final img0 = await _renderPainter(
        const BasicCutPainter(c1, c2, 0.0),
        const Size(60, 60),
      );
      expect(await _pixelAt(img0, 6, 6), c1);
      expect(await _pixelAt(img0, 54, 54), c2);

      final img1 = await _renderPainter(
        const BasicCutPainter(c1, c2, 0.75),
        const Size(60, 60),
      );
      expect(await _pixelAt(img1, 6, 6), c2);
      expect(await _pixelAt(img1, 54, 54), c1);
    });
  });

  testWidgets('buildEffectPreviewPainter paints all four effects cleanly', (
    tester,
  ) async {
    const c1 = Color(0xFF0F95B0);
    const c2 = Color(0xFFF26838);
    await tester.runAsync(() async {
      for (final style in EffectStyle.values) {
        final img = await _renderPainter(
          buildEffectPreviewPainter(
            style: style,
            c1: c1,
            c2: c2,
            t: effectPreviewStillT[style]!,
            tokens: CrowdTokens.light,
          ),
          const Size(80, 80),
        );
        final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(bytes, isNotNull);
      }
    });
  });

  test('resolveColors returns 2 colors and heroLitColor avoids white for Custom', () {
    final settings = VisualizerSettings(
      palette: ColorPalette.custom,
      style: EffectStyle.basic,
      customColor1: const Color(0xFF0F95B0),
      customColor2: const Color(0xFFF26838),
    );
    final colors = resolveColors(settings);
    expect(colors, hasLength(2));
    expect(
      heroLitColor(colors, CrowdTokens.light.heroBg),
      const Color(0xFFF26838),
    );
  });

  testWidgets('HomeEffectCarousel shows all 4 effects and emits tapped style', (
    tester,
  ) async {
    EffectStyle? picked;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: SizedBox(
            width: 240,
            child: HomeEffectCarousel(
              height: 150,
              colors: const [Color(0xFF0F95B0), Color(0xFFF26838)],
              onSelected: (s) => picked = s,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Slide 0 = Basic
    expect(find.text('Basic'), findsOneWidget);
    await tester.tap(find.byType(HomeEffectCarousel));
    await tester.pump();
    expect(picked, EffectStyle.basic);

    // Swipe through Pulse -> Flow -> Flash and tap Flash
    await tester.drag(find.byType(PageView), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Pulse'), findsOneWidget);
    await tester.tap(find.byType(HomeEffectCarousel));
    await tester.pump();
    expect(picked, EffectStyle.pulse);

    await tester.drag(find.byType(PageView), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Flow'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.text('Flash'), findsOneWidget);
    await tester.tap(find.byType(HomeEffectCarousel));
    await tester.pump();
    expect(picked, EffectStyle.flash);
  });

  group('SetupScreen MS-05 guards & palette order', () {
    Future<void> pumpSetup(
      WidgetTester tester, {
      required SharedPreferences prefs,
      required bool hasTorch,
      bool torchAllowed = true,
      EffectStyle? initialEffect,
    }) async {
      await prefs.setBool(torchAllowedKey, torchAllowed);
      final repo = GroupRepository(
        UdpTransport(),
        WifiAwareChannel(),
        BleChannel(),
      );
      final ctrl = GroupController(repo);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            groupRepositoryProvider.overrideWithValue(repo),
            groupControllerProvider.overrideWith((ref) => ctrl),
            hasTorchProvider.overrideWith((ref) async => hasTorch),
          ],
          child: _app(SetupScreen(initialEffect: initialEffect)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('initialEffect pre-selects UI without mutating appState until tapped', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await pumpSetup(
        tester,
        prefs: prefs,
        hasTorch: true,
        initialEffect: EffectStyle.pulse,
      );

      final ctx = tester.element(find.byType(SetupScreen));
      final container = ProviderScope.containerOf(ctx);
      expect(container.read(appStateProvider).settings.style, EffectStyle.basic);
      expect(
        tester.widget<EffectCard>(
          find.widgetWithText(EffectCard, 'Pulse'),
        ).isSelected,
        isTrue,
      );
    });

    testWidgets('Flash warns & blocks Start when torchAllowed is false, and Turn on unlocks it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await pumpSetup(
        tester,
        prefs: prefs,
        hasTorch: true,
        torchAllowed: false,
        initialEffect: EffectStyle.flash,
      );

      expect(
        find.text('Flashlight is turned off in Settings'),
        findsOneWidget,
      );
      expect(find.text('Turn on'), findsOneWidget);
      final disabledStart = tester.widget<CrowdButton>(
        find.widgetWithText(CrowdButton, 'Start Light Show'),
      );
      expect(disabledStart.onTap, isNull);

      await tester.tap(find.text('Turn on'));
      await tester.pump();

      expect(find.text('Flashlight is turned off in Settings'), findsNothing);
      final enabledStart = tester.widget<CrowdButton>(
        find.widgetWithText(CrowdButton, 'Start Light Show'),
      );
      expect(enabledStart.onTap, isNotNull);
      expect(prefs.getBool(torchAllowedKey), isTrue);
    });

    testWidgets('Flash warns & blocks Start when device has no torch hardware', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await pumpSetup(
        tester,
        prefs: prefs,
        hasTorch: false,
        torchAllowed: true,
        initialEffect: EffectStyle.flash,
      );

      expect(find.text('No flashlight on this device'), findsOneWidget);
      expect(find.text('Turn on'), findsNothing);
      final disabledStart = tester.widget<CrowdButton>(
        find.widgetWithText(CrowdButton, 'Start Light Show'),
      );
      expect(disabledStart.onTap, isNull);
    });

    testWidgets('Custom PaletteCard preserves [c1, c2] order without luminance sorting', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final repo = GroupRepository(
        UdpTransport(),
        WifiAwareChannel(),
        BleChannel(),
      );
      final ctrl = GroupController(repo);

      // Put brighter cream-yellow FIRST (c1) and deeper indigo SECOND (c2).
      const brighterFirst = Color(0xFFF4D864);
      const darkerSecond = Color(0xFF2E3A8C);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            groupRepositoryProvider.overrideWithValue(repo),
            groupControllerProvider.overrideWith((ref) => ctrl),
            hasTorchProvider.overrideWith((ref) async => true),
          ],
          child: _app(const SetupScreen()),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SetupScreen)),
      );
      container.read(appStateProvider.notifier).setCustomColors(
            brighterFirst,
            darkerSecond,
          );
      await tester.pump();

      final customCard = tester.widget<PaletteCard>(
        find.byWidgetPredicate((w) => w is PaletteCard && w.isCustom),
      );
      expect(customCard.colors, [
        ColorSafety.toSafeGamut(brighterFirst),
        ColorSafety.toSafeGamut(darkerSecond),
      ]);
    });
  });

  test('TorchService.hasTorch queries platform channel with fallback', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.crowd.lightshow/platform');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasTorch') return false;
      return null;
    });
    expect(await TorchService.hasTorch(), isFalse);

    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasTorch') return true;
      return null;
    });
    expect(await TorchService.hasTorch(), isTrue);

    messenger.setMockMethodCallHandler(channel, null);
    expect(await TorchService.hasTorch(), isTrue);
  });

  test('Dead preview painters, lib/styles dir, and carousel bundle entry are removed', () {
    expect(Directory('lib/styles').existsSync(), isFalse);
    final cardsSource = File('lib/features/settings/setup_cards.dart')
        .readAsStringSync();
    expect(cardsSource.contains('CrowdScenePainter'), isFalse);
    expect(cardsSource.contains('AudienceScenePainter'), isFalse);
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec.contains('assets/images/carousel/'), isFalse);
  });
}
