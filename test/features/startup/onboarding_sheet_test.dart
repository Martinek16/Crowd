import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/startup/onboarding_sheet.dart';
import 'package:crowd/l10n/app_localizations.dart';

/// The first-launch slides guard the photosensitivity ack. These try to get
/// past it without ticking the box.
void main() {
  Future<({bool Function() done})> open(WidgetTester tester) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        theme: ThemeData.dark().copyWith(
          extensions: const <ThemeExtension<dynamic>>[CrowdTokens.dark],
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              await OnboardingSheet.show(context);
              finished = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (done: () => finished);
  }

  testWidgets('back does not leave the slides', (tester) async {
    final r = await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsOneWidget);
    expect(r.done(), isFalse);
  });

  testWidgets('the mic button stays dead until the ack is ticked', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Last slide, box unticked: the button does nothing.
    await tester.tap(find.text('Grant mic access'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsOneWidget);

    // Back from the last slide goes one slide back, not out.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bright flashing lights. I’m okay with that.'));
    await tester.pump();
    await tester.tap(find.text('Grant mic access'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsNothing);
    expect(r.done(), isTrue);
  });
}
