import 'package:crowd/features/visualizer/visualizer_intro_overlay.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// issue-92: the first-launch carousel is gone, so the show's first-run intro
// is the only place a solo/host user sees the flashing-lights notice and the
// mic privacy line. These tests pin that it stays there.

Widget _app(
  Locale locale, {
  required bool isHost,
  VoidCallback? onDismiss,
  double textScale = 1.0,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: VisualizerIntroOverlay(
          isHost: isHost,
          onDismiss: onDismiss ?? () {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('host/solo sees the flash notice and the mic note in every '
      'locale', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      await tester.pumpWidget(_app(locale, isHost: true));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.introFlashNotice),
        findsOneWidget,
        reason: '$locale flash notice',
      );
      expect(
        find.text(l10n.introMicNote),
        findsOneWidget,
        reason: '$locale mic note',
      );
      expect(find.text(l10n.introHostTitle), findsOneWidget);
      expect(find.text(l10n.introTapExit), findsOneWidget);
    }
  });

  testWidgets('guest sees the flash notice but not the mic note (guests do '
      'not capture audio)', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      await tester.pumpWidget(_app(locale, isHost: false));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.introFlashNotice),
        findsOneWidget,
        reason: '$locale flash notice',
      );
      expect(
        find.text(l10n.introMicNote),
        findsNothing,
        reason: '$locale mic note',
      );
      expect(find.text(l10n.introGuestTitle), findsOneWidget);
    }
  });

  testWidgets('notes are non-blocking: one tap anywhere dismisses', (
    tester,
  ) async {
    var dismissed = 0;
    await tester.pumpWidget(
      _app(const Locale('en'), isHost: true, onDismiss: () => dismissed++),
    );
    await tester.pumpAndSettle();
    final l10n = lookupAppLocalizations(const Locale('en'));
    await tester.tap(find.text(l10n.introFlashNotice));
    expect(dismissed, 1);
  });

  testWidgets(
    'longest locale at 2.0x text on a small phone does not overflow',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final locale in AppLocalizations.supportedLocales) {
        await tester.pumpWidget(_app(locale, isHost: true, textScale: 2.0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$locale');
      }
    },
  );
}
