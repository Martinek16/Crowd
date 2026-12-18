import 'package:crowd/common/crowd_grain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('grain never takes taps and paints once the texture decodes', (
    tester,
  ) async {
    var taps = 0;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                ),
              ),
              const Positioned.fill(child: CrowdGrain()),
            ],
          ),
        ),
      );
      // Let the asset decode off the fake clock.
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find
            .descendant(
              of: find.byType(CrowdGrain),
              matching: find.byType(CustomPaint),
            )
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
    });
    expect(
      find.descendant(
        of: find.byType(CrowdGrain),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(50, 50));
    expect(taps, 1, reason: 'the grain must sit above content inertly');
  });

  test('spec values: 2.5 % opacity, the bundled 128 px tile', () {
    expect(CrowdGrain.defaultOpacity, 0.025);
    expect(CrowdGrain.asset, 'assets/textures/grain_128.png');
  });
}
