import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_confirm.dart';
import 'package:crowd/common/crowd_button.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/qr_scanner_screen.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/home_hero.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';
import 'package:crowd/features/settings/setup_cards.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/features/startup/onboarding_sheet.dart';
import 'package:crowd/features/visualizer/audio_status_banner.dart';
import 'package:crowd/features/visualizer/hold_to_exit_indicator.dart';
import 'package:crowd/features/visualizer/microphone_permission_view.dart';
import 'package:crowd/features/visualizer/visualizer_intro_overlay.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';

/// Representative phone, foldable, tablet and split-screen viewports currently
/// on the market.
const List<Size> _marketSizes = [
  Size(320, 568), // compact / iPhone SE 1st gen / Display Zoom
  Size(344, 882), // Galaxy Z Flip cover / narrow phone
  Size(360, 640), // compact Android
  Size(375, 667), // iPhone SE 2/3
  Size(390, 844), // baseline flagship
  Size(430, 932), // Pro Max / Ultra slab
  Size(412, 1004), // Galaxy Z Flip unfolded
  Size(674, 841), // Galaxy Z Fold unfolded
  Size(700, 840), // Pixel Fold unfolded
  Size(768, 1024), // iPad portrait
  Size(1024, 600), // tablet landscape
  Size(1024, 1366), // iPad Pro 12.9"
  Size(390, 420), // multi-window split-screen (compact width)
  Size(412, 420), // multi-window split-screen
];

