// issue-179: faults a phone would hit that the suite never walked.
import 'dart:io';

import 'package:crowd/core/analytics.dart';
import 'package:crowd/core/permissions_service.dart';
import 'package:crowd/core/supabase_service.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a new show waits until the last one has closed', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Text('setup')),
    );
    Route<void> show(String name) =>
        MaterialPageRoute<void>(builder: (_) => Text(name));

    pushShow(nav.currentState!, show('first'));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pump(const Duration(milliseconds: 50)); // still closing
    pushShow(nav.currentState!, show('too early'));
    await tester.pumpAndSettle();
    expect(find.text('too early'), findsNothing);
    expect(find.text('setup'), findsOneWidget);

    pushShow(nav.currentState!, show('second'));
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);
    // A show opened over a running one (invite link) still works.
    pushShow(nav.currentState!, show('third'));
    await tester.pumpAndSettle();
    expect(find.text('third'), findsOneWidget);
  });

  test('mic and camera are asked for also after "permanently denied"', () async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      // 4 = permanentlyDenied, 1 = granted.
      if (call.method == 'checkPermissionStatus') return 4;
      return {for (final p in call.arguments as List) p as int: 1};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await PermissionsService.ensureMic(), isTrue);
    expect(await PermissionsService.ensureCamera(), isTrue);
  });

  test('feedback to a server that never answers fails, not hangs', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((_) {}); // accepts and stays silent
    SupabaseService.debugClient = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
    );
    SupabaseService.setTelemetryOptIn(false);
    final before = SupabaseService.feedbackTimeout;
    SupabaseService.feedbackTimeout = const Duration(milliseconds: 300);
    addTearDown(() async {
      SupabaseService.feedbackTimeout = before;
      SupabaseService.debugClient = null;
      await server.close(force: true);
    });

    final sent = await SupabaseService.sendFeedback(
      message: 'hello there',
      appVersion: '1.0.0',
    ).timeout(const Duration(seconds: 5));
    expect(sent, isFalse);
  });

  test('delete my data also forgets what the phone remembers', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'recent_rooms_v1': '[]',
      'session_event_name': 'Ana 30',
      'device_avatar_uuid': 'x',
      'dsp_device_overrides_v2': '{"a":1}',
      'dsp_device_stats_v1': '{}',
      'settings_show': '{}',
    });
    final dir = Directory.systemTemp.createTempSync('crowd_del');
    final logs = Directory.systemTemp.createTempSync('crowd_logs');
    for (final name in ['trace_1.jsonl', 'probe_out.jsonl', 'mine.txt']) {
      File('${dir.path}/$name').writeAsStringSync('x');
    }
    SupabaseService.debugDiagnosticsDirOverride = dir;
    SupabaseService.debugShowLogsDirOverride = logs;
    Analytics.debugResetHook = () async {};
    Analytics.debugOptOutHook = () async {};
    addTearDown(() {
      SupabaseService.debugDiagnosticsDirOverride = null;
      SupabaseService.debugShowLogsDirOverride = null;
      Analytics.debugResetHook = null;
      Analytics.debugOptOutHook = null;
      dir.deleteSync(recursive: true);
      logs.deleteSync(recursive: true);
    });

    expect(
      await SupabaseService.deleteAllDeviceData(debugDeleteRpc: (_) async {}),
      isTrue,
    );
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().intersection({
        'recent_rooms_v1',
        'session_event_name',
        'device_avatar_uuid',
        'dsp_device_overrides_v2',
        'dsp_device_stats_v1',
      }),
      isEmpty,
    );
    expect(prefs.getString('settings_show'), '{}'); // a setting, not data
    expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['mine.txt']);
  });

  // No Swift or Kotlin runs here: hold the two native lines in place.
  test('native: Bluetooth speaker stays, muted volumes are persisted', () {
    final swift = File('ios/Runner/AudioReactivePlugin.swift').readAsStringSync();
    expect(
      swift,
      contains('[.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])\n'
          '            try session.setActive(true)'),
    );
    final kotlin = File(
      'android/app/src/main/kotlin/com/crowd/lightshow/DeviceStatePlugin.kt',
    ).readAsStringSync();
    expect(kotlin, contains('KEY_SAVED_RING'));
    expect(kotlin, isNot(contains('savedRingVolume')));
  });
}
