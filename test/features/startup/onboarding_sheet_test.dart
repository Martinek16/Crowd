import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/app/app.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/startup/onboarding_sheet.dart';
import 'package:crowd/features/startup/startup_screen.dart';
import 'package:crowd/l10n/app_localizations.dart';

/// The 3-slide first-launch flow is fast, swipeable, 100% JIT on permissions,
/// and surfaces a non-blocking photosensitivity notice on the final slide.
void main() {
  Future<bool Function()> open(
    WidgetTester tester, {
    bool disableAnimations = false,
  }) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        theme: ThemeData.dark().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.dark],
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(390, 844),
            disableAnimations: disableAnimations,
          ),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await OnboardingSheet.show(context);
                finished = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => finished;
  }

  testWidgets('back does not leave slide 1', (tester) async {
    final done = await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsOneWidget);
    expect(done(), isFalse);
  });

  testWidgets('3 slides advance cleanly and Get started exits on slide 3', (
    tester,
  ) async {
    final done = await open(tester);

    // Slide 1: Continue + Skip visible
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    // Advance to slide 2
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sync with'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    // Back from slide 2 returns to slide 1
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.textContaining('Feel the Music'), findsOneWidget);

    // Advance to slide 2 and slide 3
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Slide 3: non-blocking photosensitivity note + Get started primary CTA
    expect(find.text("Let's go."), findsOneWidget);
    expect(
      find.text(
        'Bright flashing lights — take care if you are sensitive to light.',
      ),
      findsOneWidget,
    );
    expect(find.text('Get started'), findsOneWidget);

    // Tap Get started -> exits immediately without gating on checkbox or mic OS prompt
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsNothing);
    expect(done(), isTrue);
  });

  testWidgets('skip exits immediately from slide 1 without friction', (
    tester,
  ) async {
    final done = await open(tester);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingSheet), findsNothing);
    expect(done(), isTrue);
  });

  testWidgets('StartupCoordinator persists onboarding_done on completion', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        theme: ThemeData.light().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => StartupCoordinator.maybeShowOnboarding(context),
            child: const Text('launch'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('launch'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_done'), isTrue);
  });

  testWidgets('disableAnimations jumps pages cleanly', (tester) async {
    final done = await open(tester, disableAnimations: true);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sync with'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(done(), isTrue);
  });

  testWidgets('CrowdApp resolves OS preferred locale list and falls back to en', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'onboarding_done': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: const CrowdApp(),
      ),
    );
    await tester.pump();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final resolve = app.localeListResolutionCallback!;

    // Secondary OS locale match (e.g. Bosnian phone with Croatian fallback) -> 'hr'
    expect(
      resolve(
        const [Locale('bs'), Locale('hr'), Locale('en')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'hr',
    );
    // Primary Slovenian locale -> 'sl'
    expect(
      resolve(
        const [Locale('sl', 'SI'), Locale('en')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'sl',
    );
    // Unsupported languages fall back to 'en'
    expect(
      resolve(
        const [Locale('ja'), Locale('ko')],
        AppLocalizations.supportedLocales,
      )?.languageCode,
      'en',
    );
  });
}
