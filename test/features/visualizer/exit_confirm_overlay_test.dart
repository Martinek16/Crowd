import 'package:crowd/features/visualizer/exit_confirm_overlay.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int exits;
  late int dismissals;

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double textScale = 1.0,
  }) async {
    exits = 0;
    dismissals = 0;
    final l10n = lookupAppLocalizations(locale);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: ExitConfirmOverlay(
              title: l10n.visExitAgain,
              hint: l10n.visExitWait,
              edgeWidth: 24,
              onExit: () => exits++,
              onDismiss: () => dismissals++,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> arm(WidgetTester tester) =>
      tester.pump(ExitConfirmOverlay.armDelay);

  const middle = Offset(400, 300);

  testWidgets('one tap anywhere after the arm delay exits', (tester) async {
    await pump(tester);
    await arm(tester);
    await tester.tapAt(const Offset(100, 500));
    expect(exits, 1);
  });

  testWidgets('a burst of taps never runs through', (tester) async {
    await pump(tester);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 150));
      await tester.tapAt(middle);
    }
    expect(exits, 0);
    // A pause, then one deliberate tap.
    await arm(tester);
    await tester.tapAt(middle);
    expect(exits, 1);
  });

  testWidgets('a finger resting through the timeout does not exit', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 3800));
    final finger = await tester.startGesture(middle);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const SizedBox.shrink());
    await finger.up();
    expect(dismissals, 1);
    expect(exits, 0);
  });

  testWidgets('a slower impatient tapper still gets out', (tester) async {
    await pump(tester);
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tapAt(middle);
    }
    expect(exits, 1);
  });

  testWidgets('doing nothing dismisses it without exiting', (tester) async {
    await pump(tester);
    await tester.pump(ExitConfirmOverlay.timeout);
    expect(dismissals, 1);
    expect(exits, 0);
  });

  testWidgets('long press, swipe, second finger and edge do not exit', (
    tester,
  ) async {
    await pump(tester);
    await arm(tester);

    final held = await tester.startGesture(middle);
    await tester.pump(const Duration(milliseconds: 500));
    await held.up();

    await tester.dragFrom(middle, const Offset(80, 0));

    final resting = await tester.startGesture(const Offset(200, 200));
    await tester.tapAt(middle);
    await resting.up();

    await tester.tapAt(const Offset(10, 300));

    expect(exits, 0);
  });

  testWidgets('fits a small screen with huge text in every locale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await pump(tester, locale: locale, textScale: 3);
      expect(tester.takeException(), isNull, reason: '$locale');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
