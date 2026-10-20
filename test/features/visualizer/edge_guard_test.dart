import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Concert Edge Guard absorbs edge palm touches while allowing center gestures',
      (tester) async {
    const edgeMargin = 24.0;
    int tapCount = 0;
    int swipeCount = 0;

    Widget buildTestHarness({required bool edgeGuardEnabled}) {
      return MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => tapCount++,
                onHorizontalDragEnd: (details) => swipeCount++,
                child: const SizedBox.expand(),
              ),
              if (edgeGuardEnabled) ...[
                const Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: edgeMargin,
                  child: AbsorbPointer(),
                ),
                const Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: edgeMargin,
                  child: AbsorbPointer(),
                ),
              ],
            ],
          ),
        ),
      );
    }

    // 1. With Edge Guard enabled:
    await tester.pumpWidget(buildTestHarness(edgeGuardEnabled: true));

    // Edge tap (x = 10, palm) must be absorbed
    final edgeTap = await tester.startGesture(const Offset(10, 300), pointer: 1);
    await tester.pump(const Duration(milliseconds: 50));
    await edgeTap.up();
    await tester.pumpAndSettle();

    expect(tapCount, 0, reason: 'Edge tap must be absorbed by Concert Guard');

    // Edge swipe (starting at x = 10) must be absorbed
    final edgeSwipe = await tester.startGesture(const Offset(10, 400), pointer: 2);
    await edgeSwipe.moveBy(const Offset(150, 0));
    await edgeSwipe.up();
    await tester.pumpAndSettle();

    expect(swipeCount, 0, reason: 'Edge swipe must be absorbed by Concert Guard');

    // Center tap (x = 200) must work normally
    final centerTap = await tester.startGesture(const Offset(200, 300), pointer: 3);
    await tester.pump(const Duration(milliseconds: 50));
    await centerTap.up();
    await tester.pumpAndSettle();

    expect(tapCount, 1, reason: 'Center tap must succeed');

    // Center swipe (starting at x = 200) must work normally
    final centerSwipe = await tester.startGesture(const Offset(200, 400), pointer: 4);
    await centerSwipe.moveBy(const Offset(150, 0));
    await centerSwipe.up();
    await tester.pumpAndSettle();

    expect(swipeCount, 1, reason: 'Center swipe must succeed');

    // 2. Multi-touch: Palm on edge while center finger swipes
    final palmTouch = await tester.startGesture(const Offset(12, 500), pointer: 5);
    final thumbSwipe = await tester.startGesture(const Offset(200, 500), pointer: 6);
    await palmTouch.moveBy(const Offset(10, 0)); // Palm jitter
    await thumbSwipe.moveBy(const Offset(150, 0)); // Center swipe
    await palmTouch.up();
    await thumbSwipe.up();
    await tester.pumpAndSettle();

    expect(swipeCount, 2, reason: 'Center swipe succeeds even with simultaneous palm on edge');

    // 3. Flag off: with Edge Guard disabled, edge touches work like before
    await tester.pumpWidget(buildTestHarness(edgeGuardEnabled: false));
    final edgeTapWhenOff = await tester.startGesture(const Offset(10, 300), pointer: 7);
    await tester.pump(const Duration(milliseconds: 50));
    await edgeTapWhenOff.up();
    await tester.pumpAndSettle();

    expect(tapCount, 2, reason: 'With edge guard OFF, edge tap passes through');
  });
}
