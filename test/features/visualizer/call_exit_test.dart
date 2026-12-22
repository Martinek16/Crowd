import 'dart:async';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/visualizer/call_watch.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('an accepted call closes the show screen and stops the mic',
      (tester) async {
    CallWatch.debugForceEnabled = true;
    addTearDown(() => CallWatch.debugForceEnabled = false);
    var inCall = false, micStops = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    void mock(String name, Object? Function(MethodCall) reply) {
      final channel = MethodChannel(name);
      messenger.setMockMethodCallHandler(channel, (c) async => reply(c));
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    mock('crowd/audio_reactive', (c) {
      if (c.method == 'stop') micStops++;
      return null;
    });
    mock('crowd/audio_reactive_stream', (c) => null);
    mock('crowd/device_state',
        (c) => c.method == 'isInCall' ? inCall : null);
    mock('com.crowd.lightshow/platform', (c) => null);
    mock('flutter.baseflow.com/permissions/methods', (c) => 1);
    mock('plugins.flutter.io/path_provider', (c) => '/tmp/crowd_call_test');
    mock('github.com/aaassseee/screen_brightness', (c) => null);
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
      (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(
        SystemChannels.platform, null));
    SharedPreferences.setMockInitialValues(
        <String, Object>{'visualizer_intro_host_shown': true});
    final prefs = await SharedPreferences.getInstance();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        navigatorKey: navigator,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildCrowdTheme(CrowdTokens.dark),
        home: const SizedBox(),
      ),
    ));
    Future<void> settle(int seconds) async {
      for (var i = 0; i < seconds * 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (i % 10 == 0) await tester.runAsync(() => Future<void>.value());
      }
    }

    unawaited(navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const VisualizerScreen())));
    await settle(3);
    expect(find.byType(VisualizerScreen), findsOneWidget);

    inCall = true;
    await settle(10);
    expect(find.byType(VisualizerScreen), findsNothing);
    expect(micStops, greaterThanOrEqualTo(1));
  });

  testWidgets('only a call that connects during the show ends it',
      (tester) async {
    var inCall = false, ended = 0;
    final watch =
        CallWatch(isInCall: () async => inCall, onCall: () => ended++);
    addTearDown(watch.stop);
    Future<void> seconds(int n) => tester.pump(Duration(seconds: n));

    // Off without the flag.
    watch.applyRemoteConfig(const {});
    await seconds(1);
    inCall = true;
    await seconds(3);
    expect(ended, 0);

    // Already on a call when the show starts: left alone.
    watch.applyRemoteConfig(const {'call_exit_enabled': 1});
    await seconds(3);
    expect(ended, 0);

    // Hung up, then a new call is accepted: the show ends once.
    inCall = false;
    await seconds(2);
    expect(ended, 0);
    inCall = true;
    await seconds(5);
    expect(ended, 1);
  });

  testWidgets('switched off again, a call changes nothing', (tester) async {
    var inCall = false, ended = 0;
    final watch =
        CallWatch(isInCall: () async => inCall, onCall: () => ended++);
    watch.applyRemoteConfig(const {'call_exit_enabled': 1});
    await tester.pump(const Duration(seconds: 2));
    watch.applyRemoteConfig(const {'call_exit_enabled': 0});
    inCall = true;
    await tester.pump(const Duration(seconds: 3));
    expect(ended, 0);
  });
}
