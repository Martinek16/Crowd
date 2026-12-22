// Screenshot sweep across device classes, text scales and locales (issue-107).
//
// Opt-in tool, not a suite: without SHOTS_OUT every case is skipped. It pumps
// the real screens with the bundled fonts and writes one PNG per
// screen x device x locale x text scale (plus a scrolled-to-end shot), and
// overflow_log.txt with any layout error. Cases can fail on timers the screens
// leave pending; the PNGs are still written.
//
//   flutter test test/ui_shots --dart-define=SHOTS_OUT=/tmp/shots \
//     --dart-define=SHOTS_DEVICES=se_320x568,fold_open_673x841 \
//     --dart-define=SHOTS_LOCALES=en,sl,id --dart-define=SHOTS_SCALES=1.0,1.3 \
//     [--dart-define=SHOTS_PALETTE=nature,coral] [--dart-define=SHOTS_ONLY=home,setup] [--dart-define=SHOTS_DARK=true]
//
// Without backend dart-defines Home shows its MISBUILD banner; that is expected.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:crowd/features/group_mode/event_info_screen.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/home/widgets/hero_background.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _out = String.fromEnvironment('SHOTS_OUT');
const _only = String.fromEnvironment('SHOTS_ONLY');
const _locales = String.fromEnvironment('SHOTS_LOCALES', defaultValue: 'en');
const _scales = String.fromEnvironment('SHOTS_SCALES', defaultValue: '1.0');

/// [ColorPalette] names, as picked in "Your show"; empty is a new install.
const _palettes = String.fromEnvironment('SHOTS_PALETTE');
const _devicesSel = String.fromEnvironment('SHOTS_DEVICES');
const _dark = bool.fromEnvironment('SHOTS_DARK');

/// Milliseconds after the first frame to shoot, e.g. `0,150,300,500,900`: the
/// launch sequence frame by frame (Home's launch overlay only runs once per
/// process, so use one palette and one screen).
const _frames = String.fromEnvironment('SHOTS_FRAMES');

class _Device {
  const _Device(this.name, this.size, this.pad, {this.dpr = 3, this.hinge});
  final String name;
  final Size size;
  final EdgeInsets pad;
  final double dpr;
  final Rect? hinge;
}

const _devices = <_Device>[
  _Device('se3_375x667', Size(375, 667), EdgeInsets.only(top: 20), dpr: 2),
  _Device('se_320x568', Size(320, 568), EdgeInsets.only(top: 20), dpr: 2),
  _Device(
    'android_360x640_3btn',
    Size(360, 640),
    EdgeInsets.only(top: 24, bottom: 48),
    dpr: 2,
  ),
  _Device(
    'iphone_390x844',
    Size(390, 844),
    EdgeInsets.only(top: 47, bottom: 34),
  ),
  _Device(
    'iphone_max_430x932',
    Size(430, 932),
    EdgeInsets.only(top: 59, bottom: 34),
  ),
  _Device(
    'a16_e2e_412x915',
    Size(412, 915),
    EdgeInsets.only(top: 52, bottom: 24),
    dpr: 2.625,
  ),
  _Device(
    'fold_cover_344x882',
    Size(344, 882),
    EdgeInsets.only(top: 36, bottom: 24),
    dpr: 2.625,
  ),
  _Device(
    'fold_open_673x841',
    Size(673, 841),
    EdgeInsets.only(top: 32, bottom: 24),
    dpr: 2.625,
    hinge: Rect.fromLTWH(336, 0, 0, 841),
  ),
  _Device(
    'flip_open_412x1004',
    Size(412, 1004),
    EdgeInsets.only(top: 40, bottom: 24),
    dpr: 2.625,
    hinge: Rect.fromLTWH(0, 502, 412, 0),
  ),
  _Device(
    'fold_open_land_841x673',
    Size(841, 673),
    EdgeInsets.only(top: 32, bottom: 24),
    dpr: 2.625,
    hinge: Rect.fromLTWH(0, 336, 841, 0),
  ),
  _Device(
    'tablet_800x1280',
    Size(800, 1280),
    EdgeInsets.only(top: 24, bottom: 24),
    dpr: 2,
  ),
  _Device(
    'tablet_land_1280x800',
    Size(1280, 800),
    EdgeInsets.only(top: 24, bottom: 24),
    dpr: 2,
  ),
  _Device(
    'phone_land_844x390',
    Size(844, 390),
    EdgeInsets.only(left: 47, right: 47, bottom: 21),
  ),
];

