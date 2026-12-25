// Home keeps looking for shows under every page opened from it, the running
// show included. When the app goes to the background it must stop looking, but
// it must not end a room this phone hosts or joined.
//
// Real HomeScreen, GroupController and GroupRepository; only the radios are fake.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/connectivity_checker.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/domain/models/wifi_aware_state.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/features/group_mode/group_state.dart';
import 'package:crowd/features/home/home_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/ble_channel.dart';
import 'package:crowd/platform/channels/wifi_aware_channel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Udp extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  int starts = 0;
  final sent = <(BinaryPacket, String)>[];

  @override
  Stream<BinaryPacket> get packets => _packets.stream;
  @override
  bool get isRunning => _running;
  @override
  Future<void> startHost(int port) async {
    starts++;
    _running = true;
  }

  @override
  Future<void> startClient({int port = 4444}) async {
    starts++;
    _running = true;
  }

  @override
  Future<void> stop() async => _running = false;
  @override
  void send(BinaryPacket packet, InternetAddress address, int port) =>
      sendBytes(packet.toBytes(), address, port);
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) {
    if (_running) sent.add((BinaryPacket.fromBytes(bytes)!, address.address));
  }

  void receive(BinaryPacket p) {
    if (_running) _packets.add(p);
  }

  Iterable<String> to(PacketType t) =>
      sent.where((s) => s.$1.type == t).map((s) => s.$2);
}

class _Wifi extends Fake implements WifiAwareChannel {
  final data = StreamController<Map<dynamic, dynamic>>.broadcast(sync: true);
  int browses = 0;

  @override
  Stream<Map<dynamic, dynamic>> get nanDataStream => data.stream;
  @override
  Stream<WifiAwareState> get stateChanges => const Stream.empty();
  @override
  Future<bool> isSupported() async => false;
  @override
  Future<bool> isAvailable() async => false;
  @override
  Future<void> stop() async {}
  @override
  Future<bool> startMdnsHost({required String serviceInfo}) async => true;
  @override
  Future<bool> startMdnsBrowse() async {
    browses++;
    return true;
  }
}

class _Ble extends Fake implements BleChannel {
  bool scanning = false;

  @override
  Stream<BleHotspotInfo> get hotspotDiscovered => const Stream.empty();
  @override
  Stream<BleIosHostInfo> get iosHostDiscovered => const Stream.empty();
  @override
  Future<bool> startScanning() async => scanning = true;
  @override
  Future<void> stopScanning() async => scanning = false;
  @override
  Future<void> leaveNetwork() async {}
}

const _hostIp = '192.168.1.20';

