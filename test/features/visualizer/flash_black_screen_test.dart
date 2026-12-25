// Flash keeps the whole screen pure black (owner, 2026-12-22), not just the
// effect's canvas: no banner, hint or badge may light a pixel while the show
// runs. Only the double tap shows the status, and a guest that lost its host
// is told so (owner, 2026-12-25).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/audio/grid_descriptor.dart';
import 'package:crowd/audio/session_clock.dart';
import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/core/udp_transport.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/features/visualizer/show_status_overlay.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

var _micBusy = false;
var _hasTorch = false;
final _torch = <bool>[];
var _slow = false;
final _panel = <double>[];
final _shot = GlobalKey();

void _mockPhone(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  void mock(String name, Object? Function(MethodCall) reply) {
    final channel = MethodChannel(name);
    messenger.setMockMethodCallHandler(channel, (c) async => reply(c));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  mock('crowd/audio_reactive', (c) {
    if (c.method == 'start' && _micBusy) {
      throw PlatformException(code: 'busy', message: 'mic busy');
    }
    return null;
  });
  mock('crowd/audio_reactive_stream', (c) => null);
  mock(
    'com.crowd.lightshow/platform',
    (c) {
      if (c.method == 'setTorch') _torch.add(c.arguments['enabled'] as bool);
      if (c.method == 'hasTorch') return _hasTorch;
      return _slow ? Future<Object?>.delayed(const Duration(seconds: 1)) : null;
    },
  );
  mock('flutter.baseflow.com/permissions/methods', (c) => 1);
  mock('plugins.flutter.io/path_provider', (c) => '/tmp/crowd_flash_test');
  messenger.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
  );
  mock('github.com/aaassseee/screen_brightness', (c) {
    final args = c.arguments;
    if (c.method.startsWith('setApplication') && args is Map) {
      _panel.add((args['brightness'] as num).toDouble());
    }
    return null;
  });
}

Future<void> _settle(WidgetTester tester, [int seconds = 1]) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (i % 10 == 0) await tester.runAsync(() => Future<void>.value());
  }
}

/// Number of pixels of the whole screen that are not pure black.
Future<int> _litPixels(WidgetTester tester) async {
  final boundary =
      _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final p = data!.buffer.asUint8List();
    var lit = 0;
    for (var i = 0; i < p.length; i += 4) {
      if (p[i] != 0 || p[i + 1] != 0 || p[i + 2] != 0) lit++;
    }
    image.dispose();
    return lit;
  }))!;
}

/// The room's network: hands the screen the packets of the other phone.
class _Udp extends Fake implements UdpTransport {
  final _packets = StreamController<BinaryPacket>.broadcast(sync: true);
  bool _running = false;
  int _seq = 0;
  final sent = <BinaryPacket>[];

  @override
  Stream<BinaryPacket> get packets => _packets.stream;
  @override
  bool get isRunning => _running;
  @override
  Future<void> startHost(int port) async => _running = true;
  @override
  Future<void> startClient({int port = 4444}) async => _running = true;
  @override
  Future<void> stop() async => _running = false;
  @override
  void send(BinaryPacket packet, InternetAddress address, int port) {}
  @override
  void sendBytes(Uint8List bytes, InternetAddress address, int port) =>
      sent.add(BinaryPacket.fromBytes(bytes)!);

  void receive(PacketType type, Uint8List payload) => _packets.add(
    BinaryPacket(
      type: type,
      sequence: ++_seq,
      payload: payload,
      sourceAddress: '192.168.1.20',
      sourcePort: 4444,
    ),
  );

  /// The host's beat packet, with its light on or off.
  void tick({required bool light}) => receive(
    PacketType.syncTick,
    Uint8List(77)
      ..[61] = 4
      ..[75] = encodeSyncTickByte75(
        showingA: light,
        torchOn: light,
        torchStateValid: true,
      ),
  );
}

Widget _app(
  SharedPreferences prefs, [
  VisualizerRole role = VisualizerRole.host,
  _Udp? udp,
  GroupSession? session,
]) => RepaintBoundary(
  key: _shot,
  child: ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      if (udp != null) udpTransportProvider.overrideWithValue(udp),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildCrowdTheme(CrowdTokens.dark),
      home: VisualizerScreen(role: role, session: session),
    ),
  ),
);

