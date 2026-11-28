import 'package:crowd/common/crowd_error_surface.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CrowdErrorSurface renders standalone above MaterialApp',
      (tester) async {
    await tester.pumpWidget(
      const CrowdErrorSurface(showDebugDetails: false),
    );
    expect(find.byType(CrowdErrorSurface), findsOneWidget);
    expect(find.text('Something stopped'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CrowdErrorSurface hides raw exception in release mode',
      (tester) async {
    final details = FlutterErrorDetails(
      exception: StateError('SecretException: token=abc123'),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light(useMaterial3: true).copyWith(
          extensions: const [CrowdTokens.light],
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: CrowdErrorSurface(details: details, showDebugDetails: false),
      ),
    );

    expect(find.text('Something stopped'), findsOneWidget);
    expect(find.textContaining('SecretException'), findsNothing);
    expect(find.text('An error occurred'), findsNothing);
  });

  testWidgets('CrowdErrorSurface shows compact summary only when debug enabled',
      (tester) async {
    final details = FlutterErrorDetails(
      exception: StateError('DebugLayoutDetail'),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          extensions: const [CrowdTokens.dark],
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: CrowdErrorSurface(details: details, showDebugDetails: true),
      ),
    );

    expect(find.textContaining('DebugLayoutDetail'), findsOneWidget);
  });

  testWidgets(
      'CrowdErrorSurface fits 320px width at 2.0x text scale across 9 locales',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.reset());

    for (final locale in AppLocalizations.supportedLocales) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(
            locale: locale,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.light(useMaterial3: true).copyWith(
              extensions: const [CrowdTokens.light],
            ),
            home: CrowdErrorSurface(
              details: FlutterErrorDetails(exception: StateError('err')),
              showDebugDetails: true,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull, reason: 'locale ${locale.languageCode}');
    }
  });
}
