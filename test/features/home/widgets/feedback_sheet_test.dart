import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/home/widgets/feedback_sheet.dart';

// Wraps FeedbackSheet behind a Navigator.push so Navigator.pop works in tests.
Widget _makeTestApp(FeedbackSheet sheet) {
  return MaterialApp(
    home: Builder(
      builder: (ctx) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(ctx).push(
            MaterialPageRoute(builder: (_) => Scaffold(body: sheet)),
          ),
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
  group('FeedbackSheet', () {
    // ── Initial state ──────────────────────────────────────────────────────

    testWidgets('Send button disabled when text field is empty', (tester) async {
      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '1.0.0',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) async => true,
      )));
      await _openSheet(tester);

      final btn = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(btn.onPressed, isNull,
          reason: 'Send must be disabled with empty input');
    });

    // ── Success path ───────────────────────────────────────────────────────

    testWidgets('calls onSend with correct args', (tester) async {
      String? capturedMessage;
      String? capturedCategory;

      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '2.3.1',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) async {
          capturedMessage = message;
          capturedCategory = category;
          return true;
        },
      )));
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

    testWidgets('shows spinner while onSend is pending', (tester) async {
      final completer = Completer<bool>();

      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '1.0.0',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) =>
            completer.future,
      )));
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'test');
      await tester.pump(); // button enabled

      await tester.tap(find.text('Send'));
      await tester.pump(); // _sending = true, rebuild → spinner visible

      expect(find.byType(CircularProgressIndicator), findsOneWidget,
          reason: 'Spinner must show while send is in progress');
      expect(find.text('Send'), findsNothing);

      // Complete and drain all timers
      completer.complete(true);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('shows Sent! then closes on success', (tester) async {
      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '1.0.0',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) async => true,
      )));
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'Works great');
      await tester.pump();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle(); // send completes → _sent = true

      expect(find.text('Sent!'), findsOneWidget,
          reason: 'Button must show Sent! after success');

      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle(); // Navigator.pop fires

      expect(find.byType(FeedbackSheet), findsNothing,
          reason: 'Sheet must be dismissed after success');
    });

    // ── Failure path ───────────────────────────────────────────────────────

    testWidgets('shows inline error and keeps sheet open on failure',
        (tester) async {
      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '1.0.0',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) async => false,
      )));
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'Bug report');
      await tester.pump();

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not send'), findsOneWidget,
          reason: 'Inline error must appear on failure');
      expect(find.byType(FeedbackSheet), findsOneWidget,
          reason: 'Sheet must stay open so user can retry');
      expect(find.text('Send'), findsOneWidget,
          reason: 'Send button must re-enable after failure');
    });

    testWidgets('clears error when user edits text after failure',
        (tester) async {
      await tester.pumpWidget(_makeTestApp(FeedbackSheet(
        appVersion: '1.0.0',
        onSend: ({required message, String category = 'other', String? contact, required appVersion, sessionId}) async => false,
      )));
      await _openSheet(tester);

      await tester.enterText(find.byType(TextField).first, 'test');
      await tester.pump();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not send'), findsOneWidget);

      // User edits text → error clears
      await tester.enterText(find.byType(TextField).first, 'test edited');
      await tester.pump();

      expect(find.textContaining('Could not send'), findsNothing,
          reason: 'Error must clear when user starts editing again');
    });
  });
}
