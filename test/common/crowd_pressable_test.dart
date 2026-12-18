import 'package:crowd/common/crowd_pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({
  required bool enabled,
  required List<bool> log,
  bool reduce = false,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Center(
      child: CrowdPressable(
        enabled: enabled,
        onPressedChanged: log.add,
        child: const SizedBox(width: 80, height: 80, child: Text('Tile')),
      ),
    ),
  ),
);

void main() {
  testWidgets('reduce motion: no scale, but the pressed state still fires', (
    tester,
  ) async {
    final log = <bool>[];
    await tester.pumpWidget(_host(enabled: true, log: log, reduce: true));
    final g = await tester.startGesture(tester.getCenter(find.text('Tile')));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(CrowdPressable),
        matching: find.byType(Transform),
      ),
      findsNothing,
    );
    await g.up();
    expect(log, [true, false]);
  });

  testWidgets('disabled mid-press lets go instead of sticking pressed', (
    tester,
  ) async {
    final log = <bool>[];
    await tester.pumpWidget(_host(enabled: true, log: log));
    final g = await tester.startGesture(tester.getCenter(find.text('Tile')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(_host(enabled: false, log: log));
    expect(log, [true, false]);
    await g.up();
    await tester.pumpAndSettle();
    expect(log, [true, false], reason: 'no second release once disabled');
  });

  testWidgets('disabled: taps pass through, nothing fires', (tester) async {
    final log = <bool>[];
    await tester.pumpWidget(_host(enabled: false, log: log));
    await tester.tap(find.text('Tile'));
    expect(log, isEmpty);
  });
}
