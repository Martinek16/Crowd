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
      final reasons = {
        AudioStatusKind.permissionPermanentlyDenied: l10n.visNoAudioBlocked,
        AudioStatusKind.permissionDenied: l10n.visNoAudioPermission,
        AudioStatusKind.backendFailed: l10n.visNoAudioMicBusy,
        AudioStatusKind.silent: l10n.visNoAudioPlayMusic,
      };
      for (final MapEntry(key: status, value: reason) in reasons.entries) {
        await tester.pumpWidget(_app(locale, status));
        await tester.pumpAndSettle();
        expect(find.text(l10n.visNoAudio), findsOneWidget);
        expect(find.text(reason), findsOneWidget, reason: '$locale $status');
        expect(find.text(l10n.visNoAudioTapHide), findsOneWidget);
      }
    }
  });

  testWidgets('Slovenian is not the English copy', (tester) async {
    await tester.pumpWidget(_app(const Locale('sl'), AudioStatusKind.silent));
    await tester.pumpAndSettle();
    expect(find.text('No audio detected'), findsNothing);
    expect(find.text('Ni zvoka'), findsOneWidget);
  });
}
