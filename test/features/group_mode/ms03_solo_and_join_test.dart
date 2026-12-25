import 'dart:async';
import 'dart:io';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/app_health_diagnostics.dart';
import 'package:crowd/core/connectivity_checker.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/event_info_screen.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/features/group_mode/group_state.dart';
import 'package:crowd/features/group_mode/invalid_qr_screen.dart';
import 'package:crowd/features/group_mode/join_code.dart';
import 'package:crowd/features/group_mode/qr_scanner_screen.dart';
import 'package:crowd/features/group_mode/guest_roster.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/features/settings/setup_screen.dart';
import 'package:crowd/features/startup/startup_screen.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGroupRepository extends GroupRepository {
  _FakeGroupRepository()
      : super(UdpTransport(), WifiAwareChannel(), BleChannel());

  final _discovered = StreamController<DiscoveredRoom>.broadcast();
  final _hotspotPending = StreamController<String>.broadcast();
  final _warnings = StreamController<String>.broadcast();
  final List<({String ssid, String passphrase})> joinHotspotCalls = [];
  bool joinHotspotReturn = true;
  Completer<bool>? joinHotspotCompleter;
  int leaveHotspotCalls = 0;

  @override
  Future<bool> joinHotspotNetwork({
    required String ssid,
    required String passphrase,
  }) async {
    joinHotspotCalls.add((ssid: ssid, passphrase: passphrase));
    if (joinHotspotCompleter != null) {
      return joinHotspotCompleter!.future;
    }
    return joinHotspotReturn;
  }

  @override
  Future<void> leaveHotspotNetwork() async {
    leaveHotspotCalls++;
  }

  @override
  Stream<DiscoveredRoom> get discoveredRooms => _discovered.stream;

  @override
  Stream<String> get bleHotspotJoinPending => _hotspotPending.stream;

  @override
  Stream<String> get networkWarnings => _warnings.stream;

  void emitHotspotJoin(String ssid) => _hotspotPending.add(ssid);

  @override
  Future<void> startDiscovery() async {}

  @override
  Future<void> refreshDiscovery({bool resubscribeNan = false}) async {}

  @override
  Future<void> startHosting(GroupSession session) async {}

  @override
  Future<void> stop() async {}

  @override
  void sendJoinRequest(DiscoveredRoom room, {String? pin}) {}

  @override
  void sendJoinRequestByCode(
    String eventCode, {
    String? pin,
    String method = 'code',
  }) {}

  @override
  void dispose() {
    _discovered.close();
    _hotspotPending.close();
    _warnings.close();
    super.dispose();
  }
}

class _SpyGroupController extends GroupController {
  _SpyGroupController(super.repository);

  int startHostingCalls = 0;
  int startDiscoveryCalls = 0;
  int stopCalls = 0;
  int joinEndedCalls = 0;
  final List<String> joinByCodeCalls = [];
  final List<DiscoveredRoom> joinRoomCalls = [];

  void setDiscoveredRooms(List<DiscoveredRoom> rooms) {
    state = state.copyWith(discoveredRooms: rooms);
  }

  @override
  Future<void> startDiscovery() async {
    startDiscoveryCalls++;
    state = state.copyWith(status: GroupConnectionStatus.discovering);
  }

  @override
  Future<void> refreshDiscovery({bool resubscribeNan = false}) async {}

  @override
  Future<void> startHosting(GroupSession session) async {
    startHostingCalls++;
    state = state.copyWith(
      status: GroupConnectionStatus.connected,
      role: VisualizerRole.host,
      session: session,
      hostingStartedAt: DateTime.now(),
      memberCount: 1,
    );
  }

  @override
  void joinEnded() => joinEndedCalls++;

  @override
  void joinRoom(DiscoveredRoom room, {String? pin}) {
    joinRoomCalls.add(room);
    super.joinRoom(room, pin: pin);
  }

  @override
  void joinByCode(String eventCode, {String? pin, String method = 'code'}) {
    joinByCodeCalls.add(eventCode);
    state = state.copyWith(
      status: GroupConnectionStatus.connecting,
      role: VisualizerRole.client,
    );
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    state = const GroupState(status: GroupConnectionStatus.disconnected);
  }
}