typedef _Builder = Widget Function();

final _screens = <String, _Builder>{
  'home': () => const HomeScreen(),
  'settings': () => const SettingsPage(),
  'about': () => const AboutPage(),
  'safety': () => const SafetyPage(showPreview: true),
  'audio': () => const AudioPage(),
  'feedback': () => const FeedbackPage(),
  'setup': () => const SetupScreen(),
  'event': () => const EventInfoScreen(directCode: 'K7Q2XM'),
};

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final l = FontLoader(family);
    for (final f in files) {
      final bytes = File(f).readAsBytesSync();
      l.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await l.load();
  }

  final root =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/flutter';
  final mf = '$root/bin/cache/artifacts/material_fonts';
  await load('Geist', ['assets/fonts/Geist-VF.ttf']);
  await load('JetBrainsMono', ['assets/fonts/JetBrainsMono-VF.ttf']);
  await load('MaterialIcons', ['$mf/MaterialIcons-Regular.otf']);
  await load('Roboto', ['$mf/Roboto-Regular.ttf', '$mf/Roboto-Medium.ttf']);
}

void _mockChannels() {
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final c in [
    'com.crowd.lightshow/platform',
    'crowd/audio_reactive',
    'crowd/ble',
    'crowd/device_state',
    'crowd/wifi_aware',
    'crowd/nan_data',
  ]) {
    m.setMockMethodCallHandler(MethodChannel(c), (call) async => null);
  }
  m.setMockMethodCallHandler(
    const MethodChannel('flutter.baseflow.com/permissions/methods'),
    (call) async {
      if (call.method == 'requestPermissions') {
        final list = (call.arguments as List).cast<int>();
        return {for (final p in list) p: 1};
      }
      return 1;
    },
  );
  for (final c in [
    'crowd/audio_reactive_stream',
    'crowd/ble_events',
    'crowd/device_state_events',
    'crowd/wifi_aware_events',
  ]) {
    m.setMockMethodCallHandler(MethodChannel(c), (call) async => null);
  }
}

