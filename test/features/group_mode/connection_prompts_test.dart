// issue-110: the Do Not Disturb question is asked at most once, never when
// the guidance flag is off, and never when access is already granted.

import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/core/app_health_diagnostics.dart';
import 'package:crowd/features/group_mode/connection_plan.dart';
import 'package:crowd/features/group_mode/connection_prompts.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/platform/channels/device_state_channel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Dnd extends DeviceStateChannel {
  _Dnd({this.granted = false});
  final bool granted;
  int requests = 0;
  @override
  Future<bool> hasDndPermission() async => granted;
  @override
  Future<void> requestDndAccess() async => requests++;
}

Widget _app(void Function(BuildContext) onTap) => MaterialApp(
  theme: ThemeData.light(
    useMaterial3: true,
  ).copyWith(extensions: const [CrowdTokens.light]),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => onTap(context),
          child: const Text('go'),
        ),
      ),
    ),
  ),
);

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  tearDown(() => AppHealthDiagnostics.instance.reset());

  testWidgets('flag off: nothing is asked, nothing is stored', (tester) async {
    final dnd = _Dnd();
    await tester.pumpWidget(
      _app(
        (c) =>
            maybeAskDoNotDisturb(c, prefs: prefs, channel: dnd, isIos: false),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('No interruptions during the show'), findsNothing);
    expect(shouldAskDnd(prefs), isTrue);
  });

  testWidgets('Android: Allow opens the system list; asked only once', (
    tester,
  ) async {
    AppHealthDiagnostics.instance.connGuidanceEnabled = true;
    final dnd = _Dnd();
    await tester.pumpWidget(
      _app(
        (c) =>
            maybeAskDoNotDisturb(c, prefs: prefs, channel: dnd, isIos: false),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('No interruptions during the show'), findsOneWidget);
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    expect(dnd.requests, 1);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('No interruptions during the show'), findsNothing);
    expect(dnd.requests, 1);
  });

  testWidgets('Android: "Not now" is remembered too', (tester) async {
    AppHealthDiagnostics.instance.connGuidanceEnabled = true;
    final dnd = _Dnd();
    await tester.pumpWidget(
      _app(
        (c) =>
            maybeAskDoNotDisturb(c, prefs: prefs, channel: dnd, isIos: false),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(dnd.requests, 0);
    expect(shouldAskDnd(prefs), isFalse);
  });

  testWidgets('Android with access already granted: never asks', (
    tester,
  ) async {
    AppHealthDiagnostics.instance.connGuidanceEnabled = true;
    final dnd = _Dnd(granted: true);
    await tester.pumpWidget(
      _app(
        (c) =>
            maybeAskDoNotDisturb(c, prefs: prefs, channel: dnd, isIos: false),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('No interruptions during the show'), findsNothing);
    expect(shouldAskDnd(prefs), isFalse);
  });

  testWidgets('iOS: a one-button tip, no system call', (tester) async {
    AppHealthDiagnostics.instance.connGuidanceEnabled = true;
    final dnd = _Dnd();
    await tester.pumpWidget(
      _app(
        (c) => maybeAskDoNotDisturb(c, prefs: prefs, channel: dnd, isIos: true),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Do Not Disturb'), findsOneWidget);
    expect(find.text('Not now'), findsNothing);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(dnd.requests, 0);
  });

  testWidgets('the "join one network" fix has a single button', (tester) async {
    await tester.pumpWidget(
      _app((c) => showConnectionFixDialog(c, ConnFix.joinSameNetwork)),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text("Phones can't see each other yet"), findsOneWidget);
    expect(find.text('Got it'), findsOneWidget);
    expect(find.text('Not now'), findsNothing);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text("Phones can't see each other yet"), findsNothing);
  });

  testWidgets('ConnFix.none shows nothing', (tester) async {
    await tester.pumpWidget(
      _app((c) => showConnectionFixDialog(c, ConnFix.none)),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });
}
