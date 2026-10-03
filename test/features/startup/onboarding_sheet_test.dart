import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/features/startup/onboarding_sheet.dart';
import 'package:crowd/l10n/app_localizations.dart';

/// The first-launch slides guard the photosensitivity ack. These try to get
/// past it without ticking the box.
void main() {
  Future<({bool Function() done, int Function() micAsks})> open(
    WidgetTester tester, {
    bool soundStep = false,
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
                soundStep: soundStep,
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
    await tester.tap(find.text('Allow microphone'));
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
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingSheet), findsNothing);
    expect(r.done(), isTrue);
    expect(r.micAsks(), 1);
  });

  Future<void> toMicAndAllow(WidgetTester tester) async {
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bright flashing lights. I’m okay with that.'));
    await tester.pump();
    await tester.tap(find.text('Allow microphone'));
    await tester.pumpAndSettle();
  }

  testWidgets('with the sound step, the mic leads to it and Skip leaves', (
    tester,
  ) async {
    final r = await open(tester, soundStep: true);
    await toMicAndAllow(tester);

    // The sound step is an offer: Measure and Skip, and Skip finishes.
    expect(find.text('Measure'), findsOneWidget);
    expect(r.done(), isFalse);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(r.done(), isTrue);
  });

  testWidgets('a denied mic skips the sound step', (tester) async {
    final r = await open(tester, soundStep: true, micGranted: false);
    await toMicAndAllow(tester);
    // Measuring needs the mic: nothing to offer, so the slides end.
    expect(find.text('Measure'), findsNothing);
    expect(r.done(), isTrue);
  });
}
