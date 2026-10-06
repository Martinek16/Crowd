import 'package:crowd/features/visualizer/audio_status_banner.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Locale locale, AudioStatusKind status) => MaterialApp(
  locale: locale,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: AudioStatusBanner(status: status),
);

void main() {
  testWidgets('every locale shows its own copy for every status', (
    tester,
  ) async {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      // Reason, and the hint naming what a tap on that status does.
      final copy = {
        AudioStatusKind.permissionPermanentlyDenied: (
          l10n.visNoAudioBlocked,
          l10n.visNoAudioTapSettings,
        ),
        AudioStatusKind.permissionDenied: (
          l10n.visNoAudioPermission,
          l10n.visNoAudioTapAllow,
        ),
        AudioStatusKind.backendFailed: (
          l10n.visNoAudioMicBusy,
          l10n.visNoAudioTapRetry,
        ),
        AudioStatusKind.silent: (
          l10n.visNoAudioPlayMusic,
          l10n.visNoAudioTapHide,
        ),
      };
      for (final MapEntry(key: status, value: (reason, hint))
          in copy.entries) {
        await tester.pumpWidget(_app(locale, status));
        await tester.pumpAndSettle();
        expect(find.text(l10n.visNoAudio), findsOneWidget);
        expect(find.text(reason), findsOneWidget, reason: '$locale $status');
        expect(find.text(hint), findsOneWidget, reason: '$locale $status');
      }
    }
  });

  test('phone counts use the Slovenian and Croatian plural forms', () {
    final sl = lookupAppLocalizations(const Locale('sl'));
    final hr = lookupAppLocalizations(const Locale('hr'));
    expect(
      [1, 2, 3, 4, 5, 101, 102, 103].map(sl.homeNearbyPhones),
      [
        '1 telefon',
        '2 telefona',
        '3 telefoni',
        '4 telefoni',
        '5 telefonov',
        '101 telefon',
        '102 telefona',
        '103 telefoni',
      ],
    );
    expect(
      [1, 3, 11, 21].map(hr.homeNearbyPhones),
      ['1 telefon', '3 telefona', '11 telefona', '21 telefon'],
    );
  });

  testWidgets('Slovenian is not the English copy', (tester) async {
    await tester.pumpWidget(_app(const Locale('sl'), AudioStatusKind.silent));
    await tester.pumpAndSettle();
    expect(find.text('No audio detected'), findsNothing);
    expect(find.text('Ni zvoka'), findsOneWidget);
  });
}
