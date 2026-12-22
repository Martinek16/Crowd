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

  test('device counts use the Slovenian and Croatian plural forms', () {
    final sl = lookupAppLocalizations(const Locale('sl'));
    final hr = lookupAppLocalizations(const Locale('hr'));
    expect(
      [1, 2, 3, 4, 5, 101, 102, 103].map(sl.homeNearbyPhones),
      [
        '1 naprava',
        '2 napravi',
        '3 naprave',
        '4 naprave',
        '5 naprav',
        '101 naprava',
        '102 napravi',
        '103 naprave',
      ],
    );
    expect(
      [1, 3, 11, 21].map(hr.homeNearbyPhones),
      ['1 uređaj', '3 uređaja', '11 uređaja', '21 uređaj'],
    );
  });

  testWidgets('Slovenian is not the English copy', (tester) async {
    await tester.pumpWidget(_app(const Locale('sl'), AudioStatusKind.silent));
    await tester.pumpAndSettle();
    expect(find.text('No audio detected'), findsNothing);
    expect(find.text('Ni zvoka'), findsOneWidget);
  });
}
