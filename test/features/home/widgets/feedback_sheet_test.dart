import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:crowd/features/home/widgets/feedback_sheet.dart';

// Pushes the form onto a route so Navigator.pop works in tests, and pins the
// locale to English so the assertions can read the copy.
Widget _makeTestApp(FeedbackForm form) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (ctx) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(
            ctx,
          ).push(MaterialPageRoute(builder: (_) => Scaffold(body: form))),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  group('FeedbackForm', () {
    // ── Initial state ──────────────────────────────────────────────────────

    testWidgets('Send button disabled when text field is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => true,
          ),
        ),
      );
      await _openSheet(tester);

      final btn = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(
        btn.onPressed,
        isNull,
        reason: 'Send must be disabled with empty input',
      );
      expect(
        tester.widget<Text>(find.text('Send')).style!.color,
        CrowdTokens.dark.onAccentStart.withValues(alpha: 0.4),
      );

      await tester.enterText(find.byType(TextField).first, 'Hello');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<Text>(find.text('Send')).style!.color,
        CrowdTokens.dark.onAccentStart,
      );
    });

    testWidgets('fields keep the Report-coloured border when focused', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            autofocus: false,
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => true,
          ),
        ),
      );
      await _openSheet(tester);

      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(
        fields.every((field) => field.scrollPadding == EdgeInsets.zero),
        isTrue,
      );
      final field = fields.first;
      expect(
        (field.decoration!.enabledBorder! as OutlineInputBorder).borderSide,
        BorderSide(color: CrowdTokens.dark.optionCard),
      );
      expect(
        (field.decoration!.focusedBorder! as OutlineInputBorder).borderSide,
        BorderSide(color: CrowdTokens.dark.optionCard),
      );

      await tester.tap(find.byType(TextField).first);
      await tester.pump();

      final focused = tester.widget<TextField>(find.byType(TextField).first);
      expect(
        (focused.decoration!.focusedBorder! as OutlineInputBorder).borderSide,
        BorderSide(color: CrowdTokens.dark.optionCard),
      );
    });

    // ── Success path ───────────────────────────────────────────────────────

    testWidgets('calls onSend with correct args', (tester) async {
      String? capturedMessage;
      String? capturedCategory;

      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '2.3.1',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async {
                  capturedMessage = message;
                  capturedCategory = category;
                  return true;
                },
          ),
        ),
      );
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'Great app!');
      await tester.pump(); // rebuild so button becomes enabled

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle(); // complete the send future

      expect(capturedMessage, 'Great app!');
      expect(capturedCategory, 'other'); // widget uses default category

      // Drain 1-second close delay
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets(
      'shows the thank-you at once while onSend is pending (issue-135)',
      (tester) async {
        final completer = Completer<bool>();

        await tester.pumpWidget(
          _makeTestApp(
            FeedbackForm(
              appVersion: '1.0.0',
              onSend:
                  ({
                    required message,
                    String category = 'other',
                    String? contact,
                    required appVersion,
                    sessionId,
                  }) => completer.future,
            ),
          ),
        );
        await _openSheet(tester);

        await tester.enterText(find.byType(TextField).first, 'test');
        await tester.pump(); // button enabled

        await tester.tap(find.text('Send'));
        await tester
            .pump(); // optimistic: _sent = true before the server answers

        expect(
          find.text('Sent'),
          findsOneWidget,
          reason: 'The thank-you must not wait for the server',
        );
        expect(find.text('Send'), findsNothing);

        // Complete and drain all timers
        completer.complete(true);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'confirms the send in place of the fields, then closes the page',
      (tester) async {
        await tester.pumpWidget(
          _makeTestApp(
            FeedbackForm(
              appVersion: '1.0.0',
              onSend:
                  ({
                    required message,
                    String category = 'other',
                    String? contact,
                    required appVersion,
                    sessionId,
                  }) async => true,
            ),
          ),
        );
        await _openSheet(tester);

        await tester.enterText(find.byType(TextField).first, 'Works great');
        await tester.pump();

        await tester.tap(find.text('Send'));
        await tester.pumpAndSettle(); // send completes -> the form is replaced

        expect(
          find.byType(TextField),
          findsNothing,
          reason: 'The form must be gone once the report is away',
        );
        expect(
          find.textContaining('on its way'),
          findsOneWidget,
          reason: 'A confirmation must replace it',
        );

        expect(find.text('Done'), findsNothing);
        await tester.pump(const Duration(milliseconds: 1300));
        await tester.pumpAndSettle();

        expect(
          find.byType(FeedbackForm),
          findsNothing,
          reason: 'The page must close by itself',
        );
      },
    );

    testWidgets('closes itself about a second after a successful send', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => true,
          ),
        ),
      );
      await _openSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Works great');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(FeedbackForm), findsOneWidget, reason: 'too early');
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackForm), findsNothing);
    });

    testWidgets('the tick animation is done well before the page closes', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => true,
          ),
        ),
      );
      await _openSheet(tester);
      await tester.enterText(find.byType(TextField).first, 'Works great');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Sent'), findsOneWidget);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    });

    // ── Failure path ───────────────────────────────────────────────────────

    testWidgets('shows inline error and keeps the form open on failure', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => false,
          ),
        ),
      );
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'Bug report');
      await tester.pump();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Could not send'),
        findsOneWidget,
        reason: 'Inline error must appear on failure',
      );
      expect(
        find.byType(FeedbackForm),
        findsOneWidget,
        reason: 'Form must stay open so user can retry',
      );
      expect(
        find.text('Send'),
        findsOneWidget,
        reason: 'Send button must re-enable after failure',
      );
    });

    testWidgets('clears error when user edits text after failure', (
      tester,
    ) async {
      await tester.pumpWidget(
        _makeTestApp(
          FeedbackForm(
            appVersion: '1.0.0',
            onSend:
                ({
                  required message,
                  String category = 'other',
                  String? contact,
                  required appVersion,
                  sessionId,
                }) async => false,
          ),
        ),
      );
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'test');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not send'), findsOneWidget);

      // User edits text → error clears
      await tester.enterText(find.byType(TextField).first, 'test edited');
      await tester.pump();

      expect(
        find.textContaining('Could not send'),
        findsNothing,
        reason: 'Error must clear when user starts editing again',
      );
    });
  });
}