void main() {
  late _Udp udp;
  late _Wifi wifi;
  late _Ble ble;
  late GroupRepository repo;
  late GroupController ctrl;
  late GlobalKey<NavigatorState> navigator;

  setUp(() {
    PermissionsService.resetTestOverrides();
    PermissionsService.hasNanBleOverride = () async => true;
  });
  tearDown(PermissionsService.resetTestOverrides);

  /// Lets work that waits on real futures finish, at most 20 rounds.
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 20 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The same with nothing to wait for: whatever was going to happen, has.
  Future<void> settle(WidgetTester tester) async {
    var rounds = 0;
    await until(tester, () => rounds++ > 5);
  }

  /// Home is open and looking for shows.
  Future<void> openHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    udp = _Udp();
    wifi = _Wifi();
    ble = _Ble();
    navigator = GlobalKey<NavigatorState>();
    repo = GroupRepository(
      udp,
      wifi,
      ble,
      lanDirectEnabled: () => true,
      localLanIpv4: () async => '192.168.1.31',
      subnetBroadcasts: () async => const [],
      rejoinDelayMs: () => 0,
    );
    ctrl = GroupController(repo);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          groupRepositoryProvider.overrideWithValue(repo),
          groupControllerProvider.overrideWith((ref) => ctrl),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildCrowdTheme(CrowdTokens.dark),
          home: const HomeScreen(),
        ),
      ),
    );
    await until(tester, () => repo.isClientDiscovering && ble.scanning);
    expect(repo.isClientDiscovering, isTrue, reason: 'Home looks for shows');
    expect(ble.scanning, isTrue);
  }

  /// The show, on top of Home.
  Future<void> openShow(WidgetTester tester) async {
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> go(WidgetTester tester, List<AppLifecycleState> states) async {
    for (final s in states) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> toBackground(WidgetTester t) => go(t, [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);
  Future<void> toForeground(WidgetTester t) => go(t, [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(repo.stop());
    await settle(tester);
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets(
    'no room: the background stops the search, the return resumes it',
    (tester) async {
      await openHome(tester);
      await toBackground(tester);
      await settle(tester);
      expect(repo.isClientDiscovering, isFalse);
      expect(ble.scanning, isFalse);
      expect(udp.isRunning, isFalse);

      await toForeground(tester);
      await until(tester, () => repo.isClientDiscovering && ble.scanning);
      expect(repo.isClientDiscovering, isTrue);
      expect(ble.scanning, isTrue);
      await close(tester);
    },
  );

  testWidgets('with no network the join card says what to do', (tester) async {
    ConnectivityChecker.hasLocalNetworkOverride = () async => false;
    addTearDown(() => ConnectivityChecker.hasLocalNetworkOverride = null);
    await openHome(tester);
    await settle(tester);
    expect(find.text('Turn on Wi-Fi to find shows'), findsOneWidget);
    await close(tester);
  });

  testWidgets('a host that switches apps keeps its room and its guests', (
    tester,
  ) async {
    await openHome(tester);
    unawaited(
      ctrl.startHosting(
        GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.host,
          eventCode: 'ABC234',
          eventName: 'Rooftop',
          isPublic: true,
          isLocked: false,
        ),
      ),
    );
    await until(
      tester,
      () => ctrl.state.status == GroupConnectionStatus.connected,
    );
    await openShow(tester);
    udp.receive(
      BinaryPacket(
        type: PacketType.joinRequest,
        payload: utf8.encode(jsonEncode({'eventCode': 'ABC234'})),
        sourceAddress: '192.168.1.40',
        sourcePort: 4444,
      ),
    );
    await tester.pump();
    expect(repo.memberCount, 2);
    udp.sent.clear();

    await toBackground(tester);
    await settle(tester);
    expect(udp.to(PacketType.showPhase), isEmpty, reason: 'no "show ended"');
    expect(udp.isRunning, isTrue);

    await toForeground(tester);
    repo.sendSyncPacket(
      BinaryPacket(type: PacketType.syncTick, payload: Uint8List(103)),
    );
    expect(udp.to(PacketType.syncTick), contains('192.168.1.40'));
    expect(repo.memberCount, 2);
    expect(ctrl.state.role, VisualizerRole.host);

    // iOS takes the socket of a suspended app away, and the page over Home may
    // be Setup, not the show: every return opens a new one.
    for (var i = 0; i < 2; i++) {
      await settle(tester);
      final before = udp.starts;
      await toBackground(tester);
      await toForeground(tester);
      await settle(tester);
      expect(udp.starts, before + 1);
      expect(repo.memberCount, 2);
    }
    // A notification pulled down is no reason to.
    final before = udp.starts;
    await go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await settle(tester);
    expect(udp.starts, before);
    await close(tester);
  });

  testWidgets('a join that came to nothing does not keep the search on', (
    tester,
  ) async {
    await openHome(tester);
    ctrl.joinByCode('ABC234');
    ctrl.joinEnded(); // cancelled, refused or never answered
    await toBackground(tester);
    await settle(tester);
    expect(udp.isRunning, isFalse);
    expect(repo.isClientDiscovering, isFalse);
    await close(tester);
  });

  testWidgets('a guest that switches apps still knows its host', (
    tester,
  ) async {
    await openHome(tester);
    ctrl.joinByCode('ABC234');
    udp.receive(
      BinaryPacket(
        type: PacketType.joinAck,
        payload: utf8.encode(jsonEncode({'roomId': 'room_ABC234'})),
        sourceAddress: _hostIp,
        sourcePort: 4444,
      ),
    );
    await openShow(tester);

    await toBackground(tester);
    await settle(tester);
    expect(ble.scanning, isFalse, reason: 'a guest does not search either');
    expect(repo.isClientDiscovering, isFalse);

    // Back on screen, as the show does it: new socket, then ask again.
    await toForeground(tester);
    var ready = false;
    unawaited(repo.restartClientTransport().then((_) => ready = true));
    await until(tester, () => ready && repo.isClientDiscovering);
    udp.sent.clear();
    repo.sendRejoinRequest('ABC234');
    await tester.pump();
    expect(udp.to(PacketType.joinRequest), contains(_hostIp));
    expect(repo.isClientDiscovering, isTrue, reason: 'the host may have moved');
    await close(tester);
  });
}