Widget _appShell({
  required Size size,
  required double textScale,
  required Widget child,
  Locale locale = const Locale('en'),
  bool clampGlobally = true,
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
    ),
    builder: (context, inner) {
      final media = MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      );
      return MediaQuery(
        data: clampGlobally
            ? media.copyWith(
                textScaler: media.textScaler.clamp(
                  maxScaleFactor: CrowdTokens.maxTextScale,
                ),
              )
            : media,
        child: inner ?? const SizedBox.shrink(),
      );
    },
    home: child,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Home tiles across market sizes and long locales', () {
    for (final size in _marketSizes) {
      for (final scale in [1.0, 1.6, 2.0, 3.0]) {
        testWidgets(
          'Home tiles fit without overflow at ${size.width}x${size.height} @ $scale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final scaler = TextScaler.linear(
              scale,
            ).clamp(maxScaleFactor: CrowdTokens.maxTextScale);
            final m = homeMetrics(
              screen: size,
              topInset: 24,
              navBarInset: 24,
              textGrow: scaler.scale(100) / 100,
            );

            await tester.pumpWidget(
              _appShell(
                size: size,
                textScale: scale,
                locale: const Locale('sl'),
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: m.contentWidth),
                        child: Padding(
                          padding: const EdgeInsets.all(CrowdTokens.gutter),
                          child: Column(
                            children: [
                              StartTile(
                                title: 'Začni svetlobni šov',
                                meta: 'Spremeni glasbo v barve',
                                height: m.start,
                                onTap: () {},
                              ),
                              const SizedBox(height: homeGap),
                              Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: NearbyTile(
                                      label: 'Iskanje v bližini',
                                      meta: 'Začni s skupino',
                                      found: true,
                                      height: m.row,
                                      onTap: () {},
                                    ),
                                  ),
                                  const SizedBox(width: homeGap),
                                  Expanded(
                                    flex: 3,
                                    child: CodeTile(
                                      label: 'Vnesi kodo',
                                      height: m.row,
                                      onTap: () {},
                                    ),
                                  ),
                                  const SizedBox(width: homeGap),
                                  Expanded(
                                    flex: 2,
                                    child: QrTile(
                                      label: 'Optično preberi kodo QR',
                                      height: m.row,
                                      onTap: () {},
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: homeGap),
                              Row(
                                children: [
                                  Expanded(
                                    child: HomeLinkTile(
                                      leading: const InstagramMark(
                                        color: Colors.black,
                                      ),
                                      label: 'Sledi nam',
                                      height: m.option,
                                      color: CrowdTokens.light.tileFollow,
                                      foreground: CrowdTokens.light.text,
                                      onTap: () {},
                                    ),
                                  ),
                                  const SizedBox(width: homeGap),
                                  Expanded(
                                    child: HomeLinkTile(
                                      icon: Icons.language_outlined,
                                      label: 'Spletna stran',
                                      height: m.option,
                                      color: CrowdTokens.light.tileWebsite,
                                      foreground: CrowdTokens.light.text,
                                      onTap: () {},
                                    ),
                                  ),
                                  const SizedBox(width: homeGap),
                                  Expanded(
                                    child: OptionTile(
                                      icon: Icons.flag_outlined,
                                      label: 'Povratne informacije',
                                      height: m.option,
                                      color: CrowdTokens.light.tileFeedback,
                                      foreground: CrowdTokens.light.text,
                                      onTap: () {},
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: homeGap),
                              Row(
                                children: [
                                  Expanded(
                                    child: OptionTile(
                                      icon: Icons.settings_outlined,
                                      label: 'Einstellungen',
                                      height: m.option,
                                      color: CrowdTokens.light.tileSettings,
                                      foreground: CrowdTokens.light.text,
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
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('OptionTile allows 2 lines at 1.0x on 360x640', (tester) async {
      const size = Size(360, 640);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final m = homeMetrics(
        screen: size,
        topInset: 24,
        navBarInset: 24,
        textGrow: 1.0,
      );
      await tester.pumpWidget(
        _appShell(
          size: size,
          textScale: 1.0,
          child: Scaffold(
            body: SizedBox(
              width: m.option,
              child: OptionTile(
                icon: Icons.flag_outlined,
                label: 'Povratne informacije',
                height: m.option,
                color: CrowdTokens.light.tileFeedback,
                foreground: CrowdTokens.light.text,
                onTap: () {},
              ),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(find.text('Povratne informacije'));
      expect(text.maxLines, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'HomeHero + HomeEffectCarousel + MicrophonePermissionView fit short/narrow/landscape screens',
      (tester) async {
        for (final size in [
          const Size(320, 568),
          const Size(360, 640),
          const Size(700, 840),
          const Size(1024, 600),
          const Size(412, 420),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final m = homeMetrics(
            screen: size,
            topInset: 24,
            navBarInset: 24,
            textGrow: CrowdTokens.maxTextScale,
          );
          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: m.contentWidth),
                      child: Column(
                        children: [
                          SizedBox(
                            width: double.infinity,
                            height: m.hero,
                            child: Padding(
                              padding: EdgeInsets.only(
                                top: math.min(
                                  24 +
                                      CrowdTokens.wordmarkBandFor(
                                        const TextScaler.linear(2.0),
                                      ),
                                  math.max(0.0, m.hero - CrowdTokens.s32),
                                ),
                              ),
                              child: const HomeHero(
                                headline: 'En utrip.\nVse luči.',
                              ),
                            ),
                          ),
                          HomeEffectCarousel(
                            height: 2 * m.option + homeGap,
                            onSelected: (_) {},
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: const Scaffold(body: MicrophonePermissionView()),
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
        }
      },
    );

    for (final size in [
      const Size(360, 640),
      const Size(390, 844),
      const Size(412, 915),
      const Size(430, 932),
      const Size(700, 840),
      const Size(768, 1024),
    ]) {
      for (final navBarInset in [24.0, 48.0]) {
        testWidgets(
          'Home sheet stays top-anchored above bottom nav at ${size.width}x${size.height} inset $navBarInset',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final m = homeMetrics(
              screen: size,
              topInset: 24,
              navBarInset: navBarInset,
              textGrow: 1.0,
            );
            final reserve = CrowdTokens.gestureBottomReserve(navBarInset);

            await tester.pumpWidget(
              _appShell(
                size: size,
                textScale: 1.0,
                child: Scaffold(
                  body: SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: size.height),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: m.contentWidth),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              CrowdTokens.gutter,
                              CrowdTokens.gutter,
                              CrowdTokens.gutter,
                              reserve,
                            ),
                            child: Column(
                              children: [
                                StartTile(
                                  title: 'Start Light Show',
                                  meta: 'Turn music into color',
                                  height: m.start,
                                  onTap: () {},
                                ),
                                const SizedBox(height: homeGap),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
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
                                      child: QrTile(
                                        label: 'Scan QR Code',
                                        height: m.row,
                                        onTap: () {},
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: m.fold),
                                SizedBox(height: 2 * m.option + homeGap),
                                const SizedBox(height: homeGap),
                                SizedBox(height: m.option),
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

            expect(
              tester.getTopLeft(find.byType(StartTile)).dy,
              closeTo(CrowdTokens.gutter, 0.5),
            );
            final primaryBottomOnScreen =
                m.hero + tester.getBottomLeft(find.byType(NearbyTile)).dy;
            expect(
              primaryBottomOnScreen,
              lessThanOrEqualTo(size.height - reserve + 0.5),
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('Flexible room tile (minHeight) at large text scales', () {
    for (final size in [const Size(320, 568), const Size(360, 640)]) {
      for (final scale in [1.6, 2.0]) {
        testWidgets(
          'CrowdTile(minHeight: 76) grows without overflow at ${size.width} @ $scale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            await tester.pumpWidget(
              _appShell(
                size: size,
                textScale: scale,
                child: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(CrowdTokens.gutter),
                    child: CrowdTile(
                      color: CrowdTokens.light.optionCard,
                      minHeight: 76,
                      semanticLabel: 'Room',
                      onTap: () {},
                      child: const Row(
                        children: [
                          SizedBox(width: 40, height: 40),
                          SizedBox(width: CrowdTokens.s12),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Club Festival Main Stage',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: CrowdTokens.tileLabel,
                                ),
                                SizedBox(height: CrowdTokens.s4),
                                Text(
                                  '18 phones · Private event',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: CrowdTokens.tileMeta,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            expect(tester.takeException(), isNull);
            expect(tester.getSize(find.byType(CrowdTile)).height, greaterThan(76));
          },
        );
      }
    }
  });

  group('Width caps and no-overflow on pages and overlays across market sizes', () {
    for (final size in [
      const Size(320, 568),
      const Size(360, 640),
      const Size(700, 840),
      const Size(768, 1024),
      const Size(1024, 600),
      const Size(412, 420),
    ]) {
      testWidgets(
        'Pages, sheets and overlays fit without overflow at ${size.width}x${size.height} @ 2.0x',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final prefs = await SharedPreferences.getInstance();

          // 1. SettingsPage (CrowdSubpage)
          await tester.pumpWidget(
            ProviderScope(
              overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
              child: _appShell(
                size: size,
                textScale: 2.0,
                child: const SettingsPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width >= CrowdTokens.expandedMinWidth) {
            expect(
              tester.getSize(find.byType(CrowdPageHeader)).width,
              lessThanOrEqualTo(CrowdTokens.maxExpandedWidth + 0.01),
            );
          }

          // 2. CrowdSubpage + CrowdButton (unified secondary shell)
          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: CrowdSubpage(
                title: 'Main Stage Show',
                intro: '12 phones',
                bottomAction: CrowdButton(
                  label: 'Connect',
                  variant: CrowdButtonVariant.connect,
                  onTap: () {},
                ),
                children: const [Text('Event details')],
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width > CrowdTokens.maxPageWidth) {
            expect(
              tester.getSize(find.byType(CrowdPageHeader)).width,
              lessThanOrEqualTo(CrowdTokens.maxPageWidth + 0.01),
            );
          }
          if (size.width > CrowdTokens.maxPageWidth) {
            expect(
              tester.getSize(find.byType(CrowdButton)).width,
              lessThanOrEqualTo(CrowdTokens.maxPageWidth + 0.01),
            );
          }

          // 3. OnboardingSheet
          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: OnboardingSheet(
                askMic: (_) async => true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 4. AudioStatusBanner & VisualizerIntroOverlay
          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: const Scaffold(
                body: AudioStatusBanner(
                  status: AudioStatusKind.permissionPermanentlyDenied,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: Scaffold(
                body: VisualizerIntroOverlay(
                  isHost: true,
                  onDismiss: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // 5. Modal bottom sheets: CrowdConfirm + CustomColorPickerSheet
          await tester.pumpWidget(
            _appShell(
              size: size,
              textScale: 2.0,
              child: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      TextButton(
                        onPressed: () => CrowdConfirm.show(
                          context,
                          title: 'Stop sharing?',
                          body: 'You can turn this back on anytime.',
                          confirmLabel: 'Stop',
                          cancelLabel: 'Cancel',
                          destructive: true,
                        ),
                        child: const Text('confirm'),
                      ),
                      TextButton(
                        onPressed: () => CustomColorPickerSheet.show(
                          context,
                          color1: const Color(0xFF4C90D9),
                          color2: const Color(0xFFD9974C),
                          color3: Colors.white,
                          onConfirm: (_, _, _) {},
                        ),
                        child: const Text('colors'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('confirm'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (size.width > CrowdTokens.maxSheetWidth) {
            expect(
              tester.getSize(find.text('Stop sharing?')).width,
              lessThanOrEqualTo(CrowdTokens.maxSheetWidth + 0.01),
            );
          }
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();

          await tester.tap(find.text('colors'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('MS-04 Breakpoints, 2.0x scale, Semantics & 9-Locale Parity', () {
    test('legacy responsive.dart is deleted and CrowdTokens exposes 3 size classes + 2.0x cap', () {
      expect(File('lib/common/responsive.dart').existsSync(), isFalse);
      expect(CrowdTokens.maxTextScale, 2.0);
      expect(CrowdTokens.sizeClassForWidth(320), CrowdSizeClass.compact);
      expect(CrowdTokens.sizeClassForWidth(359.9), CrowdSizeClass.compact);
      expect(CrowdTokens.sizeClassForWidth(360), CrowdSizeClass.standard);
      expect(CrowdTokens.sizeClassForWidth(599.9), CrowdSizeClass.standard);
      expect(CrowdTokens.sizeClassForWidth(600), CrowdSizeClass.expanded);

      for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final src = f.readAsStringSync();
        expect(src.contains('responsive.dart'), isFalse, reason: f.path);
      }
    });

    test('all 9 ARB locale files have identical key sets (0 missing, 0 orphan)', () {
      final enMap = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
          as Map<String, dynamic>;
      final enKeys = enMap.keys.where((k) => !k.startsWith('@')).toSet();

      for (final loc in ['sl', 'de', 'es', 'fr', 'hr', 'id', 'it', 'pt']) {
        final m = jsonDecode(File('lib/l10n/app_$loc.arb').readAsStringSync())
            as Map<String, dynamic>;
        final keys = m.keys.where((k) => !k.startsWith('@')).toSet();
        expect(enKeys.difference(keys), isEmpty, reason: '$loc missing keys');
        expect(keys.difference(enKeys), isEmpty, reason: '$loc orphan keys');
      }
    });

    for (final size in [
      const Size(320, 568),
      const Size(390, 420),
      const Size(390, 844),
      const Size(768, 1024),
    ]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'AudioPage, SettingsPage, SetupScreen & GuestPhaseOverlay fit ${size.width}x${size.height} @ $scale',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            SharedPreferences.setMockInitialValues({});
            final prefs = await SharedPreferences.getInstance();
            final repo = GroupRepository(
              UdpTransport(),
              WifiAwareChannel(),
              BleChannel(),
            );
            final ctrl = GroupController(repo);

            Widget scopeWrap(Widget screen) => ProviderScope(
              key: ValueKey('${screen.runtimeType}-${size.width}-$scale'),
              overrides: [
                sharedPreferencesProvider.overrideWithValue(prefs),
                groupRepositoryProvider.overrideWithValue(repo),
                groupControllerProvider.overrideWith((ref) => ctrl),
              ],
              child: _appShell(size: size, textScale: scale, child: screen),
            );

            await tester.pumpWidget(
              scopeWrap(const AudioPage(supportsCalibration: true)),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(scopeWrap(const SettingsPage()));
            await tester.pump();
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(scopeWrap(const SetupScreen()));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 200));
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              scopeWrap(
                QRScannerScreen(
                  scannerBuilder: (_) => const SizedBox.expand(),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);

            await tester.pumpWidget(
              _appShell(
                size: size,
                textScale: scale,
                child: Scaffold(
                  body: buildGuestPhaseOverlayForTest(
                    phase: 0,
                    eventName: 'Main Stage Crowd Show',
                    holdingEffect: 1,
                    onExit: () {},
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('Semantics labels present on back button, Exit button, HoldToExit & EffectCard', (
      tester,
    ) async {
      await tester.pumpWidget(
        _appShell(
          size: const Size(390, 844),
          textScale: 1.0,
          child: Scaffold(
            body: Column(
              children: [
                const CrowdPageHeader(title: 'Test'),
                const HoldToExitIndicator(
                  progress: 0.5,
                  visible: true,
                  label: 'Hold to exit',
                ),
                SizedBox(
                  width: 90,
                  height: 110,
                  child: EffectCard(
                    effectStyle: EffectStyle.basic,
                    isSelected: true,
                    colors: const [Color(0xFF0F95B0), Color(0xFFF26838)],
                    onTap: () {},
                  ),
                ),
                Expanded(
                  child: buildGuestPhaseOverlayForTest(
                    phase: 2,
                    eventName: 'Show',
                    holdingEffect: 1,
                    onExit: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final backNode = tester.getSemantics(find.byTooltip('Back'));
      expect(backNode.label, isNotEmpty);
      expect(find.bySemanticsLabel('Exit'), findsOneWidget);
      expect(find.bySemanticsLabel('Hold to exit'), findsOneWidget);
      expect(find.bySemanticsLabel('Basic'), findsOneWidget);
    });
  });
}
