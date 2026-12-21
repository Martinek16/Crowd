import 'package:crowd/features/visualizer/stage_gesture_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('StageGestureController', () {
    test('1x tap does nothing after window expires', () async {
      var statusCalls = 0;
      var controlCalls = 0;
      final ctrl = StageGestureController(
        onShowStatus: () => statusCalls++,
        onOpenControls: () => controlCalls++,
        tapWindow: const Duration(milliseconds: 40),
      );
      addTearDown(ctrl.dispose);

      ctrl.recordTap();
      expect(statusCalls, 0);
      expect(controlCalls, 0);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(statusCalls, 0);
      expect(controlCalls, 0);
      expect(ctrl.pendingTapCount, 0);
    });

    test('2x tap reveals status only after window expires', () async {
      var statusCalls = 0;
      var controlCalls = 0;
      final ctrl = StageGestureController(
        onShowStatus: () => statusCalls++,
        onOpenControls: () => controlCalls++,
        tapWindow: const Duration(milliseconds: 40),
      );
      addTearDown(ctrl.dispose);

      ctrl.recordTap();
      ctrl.recordTap();
      expect(statusCalls, 0);
      expect(controlCalls, 0);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(statusCalls, 1);
      expect(controlCalls, 0);
      expect(ctrl.pendingTapCount, 0);
    });

    test('3x tap opens controls immediately and never fires status', () async {
      var statusCalls = 0;
      var controlCalls = 0;
      final ctrl = StageGestureController(
        onShowStatus: () => statusCalls++,
        onOpenControls: () => controlCalls++,
        tapWindow: const Duration(milliseconds: 40),
      );
      addTearDown(ctrl.dispose);

      ctrl.recordTap();
      ctrl.recordTap();
      ctrl.recordTap();
      expect(controlCalls, 1);
      expect(statusCalls, 0);
      expect(ctrl.pendingTapCount, 0);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controlCalls, 1);
      expect(statusCalls, 0);
    });

    test('reset cancels pending double tap without firing', () async {
      var statusCalls = 0;
      final ctrl = StageGestureController(
        onShowStatus: () => statusCalls++,
        onOpenControls: () {},
        tapWindow: const Duration(milliseconds: 40),
      );
      addTearDown(ctrl.dispose);

      ctrl.recordTap();
      ctrl.recordTap();
      ctrl.reset();

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(statusCalls, 0);
    });
  });
}