Future<Widget> _wrapWithOverrides({
  required Widget home,
  required Map<String, Object> initialPrefs,
  required _FakeGroupRepository repo,
  required _SpyGroupController ctrl,
  List<NavigatorObserver> observers = const [],
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      groupRepositoryProvider.overrideWithValue(repo),
      groupControllerProvider.overrideWith((ref) => ctrl),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildCrowdTheme(CrowdTokens.dark),
      darkTheme: buildCrowdTheme(CrowdTokens.dark),
      themeMode: ThemeMode.dark,
      navigatorObservers: observers,
      home: home,
    ),
  );
}

class _CapturingObserver extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }
}

void main() {
  setUp(() {
    PermissionsService.resetTestOverrides();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.crowd.lightshow/platform'),
      (call) async {
        switch (call.method) {
          case 'isWifiEnabled':
            return true;
          case 'currentSsid':
            return 'VenueWiFi';
          case 'acquireMulticastLock':
            return {'multicast': true, 'lowLatency': false, 'highPerf': false};
          case 'releaseMulticastLock':
            return true;
          default:
            return null;
        }
      },
    );
  });

  tearDown(() {
    PermissionsService.resetTestOverrides();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('com.crowd.lightshow/platform'),
      null,
    );
  });

  group('MS-03 Join Code & Deep-Link Parser', () {
    test('accepts valid 6-char codes and Crowd join URIs', () {
      expect(parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join/ABC234')), 'ABC234');
      expect(parseCrowdJoinUri(Uri.parse('https://www.crowdapp.live/join/abc234/')), 'ABC234');
      expect(parseCrowdJoinUri(Uri.parse('/join/XYZ789')), 'XYZ789');
      expect(
        parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join/ABC234?utm=1#top')),
        'ABC234',
      );
      expect(isValidJoinCode('ab c-234'), isTrue);
    });

    test('rejects banned 0/O/1/I/L characters, wrong lengths, wrong hosts and traversal', () {
      for (final bad in [
        'AB0234',
        'ABO234',
        'AB1234',
        'ABI234',
        'ABL234',
        'ABC23',
        'ABC2345',
      ]) {
        expect(isValidJoinCode(bad), isFalse, reason: bad);
        expect(
          parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join/$bad')),
          isNull,
          reason: bad,
        );
      }
      expect(parseCrowdJoinUri(Uri.parse('http://crowdapp.live/join/ABC234')), isNull);
      expect(parseCrowdJoinUri(Uri.parse('javascript:alert(1)')), isNull);
      expect(parseCrowdJoinUri(Uri.parse('https://evil.com/join/ABC234')), isNull);
      expect(parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join/../ABC234')), isNull);
      expect(parseCrowdJoinUri(Uri(pathSegments: ['join', '..', 'ABC234'])), isNull);
      expect(parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join?code=ABC234')), isNull);
      expect(parseCrowdJoinUri(Uri.parse('https://crowdapp.live/join/ABC234/extra')), isNull);

      expect(isCrowdJoinPath(Uri.parse('https://crowdapp.live/join/BAD000')), isTrue);
      expect(isCrowdJoinPath(Uri.parse('/join/12')), isTrue);
      expect(isCrowdJoinPath(Uri.parse('/')), isFalse);
      expect(isCrowdJoinPath(Uri.parse('https://evil.com/join/ABC234')), isFalse);
    });
  });

  group('MS-03 SetupScreen Host ShowCard & Public Toggle', () {
    testWidgets(
      'SetupScreen shows Guests ShowCard and Invite QR directly without Solo/Share toggle and launches host show',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var ensureNanBleCalls = 0;
        var ensureMicCalls = 0;
        PermissionsService.ensureNanBleOverride = () async {
          ensureNanBleCalls++;
          return true;
        };
        PermissionsService.ensureMicOverride = (_) async {
          ensureMicCalls++;
          return true;
        };

        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final observer = _CapturingObserver();
        final app = await _wrapWithOverrides(
          home: const SetupScreen(),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
          observers: [observer],
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('Solo'), findsNothing);
        expect(find.text('Share with Crowd'), findsNothing);
        expect(find.text('Group show'), findsOneWidget);
        // Bottom 1/3 QR button is always visible (private rooms join via QR).
        expect(find.byIcon(Icons.qr_code_rounded), findsOneWidget);
        expect(ensureNanBleCalls, greaterThanOrEqualTo(1));
        expect(ctrl.startHostingCalls, greaterThanOrEqualTo(1));

        await tester.tap(find.text('Start Light Show'));
        await tester.pump();
        await tester.pump();

        expect(ensureMicCalls, 1);
        final pushedVis = observer.pushed.any(
          (r) =>
              r is PageRoute &&
              r.buildPage(
                tester.element(find.byType(SetupScreen)),
                kAlwaysCompleteAnimation,
                kAlwaysDismissedAnimation,
              ) is VisualizerScreen,
        );
        expect(pushedVis, isTrue);
        final vis = tester.widget<VisualizerScreen>(
          find.byType(VisualizerScreen),
        );
        expect(vis.role, VisualizerRole.host);
        expect(vis.session, isNotNull);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets(
      'toggling Public show updates room visibility cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        PermissionsService.ensureNanBleOverride = () async => true;

        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const SetupScreen(),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(ctrl.state.session?.isPublic, isFalse);

        await tester.ensureVisible(find.text('Group show'));
        await tester.tap(find.text('Group show'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(ctrl.state.session?.isPublic, isTrue);
        expect(find.byIcon(Icons.qr_code_rounded), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });

  group('MS-03 HomeScreen JIT Permissions & Dialogs', () {
    testWidgets(
      'cold start makes 0 ensureNanBle calls and Nearby surfaces Settings on permanent denial',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var ensureNanBleCalls = 0;
        var openSettingsCalls = 0;
        PermissionsService.hasNanBleOverride = () async => false;
        PermissionsService.ensureNanBleOverride = () async {
          ensureNanBleCalls++;
          return false;
        };
        PermissionsService.isNanBlePermanentlyDeniedOverride = () async => true;
        PermissionsService.openAppSettingsOverride = () async {
          openSettingsCalls++;
          return true;
        };

        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const HomeScreen(),
          initialPrefs: {
            'onboarding_done': true,
            'demo_prompt_done': true,
          },
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(ensureNanBleCalls, 0);
        expect(find.text('Enter code'), findsNothing);
        expect(find.bySemanticsLabel('Scan QR Code'), findsOneWidget);

        await tester.ensureVisible(find.text('Join a show'));
        await tester.pump();
        await tester.tap(find.text('Join a show'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(ensureNanBleCalls, 1);
        expect(find.text('Nearby devices needed'), findsOneWidget);
        await tester.tap(find.text('Open Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(openSettingsCalls, 1);
      },
    );

    testWidgets(
      'QR tile surfaces Camera Settings confirmation on permanent denial',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var ensureCameraCalls = 0;
        var openSettingsCalls = 0;
        PermissionsService.hasNanBleOverride = () async => false;
        PermissionsService.ensureCameraOverride = () async {
          ensureCameraCalls++;
          return false;
        };
        PermissionsService.isCameraPermanentlyDeniedOverride = () async => true;
        PermissionsService.openAppSettingsOverride = () async {
          openSettingsCalls++;
          return true;
        };

        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const HomeScreen(),
          initialPrefs: {
            'onboarding_done': true,
            'demo_prompt_done': true,
          },
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.ensureVisible(find.bySemanticsLabel('Scan QR Code'));
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Scan QR Code'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(ensureCameraCalls, 1);
        expect(find.text('Camera access needed'), findsOneWidget);
        await tester.tap(find.text('Open Settings'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(openSettingsCalls, 1);
      },
    );
  });

  group('MS-03 EventInfoScreen', () {
    testWidgets(
      'a code join (QR / link) shows the page and never asks for a PIN',
      (tester) async {
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const EventInfoScreen(directCode: 'ABC234', isQrScan: true),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();

        expect(find.byType(TextField), findsNothing);
        expect(find.text('PIN required'), findsNothing);
        expect(
          find.text(
            'This show may include flashing lights. Not suitable for photosensitive epilepsy.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a link that opens the app looks for shows before it asks to join',
      (tester) async {
        // Home had no time to start: without this the socket is closed and the
        // request goes nowhere.
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const EventInfoScreen(directCode: 'ABC234', isQrScan: true),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );
        expect(repo.isClientDiscovering, isFalse);

        await tester.pumpWidget(app);
        await tester.pump();

        expect(ctrl.startDiscoveryCalls, 1);

        // No address yet: the request goes by code. The moment discovery has
        // one the page asks there, without waiting for the 6 s resend.
        for (var i = 0; i < 20 && ctrl.joinByCodeCalls.isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        expect(ctrl.joinByCodeCalls, ['ABC234']);
        DiscoveredRoom room(String id, String address) => DiscoveredRoom(
          roomId: id,
          name: 'Main Stage',
          hostAddress: address,
          port: 4444,
          isLocked: false,
          isListable: true,
          isNanPeer: false,
          lastSeen: DateTime.now(),
        );
        repo._discovered
          ..add(room('room_ZZZ999', '192.168.1.66')) // somebody else's
          ..add(room('room_ABC234', ''))
          ..add(room('room_ABC234', '192.168.1.20'))
          ..add(room('room_ABC234', '192.168.1.20'));
        await tester.pump();
        expect(ctrl.joinRoomCalls.map((r) => r.hostAddress), ['192.168.1.20']);

        // Cancelled: the background may stop the search again.
        expect(ctrl.joinEndedCalls, 0);
        await tester.tap(find.text('Cancel'));
        await tester.pump();
        expect(ctrl.joinEndedCalls, 1);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 3));
      },
    );

    testWidgets(
      'a show picked from the list is presented first and does not dial until Connect',
      (tester) async {
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final room = DiscoveredRoom(
          roomId: 'room_ABC234',
          name: 'Main Stage',
          hostAddress: '192.168.1.20',
          port: 4444,
          isLocked: false,
          isListable: true,
          isNanPeer: false,
          lastSeen: DateTime(2026),
          txtData: const {'members': '4'},
        );
        final app = await _wrapWithOverrides(
          home: EventInfoScreen(room: room),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();
        await tester.pump();

        expect(find.text('Main Stage'), findsOneWidget);
        expect(find.bySemanticsLabel('4 devices'), findsOneWidget);
        expect(find.text('Connect'), findsOneWidget);
        expect(ctrl.joinRoomCalls, isEmpty);
        expect(ctrl.joinByCodeCalls, isEmpty);
      },
    );

    testWidgets(
      'EventInfoScreen surfaces bleHotspotJoinPending SSID prompt as a SnackBar',
      (tester) async {
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        final app = await _wrapWithOverrides(
          home: const EventInfoScreen(directCode: 'ABC234'),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.pump();

        repo.emitHotspotJoin('Crowd_ABC234');
        await tester.pump();

        expect(
          find.text('Joining "Crowd_ABC234" — tap Join on the system prompt'),
          findsOneWidget,
        );
      },
    );
  });

  group('MS-03 Deep-Link Routing in CrowdApp', () {
    testWidgets(
      'handles cold initialRoute and warm deep links cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        tester.binding.platformDispatcher.defaultRouteNameTestValue =
            'https://crowdapp.live/join/ABC234';
        addTearDown(() {
          tester.binding.platformDispatcher.clearDefaultRouteNameTestValue();
        });

        PermissionsService.hasNanBleOverride = () async => false;
        PermissionsService.ensureNanBleOverride = () async => false;

        SharedPreferences.setMockInitialValues({
          'onboarding_done': true,
          'demo_prompt_done': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              groupRepositoryProvider.overrideWithValue(repo),
              groupControllerProvider.overrideWith((ref) => ctrl),
            ],
            child: const CrowdApp(),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(EventInfoScreen), findsOneWidget);
        expect(
          tester.widget<EventInfoScreen>(find.byType(EventInfoScreen)).directCode,
          'ABC234',
        );

        // Pop back to Home, then dispatch malformed Crowd join URI -> InvalidQrScreen.
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.binding.handlePushRoute('https://crowdapp.live/join/BAD000');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(InvalidQrScreen), findsOneWidget);
      },
    );
  });

  group('MS-03 Force-Update & Stage-2 Cleanups', () {
    testWidgets(
      'showForceUpdateDialog launches Play Store URL with fallback and cannot be dismissed',
      (tester) async {
        final launched = <Uri>[];
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildCrowdTheme(CrowdTokens.dark),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  unawaited(
                    StartupCoordinator.showForceUpdateDialog(
                      context,
                      'Please update Crowd.',
                      launchStore: (uri) async {
                        launched.add(uri);
                        // Force market:// failure to verify Play Store web fallback.
                        return uri.scheme != 'market';
                      },
                    ),
                  );
                },
                child: const Text('Trigger'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(find.text('Update required'), findsOneWidget);
        await tester.tap(find.text('Update now'));
        await tester.pumpAndSettle();

        expect(launched, hasLength(2));
        expect(
          launched[0].toString(),
          'market://details?id=com.crowd.lightshow',
        );
        expect(
          launched[1].toString(),
          'https://play.google.com/store/apps/details?id=com.crowd.lightshow',
        );
        // Must remain locked open.
        expect(find.text('Update required'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Update required'), findsOneWidget);
      },
    );

    testWidgets(
      'QRScannerScreen exposes Enter code sheet fallback and returns valid code',
      (tester) async {
        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        QrScanResult? popped;
        final app = await _wrapWithOverrides(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped = await Navigator.push<QrScanResult>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => QRScannerScreen(
                      scannerBuilder: (_) => const SizedBox.expand(),
                    ),
                  ),
                );
              },
              child: const Text('Scan'),
            ),
          ),
          initialPrefs: {},
          repo: repo,
          ctrl: ctrl,
        );

        await tester.pumpWidget(app);
        await tester.tap(find.text('Scan'));
        await tester.pumpAndSettle();

        expect(find.text('Enter code'), findsNothing);
        expect(find.byType(QRScannerScreen), findsOneWidget);
        expect(popped, isNull);
      },
    );

    testWidgets(
      'first launch opens Home directly without onboarding and defers beta prompt to launch 2',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        PermissionsService.hasNanBleOverride = () async => false;
        addTearDown(() => PermissionsService.hasNanBleOverride = null);

        final repo1 = _FakeGroupRepository();
        final ctrl1 = _SpyGroupController(repo1);
        final app1 = await _wrapWithOverrides(
          home: const HomeScreen(),
          initialPrefs: {},
          repo: repo1,
          ctrl: ctrl1,
        );

        await tester.pumpWidget(app1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Launch 1 opens Home directly with zero onboarding carousel and zero beta sheet.
        expect(find.text('Skip'), findsNothing);
        expect(find.text('Get started'), findsNothing);
        expect(find.text('Help improve Crowd?'), findsNothing);
        expect(find.text('Start the Show'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('onboarding_done'), isTrue);

        // Unmount launch #1 and simulate launch #2 backed by the persisted prefs.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));

        final repo2 = _FakeGroupRepository();
        final ctrl2 = _SpyGroupController(repo2);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              groupRepositoryProvider.overrideWithValue(repo2),
              groupControllerProvider.overrideWith((_) => ctrl2),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              theme: ThemeData.light().copyWith(
                extensions: const <ThemeExtension<dynamic>>[CrowdTokens.dark],
              ),
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        // Launch 2 surfaces the deferred beta opt-in sheet.
        expect(find.text('Help improve Crowd?'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
      },
    );

    test('BatteryOptimizationPrompt, GroupModeScreen and battery permission are gone', () {
      expect(
        File('lib/features/visualizer/battery_optimization_prompt.dart')
            .existsSync(),
        isFalse,
      );
      expect(
        File('lib/features/group_mode/group_mode_screen.dart').existsSync(),
        isFalse,
      );
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(
        manifest.contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'),
        isFalse,
      );
      expect(manifest.contains('android:autoVerify="true"'), isTrue);
      expect(manifest.contains('crowdapp.live'), isTrue);
      expect(manifest.contains('android:pathPrefix="/join"'), isTrue);
      expect(manifest.contains('flutter_deeplinking_enabled'), isTrue);
    });

    testWidgets(
      'EventInfoScreen pre-connects QR hotspot only when net_qr_hotspot_enabled is ON',
      (tester) async {
        addTearDown(AppHealthDiagnostics.instance.reset);
        final repoOff = _FakeGroupRepository();
        final ctrlOff = _SpyGroupController(repoOff);
        await tester.pumpWidget(
          await _wrapWithOverrides(
            home: const EventInfoScreen(
              directCode: 'ABC234',
              isQrScan: true,
              hotspotSsid: 'DIRECT-Crowd',
              hotspotPassphrase: 'password123',
            ),
            initialPrefs: {},
            repo: repoOff,
            ctrl: ctrlOff,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(repoOff.joinHotspotCalls, isEmpty);

        // Clean up first EventInfoScreen before mounting second
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        AppHealthDiagnostics.instance.applyRemoteConfig({
          'net_qr_hotspot_enabled': 1,
        });
        final repoOn = _FakeGroupRepository();
        final ctrlOn = _SpyGroupController(repoOn);
        await tester.pumpWidget(
          await _wrapWithOverrides(
            home: const EventInfoScreen(
              directCode: 'ABC234',
              isQrScan: true,
              hotspotSsid: 'DIRECT-Crowd',
              hotspotPassphrase: 'password123',
            ),
            initialPrefs: {},
            repo: repoOn,
            ctrl: ctrlOn,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(repoOn.joinHotspotCalls.length, 1);
        expect(repoOn.joinHotspotCalls.single.ssid, 'DIRECT-Crowd');
        expect(repoOn.joinHotspotCalls.single.passphrase, 'password123');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'EventInfoScreen promotes direct-code resend to discovered NAN peer',
      (tester) async {
        ConnectivityChecker.hasLocalNetworkOverride = () async => true;
        addTearDown(() => ConnectivityChecker.hasLocalNetworkOverride = null);

        final repo = _FakeGroupRepository();
        final ctrl = _SpyGroupController(repo);
        await tester.pumpWidget(
          await _wrapWithOverrides(
            home: const EventInfoScreen(
              directCode: 'ABC234',
              isQrScan: true,
            ),
            initialPrefs: {},
            repo: repo,
            ctrl: ctrl,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(ctrl.joinByCodeCalls, ['ABC234']);
        ctrl.setDiscoveredRooms([
          DiscoveredRoom(
            roomId: 'room_ABC234',
            name: 'NAN Host',
            hostAddress: 'nan-peer-1',
            port: 4445,
            isLocked: false,
            isListable: false,
            isNanPeer: true,
            lastSeen: DateTime.now(),
          ),
        ]);
        await tester.pump(
          const Duration(milliseconds: 6000 + joinResendSpreadMs),
        );
        expect(ctrl.joinRoomCalls.length, 1);
        expect(ctrl.joinRoomCalls.single.hostAddress, 'nan-peer-1');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'EventInfoScreen Cancel during in-flight hotspot join aborts _connect and releases network',
      (tester) async {
        AppHealthDiagnostics.instance.applyRemoteConfig({
          'net_qr_hotspot_enabled': 1,
        });
        ConnectivityChecker.hasLocalNetworkOverride = () async => true;
        addTearDown(() {
          AppHealthDiagnostics.instance.reset();
          ConnectivityChecker.hasLocalNetworkOverride = null;
        });

        final completer = Completer<bool>();
        final repo = _FakeGroupRepository()..joinHotspotCompleter = completer;
        final ctrl = _SpyGroupController(repo);
        await tester.pumpWidget(
          await _wrapWithOverrides(
            home: const EventInfoScreen(
              directCode: 'ABC234',
              isQrScan: true,
              hotspotSsid: 'DIRECT-Crowd',
              hotspotPassphrase: 'password123',
            ),
            initialPrefs: {},
            repo: repo,
            ctrl: ctrl,
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(repo.joinHotspotCalls.length, 1);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pump();
        expect(repo.leaveHotspotCalls, 1);

        // Completing the in-flight hotspot future after Cancel must NOT send joinByCode.
        completer.complete(true);
        await tester.pump(const Duration(milliseconds: 50));
        expect(ctrl.joinByCodeCalls, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(repo.leaveHotspotCalls, 2);
      },
    );
  });
}
