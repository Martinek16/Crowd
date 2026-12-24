// The wide painted brightness for a host that is alone, and the hand-over to
// and from guests (issue-177). Panel x paint gain is the light given off; the
// phone itself is mocked, so this says nothing about how a real panel looks.
import 'dart:io';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/core/binary_protocol.dart';
import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/visualizer/visualizer_painter.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _dir = '/tmp/crowd_wide_light_test';
double _panel = -1;
int? _sent; // byte 76 of the last sync tick
int _members = 1;

class _Repo extends GroupRepository {
  _Repo(super.transport, super.wifiAware, super.ble);

  @override
  int get memberCount => _members;

  @override
  void sendSyncPacket(BinaryPacket packet) {
    if (packet.type == PacketType.syncTick) _sent = packet.payload[76];
  }
}

void _mockPhone(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  void mock(String name, Object? Function(MethodCall) reply) {
    final channel = MethodChannel(name);
    messenger.setMockMethodCallHandler(channel, (c) async => reply(c));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  // A busy microphone: the controller then plays its demo beat.
  mock('crowd/audio_reactive', (c) {
    if (c.method == 'start') throw PlatformException(code: 'busy');
    return null;
  });
  mock('crowd/audio_reactive_stream', (c) => null);
  mock('com.crowd.lightshow/platform', (c) => null);
  mock('flutter.baseflow.com/permissions/methods', (c) => 1);
  mock('plugins.flutter.io/path_provider', (c) => _dir);
  messenger.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (_) async =>
        const StandardMessageCodec().encodeMessage(<Object?>[null]),
  );
  mock('github.com/aaassseee/screen_brightness', (c) {
    final args = c.arguments;
    if (c.method.startsWith('setApplication') && args is Map) {
      _panel = (args['brightness'] as num).toDouble();
    }
    return null;
  });
}

typedef _Frame = ({double panel, double gain, double sent});

Future<List<_Frame>> _run(WidgetTester tester, int seconds) async {
  final frames = <_Frame>[];
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    final painter = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<VisualizerPainter>()
        .first;
    frames.add((
      panel: _panel,
      gain: painter.dimGain,
      sent: (_sent ?? 0) / 255,
    ));
  }
  return frames;
}

Future<void> _open(WidgetTester tester, {required int members}) async {
  _members = members;
  _panel = -1;
  _sent = null;
  _mockPhone(tester);
  final marker = File('$_dir/probe_on')
    ..createSync(recursive: true)
    ..writeAsStringSync('sst_enabled=1\nube_enabled=1\n');
  addTearDown(marker.deleteSync);
  SharedPreferences.setMockInitialValues(<String, Object>{
    'visualizer_intro_host_shown': true,
  });
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      groupRepositoryProvider.overrideWith((ref) => _Repo(
            ref.watch(udpTransportProvider),
            ref.watch(wifiAwareChannelProvider),
            ref.watch(bleChannelProvider),
          )),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildCrowdTheme(CrowdTokens.dark),
      home: const VisualizerScreen(role: VisualizerRole.host),
    ),
  ));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (i % 10 == 0) await tester.runAsync(() => Future<void>.value());
  }
}

/// Largest step of the light between two frames 100 ms apart.
double _worstStep(List<_Frame> frames) {
  var worst = 0.0;
  for (var i = 1; i < frames.length; i++) {
    final d = (frames[i].panel * frames[i].gain -
            frames[i - 1].panel * frames[i - 1].gain)
        .abs();
    if (d > worst) worst = d;
  }
  return worst;
}

void main() {
  testWidgets('a host that opens alone paints, and a guest joining or leaving '
      'neither moves the panel nor jumps the light', (tester) async {
    await _open(tester, members: 1);
    final alone = (await _run(tester, 12)).last;
    expect(alone.gain, lessThan(0.99), reason: 'painted');
    expect(alone.panel, greaterThan(0.6), reason: 'panel stays up');
    // What is sent is a panel number, not the painted value.
    expect(alone.sent, inInclusiveRange(0.15, 0.75));

    _members = 2;
    final joined = await _run(tester, 8);
    expect(joined.first.sent, closeTo(alone.sent, 0.02));
    // The number sent alone is the one a group gets for the same music.
    expect(alone.sent, closeTo(joined.last.sent, 0.02));
    expect(joined.last.panel, alone.panel);
    expect(joined.last.panel * joined.last.gain,
        closeTo(joined.last.sent, 0.02),
        reason: 'the light of the number the guests follow');
    expect(_worstStep([alone, ...joined]), lessThan(0.08));

    _members = 1;
    final left = await _run(tester, 8);
    expect(left.first.sent, closeTo(joined.last.sent, 0.02));
    expect(left.last.panel, alone.panel);
    expect(_worstStep([joined.last, ...left]), lessThan(0.08));
    await _close(tester);
  });

  testWidgets('a show that opens with guests stays on the panel number',
      (tester) async {
    await _open(tester, members: 2);
    final group = await _run(tester, 10);
    _members = 1;
    final after = await _run(tester, 6);
    for (final f in [...group.skip(30), ...after]) {
      expect(f.gain, greaterThan(0.99), reason: 'nothing painted');
      expect(f.panel, lessThan(0.75));
    }
    await _close(tester);
  });
}