void main() {
  testWidgets('the Flash screen is pure black, also when the mic fails',
      (tester) async {
    _micBusy = false;
    _panel.clear();
    _mockPhone(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'visualizer_intro_host_shown': true,
      AppStateNotifier.showSettingsKey: jsonEncode({
        'style': EffectStyle.flash.index,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs));

    // Show start (where the gesture hint used to sit), then steady running.
    for (var second = 1; second <= 12; second++) {
      await _settle(tester);
      expect(await _litPixels(tester), 0, reason: 'second $second');
    }

    // Another app takes the microphone: the audio banner used to appear.
    _micBusy = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    for (var second = 1; second <= 8; second++) {
      await _settle(tester);
      expect(await _litPixels(tester), 0, reason: 'mic busy, second $second');
    }

    // Leaving the app and coming back keeps the panel at minimum.
    _micBusy = false;
    _panel.clear();
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _settle(tester, 2);
    expect(await _litPixels(tester), 0, reason: 'after resume');
    expect(_panel, isNotEmpty);
    expect(_panel.where((v) => v != 0), isEmpty, reason: 'panel: $_panel');

    // The double tap is the one thing that shows something.
    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(400, 300));
    await _settle(tester);
    expect(find.byType(ShowStatusOverlay), findsOneWidget);
    // This mocked phone has no flashlight: the status says so.
    expect(find.text('No flashlight on this device'), findsOneWidget);
    expect(await _litPixels(tester), greaterThan(0));

    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester, 10);
  });

  testWidgets('with the shared engine on, Flash switches the light, not the '
      'screen', (tester) async {
    _micBusy = true; // the controller then plays its demo beat
    _hasTorch = true;
    _torch.clear();
    _mockPhone(tester);
    // The switches of the live row (48), through the debug-only override file.
    final marker = File('/tmp/crowd_flash_test/probe_on')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        [
          'sst_enabled=1',
          'tempo_sure_enabled=1',
          'fe_steady_pace=1',
          'fe_basic_cadence=1',
          'fe_bc_drop_on=1',
          'fe_no_pulse_off=1',
          'fe_punch=0',
        ].join('\n'),
      );
    addTearDown(marker.deleteSync);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'visualizer_intro_host_shown': true,
      AppStateNotifier.showSettingsKey: jsonEncode({
        'style': EffectStyle.flash.index,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs));
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      if (i % 20 == 19) expect(await _litPixels(tester), 0);
    }
    expect(_torch, containsAllInOrder([true, false, true, false]));
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
  });

  // Comfort mode (owner 2026-12-22): Flash stays Flash, alone, hosting and as a
  // guest; only the light slows down to one change per two seconds.
  for (final role in VisualizerRole.values) {
    testWidgets('comfort mode: Flash stays black and blinks slowly, '
        '${role.name}', (tester) async {
    _micBusy = true; // the controller then plays its demo beat
    _hasTorch = true;
    _torch.clear();
    _mockPhone(tester);
    // The switches of the live row (48), through the debug-only override file.
    final marker = File('/tmp/crowd_flash_test/probe_on')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        [
          'sst_enabled=1',
          'tempo_sure_enabled=1',
          'fe_steady_pace=1',
          'fe_basic_cadence=1',
          'fe_bc_drop_on=1',
          'fe_no_pulse_off=1',
          'fe_punch=0',
        ].join('\n'),
      );
    addTearDown(marker.deleteSync);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'visualizer_intro_host_shown': true,
      'visualizer_intro_client_shown': true,
      'visualizer_intro_solo_shown': true,
      carefulModeKey: true,
      AppStateNotifier.showSettingsKey: jsonEncode({
        'style': EffectStyle.flash.index,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, role));
    final changes = <int>[]; // session-clock time of every switch
    var seen = 0;
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      for (; seen < _torch.length; seen++) {
        changes.add(SessionClock.nowMs);
      }
      // A guest with no host shows the waiting message, not the show.
      if (i % 30 == 29 && role != VisualizerRole.client) {
        expect(await _litPixels(tester), 0);
      }
    }
    final styles = tester
        .state<ConsumerState>(find.byType(VisualizerScreen))
        .ref
        .read(appStateProvider)
        .settings
        .style;
    expect(styles, EffectStyle.flash);
    // A guest follows the host's light, and there is no host here.
    if (role != VisualizerRole.client) {
      expect(_torch, containsAllInOrder([true, false]));
    }
    for (var i = 1; i < changes.length; i++) {
      // 200 ms of slack for the test's own sampling.
      expect(changes[i] - changes[i - 1], greaterThan(1800), reason: '$_torch');
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
  });
  }

  testWidgets('the Flash screen stays black at every heat level',
      (tester) async {
    _micBusy = true; // the controller then plays its demo beat
    _hasTorch = true;
    _mockPhone(tester);
    var thermal = 'nominal';
    const channel = MethodChannel('crowd/device_state');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (c) async => c.method == 'getDeviceState'
            ? <String, Object>{'batteryLevel': 1.0, 'thermalState': thermal}
            : null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    for (thermal in ['nominal', 'fair', 'serious', 'critical']) {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'visualizer_intro_host_shown': true,
        AppStateNotifier.showSettingsKey: jsonEncode({
          'style': EffectStyle.flash.index,
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(_app(prefs, VisualizerRole.solo));
      for (var second = 1; second <= 4; second++) {
        await _settle(tester);
        expect(await _litPixels(tester), 0, reason: '$thermal, $second s');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, 10);
    }
  });

  testWidgets('a waiting Flash guest has a black screen behind the words',
      (tester) async {
    _micBusy = false;
    _mockPhone(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'visualizer_intro_guest_shown': true,
      AppStateNotifier.showSettingsKey: jsonEncode({
        'style': EffectStyle.flash.index,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, VisualizerRole.client));
    await _settle(tester, 3);
    final boundary =
        _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final corner = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List().sublist(0, 3);
    });
    expect(corner, [0, 0, 0]);
    // Only the words and the Exit button are lit.
    expect(await _litPixels(tester), lessThan(800 * 600 ~/ 20));
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester, 12);
  });

  group('a Flash guest', () {
    Future<_Udp> open(
      WidgetTester tester, {
      required bool comfort,
      GroupSession? session,
    }) async {
      _micBusy = false;
      _hasTorch = true;
      _torch.clear();
      _mockPhone(tester);
      final marker = File('/tmp/crowd_flash_test/probe_on')
        ..createSync(recursive: true)
        ..writeAsStringSync('fe_torch_sync=1\nfe_punch=0');
      addTearDown(marker.deleteSync);
      SharedPreferences.setMockInitialValues(<String, Object>{
        'visualizer_intro_guest_shown': true,
        carefulModeKey: comfort,
        AppStateNotifier.showSettingsKey: jsonEncode({
          'style': EffectStyle.flash.index,
        }),
      });
      final prefs = await SharedPreferences.getInstance();
      final udp = _Udp();
      await tester.pumpWidget(_app(prefs, VisualizerRole.client, udp, session));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      return udp;
    }

    /// The host's packets for [ms] of real time, its light on or off.
    Future<void> hear(WidgetTester tester, _Udp udp, bool light, int ms) async {
      for (var t = 0; t < ms; t += 50) {
        udp.tick(light: light);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _settle(tester, 12);
    }

    for (final comfort in [false, true]) {
      testWidgets('goes dark when the host vanishes, and follows it again when '
          'it is back${comfort ? ', comfort mode' : ''}', (tester) async {
        final udp = await open(tester, comfort: comfort);
        udp.receive(PacketType.showPhase, Uint8List.fromList([1, 0]));
        await hear(tester, udp, false, 500);
        await hear(tester, udp, true, 1000);
        expect(_torch.last, isTrue, reason: 'the guest has the host\'s light');

        // Nothing more is heard. A lost packet or two changes nothing.
        await _settle(tester, 4);
        expect(_torch.last, isTrue);
        expect(await _litPixels(tester), 0);
        while (_torch.last) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        // The words come up slowly, on black.
        final words = find.ancestor(
          of: find.text('Host disconnected'),
          matching: find.byType(FadeTransition),
        );
        double shown() =>
            tester.widget<FadeTransition>(words.first).opacity.value;
        var last = shown();
        expect(last, lessThan(0.2));
        for (var i = 0; i < 11; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(shown() - last, inInclusiveRange(0, 0.15));
          last = shown();
        }
        expect(last, 1);
        final lit = await _litPixels(tester);
        expect(lit, inExclusiveRange(0, 800 * 600 ~/ 20));

        // Back with its light on: the words go, the light follows. In comfort
        // mode after up to 2.75 s: the effect's own gap, then CalmTorch's 2 s.
        await hear(tester, udp, true, comfort ? 3500 : 1500);
        expect(_torch.last, isTrue);
        expect(await _litPixels(tester), 0);

        // Gone once more and back in the same moment: the flash gap holds.
        while (_torch.last) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final before = _torch.length;
        await hear(tester, udp, true, 100);
        expect(_torch.sublist(before), everyElement(isFalse));
        await close(tester);
      });
    }

    testWidgets('keeps asking for a host that was away for minutes',
        (tester) async {
      final udp = await open(
        tester,
        comfort: false,
        session: GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.client,
          eventCode: 'ABC234',
          eventName: 'Rooftop',
          isPublic: true,
          isLocked: false,
        ),
      );
      udp.receive(PacketType.showPhase, Uint8List.fromList([1, 0]));
      await hear(tester, udp, false, 500);
      await _settle(tester, 150);
      expect(find.text('Host not found'), findsOneWidget);

      udp.sent.clear();
      await _settle(tester, 40);
      expect(
        udp.sent.where((p) => p.type == PacketType.joinRequest),
        isNotEmpty,
      );
      await hear(tester, udp, false, 500);
      expect(find.text('Host not found'), findsNothing);
      await close(tester);
    });

    testWidgets('stops asking a host that ended its show', (tester) async {
      final udp = await open(
        tester,
        comfort: false,
        session: GroupSession(
          roomId: 'room_ABC234',
          role: VisualizerRole.client,
          eventCode: 'ABC234',
          eventName: 'Rooftop',
          isPublic: true,
          isLocked: false,
        ),
      );
      udp.receive(PacketType.showPhase, Uint8List.fromList([2, 0]));
      await _settle(tester, 165);
      udp.sent.clear();
      await _settle(tester, 40);
      expect(udp.sent.where((p) => p.type == PacketType.joinRequest), isEmpty);
      await close(tester);
    });

    testWidgets('goes dark when the host leaves the show but keeps the room',
        (tester) async {
      final udp = await open(tester, comfort: false);
      udp.receive(PacketType.showPhase, Uint8List.fromList([1, 0]));
      await hear(tester, udp, false, 500);
      await hear(tester, udp, true, 1000);
      expect(_torch.last, isTrue);
      udp.receive(PacketType.showPhase, Uint8List.fromList([3, 0]));
      for (var s = 0; s < 8; s++) {
        udp.receive(PacketType.heartbeat, Uint8List(0));
        await _settle(tester);
        expect(_torch.last, isFalse, reason: 'second $s');
      }
      await close(tester);
    });
  });

  testWidgets('leaving while the light is on does not relight it',
      (tester) async {
    _micBusy = true;
    _hasTorch = true;
    _torch.clear();
    _mockPhone(tester);
    SharedPreferences.setMockInitialValues(<String, Object>{
      'visualizer_intro_host_shown': true,
      carefulModeKey: true,
      AppStateNotifier.showSettingsKey: jsonEncode({
        'style': EffectStyle.flash.index,
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final udp = _Udp();
    await tester.pumpWidget(_app(prefs, VisualizerRole.host, udp));
    Future<void> step() async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }

    for (var i = 0; i < 80 && !(_torch.isNotEmpty && _torch.last); i++) {
      await step();
    }
    expect(_torch.last, isTrue);
    _slow = true; // the platform takes its time while the show closes
    addTearDown(() => _slow = false);
    final before = _torch.length;
    await tester.binding.handlePopRoute();
    await step();
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 40; i++) {
      await step();
    }
    final after = _torch.sublist(before);
    expect(after, isNotEmpty);
    expect(after, everyElement(isFalse));
    // The guests hear "paused" last, and no beat after it.
    bool tick(BinaryPacket p) => p.type == PacketType.syncTick;
    final paused = udp.sent.indexWhere(
      (p) => p.type == PacketType.showPhase && p.payload[0] == 3,
    );
    expect(udp.sent.take(paused).where(tick), isNotEmpty);
    expect(udp.sent.skip(paused).where(tick), isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester, 12);
  });
}