void main() {
  final log = StringBuffer();
  if (_out.isEmpty) {
    test(
      'ui shots (opt-in: --dart-define=SHOTS_OUT=<dir>)',
      () {},
      skip: 'screenshot tool, run on demand',
    );
    return;
  }
  setUpAll(() async {
    await _loadFonts();
    _mockChannels();
    Directory(_out).createSync(recursive: true);
  });
  tearDownAll(() {
    File('$_out/overflow_log.txt').writeAsStringSync(log.toString());
  });

  final devs = _devicesSel.isEmpty
      ? _devices
      : _devices.where((d) => _devicesSel.split(',').contains(d.name));
  for (final screen in _screens.entries) {
    if (_only.isNotEmpty && !_only.split(',').contains(screen.key)) continue;
    for (final d in devs) {
      for (final (loc, palette) in [
        for (final l in _locales.split(','))
          for (final p in _palettes.split(',')) (l, p),
      ]) {
        for (final s in _scales.split(',')) {
          final scale = double.parse(s);
          final id =
              '${screen.key}__${d.name}__${loc}__x$s${_dark ? '_dark' : ''}'
              '${palette.isEmpty ? '' : '__$palette'}';
          testWidgets(id, (tester) async {
            SharedPreferences.setMockInitialValues({
              'app_locale': loc,
              if (_dark) 'settings_dark_mode': true,
              if (const bool.fromEnvironment('SHOTS_CAREFUL'))
                'settings_careful_mode': true,
              if (palette.isNotEmpty)
                AppStateNotifier.showSettingsKey: jsonEncode({
                  'palette': palette,
                }),
            });
            final prefs = await SharedPreferences.getInstance();
            tester.view.devicePixelRatio = d.dpr;
            tester.view.physicalSize = d.size * d.dpr;
            final vp = FakeViewPadding(
              left: d.pad.left * d.dpr,
              top: d.pad.top * d.dpr,
              right: d.pad.right * d.dpr,
              bottom: d.pad.bottom * d.dpr,
            );
            tester.view.padding = vp;
            tester.view.viewPadding = vp;
            if (d.hinge != null) {
              tester.view.displayFeatures = [
                ui.DisplayFeature(
                  bounds: Rect.fromLTRB(
                    d.hinge!.left * d.dpr,
                    d.hinge!.top * d.dpr,
                    d.hinge!.right * d.dpr,
                    d.hinge!.bottom * d.dpr,
                  ),
                  type: ui.DisplayFeatureType.hinge,
                  state: ui.DisplayFeatureState.postureFlat,
                ),
              ];
            }
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(tester.view.reset);
            addTearDown(tester.platformDispatcher.clearAllTestValues);

            final errors = <String>[];
            final prev = FlutterError.onError;
            FlutterError.onError = (details) {
              final msg = details.exceptionAsString().split('\n').first;
              errors.add(msg);
            };
            final tokens = _dark ? CrowdTokens.dark : CrowdTokens.dark;
            final key = GlobalKey();
            await tester.pumpWidget(
              ProviderScope(
                overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
                child: RepaintBoundary(
                  key: key,
                  child: Consumer(
                    builder: (context, ref, _) => MaterialApp(
                      debugShowCheckedModeBanner: false,
                      locale: Locale(loc),
                      localizationsDelegates:
                          AppLocalizations.localizationsDelegates,
                      supportedLocales: AppLocalizations.supportedLocales,
                      theme: buildCrowdTheme(
                        _dark
                            ? tokens
                            // As app.dart builds it: UI twins + accent.
                            : HomePalette.of(
                                resolveUiColors(
                                  ref.watch(appStateProvider).settings,
                                ),
                                accentOverride:
                                    curatedPaletteSpecs[ref
                                            .watch(appStateProvider)
                                            .settings
                                            .palette]
                                        ?.uiAccentStart,
                              ).tokens(),
                      ),
                      builder: (context, child) {
                        final media = MediaQuery.of(context);
                        return MediaQuery(
                          data: media.copyWith(
                            textScaler: media.textScaler.clamp(
                              maxScaleFactor: CrowdTokens.maxTextScale,
                            ),
                          ),
                          child: child!,
                        );
                      },
                      home: screen.value(),
                    ),
                  ),
                ),
              ),
            );
            // Asset images decode outside the fake clock.
            await tester.runAsync(() async {
              for (final photo in HeroBackground.photos) {
                await precacheImage(photo, key.currentContext!);
              }
            });
            if (_frames.isNotEmpty) {
              var at = 0;
              await tester.pump();
              for (final ms in _frames.split(',').map(int.parse)) {
                await tester.pump(Duration(milliseconds: ms - at));
                at = ms;
                await tester.runAsync(() async {
                  final boundary =
                      key.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary;
                  final img = await boundary.toImage(pixelRatio: 1.0);
                  final png = await img.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  File(
                    '$_out/${id}__f${ms.toString().padLeft(4, '0')}.png',
                  ).writeAsBytesSync(png!.buffer.asUint8List());
                });
              }
            }
            for (var i = 0; i < 20; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            await tester.runAsync(() async {
              final boundary =
                  key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final img = await boundary.toImage(pixelRatio: 1.0);
              final png = await img.toByteData(format: ui.ImageByteFormat.png);
              File('$_out/$id.png').writeAsBytesSync(png!.buffer.asUint8List());
            });
            // Scroll the main scrollable to the end for a second shot.
            final scrollables = find.byType(Scrollable);
            if (scrollables.evaluate().isNotEmpty) {
              final st = tester.state<ScrollableState>(scrollables.first);
              final pos = st.position;
              if (pos.maxScrollExtent > 0) {
                pos.jumpTo(pos.maxScrollExtent);
                for (var i = 0; i < 5; i++) {
                  await tester.pump(const Duration(milliseconds: 100));
                }
                await tester.runAsync(() async {
                  final boundary =
                      key.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary;
                  final img = await boundary.toImage(pixelRatio: 1.0);
                  final png = await img.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  File(
                    '$_out/${id}__end.png',
                  ).writeAsBytesSync(png!.buffer.asUint8List());
                });
              }
            }
            FlutterError.onError = prev;
            while (tester.takeException() != null) {}
            if (errors.isNotEmpty) {
              log.writeln('$id: ${errors.toSet().join(' | ')}');
            }
            await tester.pumpWidget(const SizedBox());
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(seconds: 1));
            }
          });
        }
      }
    }
  }
}
