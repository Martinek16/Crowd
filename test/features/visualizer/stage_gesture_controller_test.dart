import 'package:crowd/features/visualizer/stage_gesture_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('one tap does nothing, two quick taps open the status', (
    tester,
  ) async {
    var opens = 0;
    final ctrl = StageGestureController(onOpenStatus: () => opens++);
    addTearDown(ctrl.dispose);

    ctrl.recordTap();
    await tester.pump(const Duration(milliseconds: 500));
    ctrl.recordTap();
    expect(opens, 0, reason: 'two slow taps are two single taps');

    await tester.pump(const Duration(milliseconds: 100));
    ctrl.recordTap();
    expect(opens, 1);
    expect(ctrl.pendingTapCount, 0);
  });

  testWidgets('reset forgets a pending tap', (tester) async {
    var opens = 0;
    final ctrl = StageGestureController(onOpenStatus: () => opens++);
    addTearDown(ctrl.dispose);

    ctrl.recordTap();
    ctrl.reset();
    ctrl.recordTap();
    expect(opens, 0);
    ctrl.reset();
  });
}
