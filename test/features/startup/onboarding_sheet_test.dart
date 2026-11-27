import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/startup/onboarding_sheet.dart';
import 'package:crowd/l10n/app_localizations.dart';

/// The 2-slide first-launch flow guards the mandatory photosensitivity ack and
/// offers an optional Skip for mic permission once acknowledged.
void main() {
  Future<({bool Function() done, int Function() micAsks})> open(
    WidgetTester tester, {
    bool micGranted = true,
  }) async {
    var finished = false;
    var micAsks = 0;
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
              await OnboardingSheet.show(
                context,
                askMic: (_) async {
                  micAsks++;
                  return micGranted;
                },
              );
              finished = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (done: () => finished, micAsks: () => micAsks);
  }

  testWidgets('back does not leave slide 1', (tester) async {
    final r = await open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsOneWidget);
    expect(r.done(), isFalse);
  });

  testWidgets('mic and skip stay gated until photosensitivity ack is ticked', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Slide 2 unticked: neither Grant nor Skip leaves onboarding.
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsOneWidget);
    expect(r.done(), isFalse);

    // Back from slide 2 returns to slide 1, not out.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bright flashing lights. I’m okay with that.'));
    await tester.pump();
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsNothing);
    expect(r.done(), isTrue);
    expect(r.micAsks(), 1);
  });

  testWidgets('skip finishes slide 2 without asking for mic once acked', (
    tester,
  ) async {
    final r = await open(tester);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bright flashing lights. I’m okay with that.'));
    await tester.pump();
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingSheet), findsNothing);
    expect(r.done(), isTrue);
    expect(r.micAsks(), 0);
  });
}
