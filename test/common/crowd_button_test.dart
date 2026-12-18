import 'package:crowd/common/crowd_button.dart';
import 'package:crowd/common/crowd_pressable.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrap(Widget child, {CrowdTokens tokens = CrowdTokens.dark}) {
  return MaterialApp(
    theme: ThemeData(extensions: <ThemeExtension<dynamic>>[tokens]),
    home: Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(16), child: child))),
  );
}

void main() {
  group('CrowdButton', () {
    testWidgets('maintains fixed 52 dp height across variants and busy spinner', (
      tester,
    ) async {
      for (final variant in CrowdButtonVariant.values) {
        await tester.pumpWidget(
          _wrap(CrowdButton(label: 'Continue', variant: variant, onTap: () {})),
        );
        expect(tester.getSize(find.byType(CrowdButton)).height, equals(52));

        await tester.pumpWidget(
          _wrap(
            CrowdButton(
              label: 'Continue',
              variant: variant,
              busy: true,
              onTap: () {},
            ),
          ),
        );
        expect(tester.getSize(find.byType(CrowdButton)).height, equals(52));
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      }
    });

    testWidgets('primary uses terracotta and connect uses deep teal', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          CrowdButton(
            label: 'Start',
            variant: CrowdButtonVariant.primary,
            onTap: () {},
          ),
        ),
      );
      final primaryBtn = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(
        primaryBtn.style?.backgroundColor?.resolve({}),
        equals(CrowdTokens.dark.accentStart),
      );

      await tester.pumpWidget(
        _wrap(
          CrowdButton(
            label: 'Connect',
            variant: CrowdButtonVariant.connect,
            onTap: () {},
          ),
        ),
      );
      final connectBtn = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(
        connectBtn.style?.backgroundColor?.resolve({}),
        equals(CrowdTokens.dark.accentJoin),
      );
    });

    testWidgets('busy state suppresses tap callback', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          CrowdButton(
            label: 'Connect',
            variant: CrowdButtonVariant.connect,
            busy: true,
            onTap: () => taps++,
          ),
        ),
      );
      await tester.tap(find.byType(CrowdButton));
      await tester.pump();
      expect(taps, equals(0));
    });

    testWidgets('dims text & icon foreground when disabled and CrowdPressable scales down', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const CrowdButton(
            label: 'Disabled',
            variant: CrowdButtonVariant.primary,
            icon: Icons.play_arrow_rounded,
            onTap: null,
          ),
        ),
      );
      final text = tester.widget<Text>(find.text('Disabled'));
      expect(text.style?.color?.a, lessThan(0.5));

      await tester.pumpWidget(
        _wrap(
          const CrowdPressable(
            child: SizedBox(width: 80, height: 80, child: Text('Tile')),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Tile')),
      );
      double scale() => tester
          .widget<Transform>(
            find.descendant(
              of: find.byType(CrowdPressable),
              matching: find.byType(Transform),
            ),
          )
          .transform
          .entry(0, 0);
      // Down: 90 ms easeOutCubic to 0.965 (Design System v1.0 §6).
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(scale(), closeTo(CrowdPressable.pressedScale, 1e-6));
      await gesture.up();
      // Up: a spring with a little bounce, settled back at rest.
      await tester.pumpAndSettle();
      expect(scale(), closeTo(1.0, 1e-3));
    });
  });
}
