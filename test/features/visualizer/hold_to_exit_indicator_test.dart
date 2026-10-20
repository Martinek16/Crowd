import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/visualizer/hold_to_exit_indicator.dart';

void main() {
  testWidgets('HoldToExitIndicator hides when visible is false or progress <= 0',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HoldToExitIndicator(
            progress: 0.0,
            visible: false,
            label: 'Hold to exit',
          ),
        ),
      ),
    );

    final opacityFinder = find.byType(AnimatedOpacity);
    expect(opacityFinder, findsOneWidget);
    final opacityWidget = tester.widget<AnimatedOpacity>(opacityFinder);
    expect(opacityWidget.opacity, 0.0);
  });

  testWidgets('HoldToExitIndicator shows with full opacity when active',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: HoldToExitIndicator(
            progress: 0.65,
            visible: true,
            label: 'Pridrži za izhod',
          ),
        ),
      ),
    );

    // Advance animation
    await tester.pump(const Duration(milliseconds: 150));

    final opacityFinder = find.byType(AnimatedOpacity);
    expect(opacityFinder, findsOneWidget);
    final opacityWidget = tester.widget<AnimatedOpacity>(opacityFinder);
    expect(opacityWidget.opacity, 1.0);

    expect(find.text('Pridrži za izhod'), findsOneWidget);
    expect(find.byIcon(Icons.power_settings_new_rounded), findsOneWidget);
  });
}
