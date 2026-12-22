// A hot phone must not light the rear torch. The same 6 s of a steady kick run
// twice through the whole screen: a cool phone flashes (so the test can see the
// torch at all), a hot one never does. Flash runs on the real clock, so the
// frames are paced in real time.
import 'dart:convert';

import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Torch-on requests sent to the phone during [seconds] of a 120 BPM kick.
Future<int> _torchOns(WidgetTester tester, String thermal,
    {int seconds = 6}) async {
  var ons = 0;
  MockStreamHandlerEventSink? mic;
  final messenger = tester.binding.defaultBinaryMessenger;
  void mock(String name, Object? Function(MethodCall) reply) {
    final channel = MethodChannel(name);
    messenger.setMockMethodCallHandler(channel, (c) async => reply(c));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  mock('crowd/audio_reactive', (c) => null);
  mock('crowd/device_state', (c) {
    if (c.method != 'getDeviceState') return null;
    return {'batteryLevel': 1.0, 'thermalState': thermal};
  });
  mock('com.crowd.lightshow/platform', (c) {
    final args = c.arguments;
    if (c.method == 'setTorch' && args is Map && args['enabled'] == true) ons++;
    if (c.method == 'setTorchLevel') ons++;
    return null;
  });
  mock('flutter.baseflow.com/permissions/methods', (c) => 1);
  mock('plugins.flutter.io/path_provider', (c) => '/tmp/crowd_heat_test');
  mock('github.com/aaassseee/screen_brightness', (c) => null);
  messenger.setMockMessageHandler(
    'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
    (_) async => const StandardMessageCodec().encodeMessage(<Object?>[null]),
  );
  const stream = EventChannel('crowd/audio_reactive_stream');
  messenger.setMockStreamHandler(
      stream, MockStreamHandler.inline(onListen: (_, sink) {
    mic = sink;
  }));
  addTearDown(() => messenger.setMockStreamHandler(stream, null));

  SharedPreferences.setMockInitialValues(<String, Object>{
    'visualizer_intro_host_shown': true,
    AppStateNotifier.showSettingsKey:
        jsonEncode({'style': EffectStyle.flash.index}),
  });
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildCrowdTheme(CrowdTokens.dark),
      home: const VisualizerScreen(),
    ),
  ));
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (i % 5 == 0) await tester.runAsync(() => Future<void>.value());
  }

  final clock = Stopwatch()..start();
  while (clock.elapsedMilliseconds < seconds * 1000) {
    final t = clock.elapsedMilliseconds;
    final kick = t % 500 < 60;
    final v = kick ? 0.8 : 0.1;
    mic?.success({
      'type': 'features',
      't': 1000 + t,
      'env': v,
      'onset': kick ? 0.8 : 0.0,
      'bands': [v, v * .6, v * .3, v * .2],
      'rms': v * .4,
      'peak': v,
    });
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpWidget(const SizedBox.shrink());
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (i % 10 == 0) await tester.runAsync(() => Future<void>.value());
  }
  return ons;
}

void main() {
  testWidgets('a cool phone flashes the torch', (tester) async {
    expect(await _torchOns(tester, 'nominal'), greaterThan(0));
  });

  testWidgets('a warm phone still flashes the torch', (tester) async {
    expect(await _torchOns(tester, 'serious'), greaterThan(0));
  });

  testWidgets('a critically hot phone never lights the torch', (tester) async {
    expect(await _torchOns(tester, 'critical'), 0);
  });
}
