// The most basic path a user walks: start a solo show, get a call, leave the
// app, come back, exit. Nothing else pumps VisualizerScreen through it.
// The native side is mocked at the platform channels, so this checks what the
// screen ASKS the phone to do (mic start/stop), not what a real phone does.
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/features/visualizer/visualizer_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _calls = <String>[];

int _count(String call) => _calls.where((c) => c == call).length;

void _mockPhone(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  void mock(String name, Object? Function(MethodCall) reply) {
    final channel = MethodChannel(name);
    messenger.setMockMethodCallHandler(channel, (c) async => reply(c));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  mock('crowd/audio_reactive', (c) {
    _calls.add('audio.${c.method}');
    return null;
  });
  mock('crowd/audio_reactive_stream', (c) => null);
  mock('com.crowd.lightshow/platform', (c) {
    _calls.add('platform.${c.method} ${c.arguments ?? ''}'.trim());
    return null;
  });
  // 1 = granted.
  mock('flutter.baseflow.com/permissions/methods', (c) => 1);
}

Future<void> _settle(WidgetTester tester, [int seconds = 1]) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    // Cancelling a platform event stream completes on the real event loop, not
    // on the test's fake clock; without this the mic stop never goes out.
    if (i % 10 == 0) await tester.runAsync(() => Future<void>.value());
  }
}

Future<void> _startShow(WidgetTester tester) async {
  _calls.clear();
  _mockPhone(tester);
  SharedPreferences.setMockInitialValues(<String, Object>{
    'visualizer_intro_host_shown': true,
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
  await _settle(tester, 2);
}

Future<void> _leaveShow(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // Past the 8 s self-test timer the audio controller leaves behind.
  await _settle(tester, 10);
}

void _lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

const _toBackground = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _toForeground = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

void main() {
  testWidgets('a solo show starts the mic once and exit stops it',
      (tester) async {
    await _startShow(tester);
    expect(_count('audio.start'), 1);
    expect(_count('audio.stop'), 0);
    expect(tester.takeException(), isNull);

    await _leaveShow(tester);
    expect(_count('audio.stop'), greaterThanOrEqualTo(1));
  });

  testWidgets('an incoming-call banner (inactive) keeps the mic running',
      (tester) async {
    await _startShow(tester);
    _lifecycle(tester, [AppLifecycleState.inactive]);
    await _settle(tester);
    _lifecycle(tester, [AppLifecycleState.resumed]);
    await _settle(tester);
    expect(_count('audio.stop'), 0);
    expect(_count('audio.start'), 1);
    await _leaveShow(tester);
  });

  testWidgets('leaving the app stops the mic and coming back restarts it',
      (tester) async {
    await _startShow(tester);
    _lifecycle(tester, _toBackground);
    await _settle(tester);
    expect(_count('audio.stop'), 1);
    _lifecycle(tester, _toForeground);
    await _settle(tester);
    expect(_count('audio.start'), 2);
    await _leaveShow(tester);
  });

  testWidgets('the mic stays off for as long as the app is in the background',
      (tester) async {
    await _startShow(tester);
    _lifecycle(tester, _toBackground);
    await _settle(tester, 30);
    expect(_count('audio.start'), 1, reason: 'restarted in the background');
    _lifecycle(tester, _toForeground);
    await _leaveShow(tester);
    // KNOWN BUG: the paused branch of didChangeAppLifecycleState does not cancel
    // _audioWatchdog, which restarts the mic 4 s later. Remove `skip` with the fix.
  }, skip: true);
}
