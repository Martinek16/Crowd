import 'dart:math' as math;
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_button.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/event_info_screen.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_state.dart';
import 'package:crowd/features/group_mode/invalid_qr_screen.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/features/home/widgets/nearby_page.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/device_state_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _luminance(Color c) => c.computeLuminance();
double _contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

Widget _appShell({
  required Widget home,
  CrowdTokens tokens = CrowdTokens.dark,
  bool disableAnimations = false,
  SharedPreferences? prefs,
}) {
  return ProviderScope(
    overrides: [
      if (prefs != null) sharedPreferencesProvider.overrideWithValue(prefs),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        brightness: tokens.isDark ? Brightness.dark : Brightness.light,
        extensions: <ThemeExtension<dynamic>>[tokens],
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(390, 844),
          disableAnimations: disableAnimations,
        ),
        child: home,
      ),
    ),
  );
}

void main() {
  group('MS-02 Unified Shells & Components', () {
    testWidgets('InvalidQrScreen uses CrowdSubpage and CrowdButton cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        _appShell(home: const InvalidQrScreen(), tokens: CrowdTokens.dark),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CrowdSubpage), findsOneWidget);
      expect(find.byType(CrowdButton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'EventInfoScreen shows the code as title with Connect and Cancel',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          _appShell(
            home: const EventInfoScreen(directCode: 'ABC234'),
            prefs: prefs,
            tokens: CrowdTokens.dark,
          ),
        );
        await tester.pump();
        // The show page: a code join has no host to present yet, so the code
        // is the title.
        expect(find.text('ABC234'), findsOneWidget);
        expect(find.byType(CrowdButton), findsNWidgets(2));
        expect(find.text('Cancel'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // The page was opened without Home, so it started discovery itself.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets('AudioPage hides Android-only calibration when disabled', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        _appShell(
          home: const AudioPage(supportsCalibration: false, showDevTools: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Measure'), findsNothing);
      expect(find.text('Speaker timing'), findsNothing);
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Measure'), findsNothing);
      expect(find.text('Reset audio data'), findsOneWidget);
    });

    test('Dark-mode QR surface stays light-on-card with high contrast', () {
      const qrSurface = CrowdTokens.qrPaper;
      const qrInk = CrowdTokens.darkInk;
      expect(_luminance(qrSurface), greaterThanOrEqualTo(0.7));
      expect(_contrast(qrSurface, qrInk), greaterThanOrEqualTo(7.0));

      const decoration = PrettyQrDecoration(
        background: qrSurface,
        shape: PrettyQrSmoothSymbol(color: qrInk),
      );
      expect(decoration.background, equals(qrSurface));
    });

    testWidgets(
      'NearbyPage filters private rooms and keeps a vanished show in place',
      (tester) async {
        final ctrl = GroupController(
          GroupRepository(UdpTransport(), WifiAwareChannel(), BleChannel()),
        );
        final publicRoom = DiscoveredRoom(
          roomId: 'pub-1',
          name: 'Main Stage',
          hostAddress: '192.168.1.20',
          port: 4444,
          isLocked: false,
          isListable: true,
          isNanPeer: false,
          lastSeen: DateTime(2026),
          txtData: const {'members': '4'},
        );
        final privateRoom = DiscoveredRoom(
          roomId: 'priv-1',
          name: 'Secret Backstage',
          hostAddress: '192.168.1.21',
          port: 4444,
          isLocked: false,
          isListable: false,
          isNanPeer: false,
          lastSeen: DateTime(2026),
          txtData: const {'members': '2'},
        );

        ctrl.state = const GroupState(
          status: GroupConnectionStatus.discovering,
        );

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              groupControllerProvider.overrideWith((ref) => ctrl),
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
            child: MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: NearbyPage(rooms: [publicRoom, privateRoom]),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Main Stage'), findsOneWidget);
        expect(find.text('Secret Backstage'), findsNothing);

        ctrl.state = GroupState(
          status: GroupConnectionStatus.discovering,
          discoveredRooms: [publicRoom, privateRoom],
        );
        await tester.pump();
        expect(find.text('Main Stage'), findsOneWidget);
        expect(find.text('Secret Backstage'), findsNothing);
        expect(
          tester.widget<NearbyShowCard>(find.byType(NearbyShowCard)).onTap,
          isNotNull,
        );

        // Gone again: the row stays where it was, only not tappable.
        ctrl.state = const GroupState(
          status: GroupConnectionStatus.discovering,
        );
        await tester.pump();
        expect(find.text('Main Stage'), findsOneWidget);
        expect(
          tester.widget<NearbyShowCard>(find.byType(NearbyShowCard)).onTap,
          isNull,
        );
      },
    );
  });

  group('DeviceStateChannel iOS MissingPluginException safety', () {
    const channel = MethodChannel('crowd/device_state');

    setUp(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test(
      'mute/unmute/stopListening/isBatteryOptimized handle missing plugin',
      () async {
        final dsc = DeviceStateChannel();
        await dsc.muteForVisualizer();
        await dsc.unmuteForVisualizer();
        await dsc.stopListening();
        expect(await dsc.isBatteryOptimized(), isFalse);
      },
    );
  });

  group('GuestPhaseOverlay Exit visibility & callback', () {
    for (final phase in [0, 3, 2]) {
      for (final holdingEffect in [0, 1]) {
        testWidgets(
          'shows working Exit for phase=$phase holdingEffect=$holdingEffect',
          (tester) async {
            var exited = false;
            await tester.pumpWidget(
              _appShell(
                tokens: CrowdTokens.dark,
                home: Scaffold(
                  body: buildGuestPhaseOverlayForTest(
                    phase: phase,
                    holdingEffect: holdingEffect,
                    onExit: () => exited = true,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            final exitFinder = find.text('Exit');
            expect(exitFinder, findsOneWidget);
            await tester.tap(exitFinder);
            await tester.pump();
            expect(exited, isTrue);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
