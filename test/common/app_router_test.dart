import 'package:crowd/common/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a page grows out of the card that opened it and back into it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final card = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 20,
                top: 600,
                width: 120,
                height: 80,
                child: Builder(
                  key: card,
                  builder: (context) => GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      appRoute(
                        const Scaffold(body: Text('page')),
                        from: context,
                      ),
                    ),
                    child: const ColoredBox(color: Colors.red),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Rect clip() => tester
        .widget<ClipRRect>(
          find.ancestor(
            of: find.text('page', skipOffstage: false),
            matching: find.byType(ClipRRect, skipOffstage: false),
          ),
        )
        .clipper!
        .getClip(Size.zero)
        .outerRect;

    await tester.tap(find.byKey(card));
    // The first frame after a push is the Navigator's offstage frame, built on
    // a completed animation; the transition starts on the next.
    await tester.pump();
    await tester.pump();
    // First visible frame: exactly the card.
    expect(clip(), const Rect.fromLTWH(20, 600, 120, 80));

    await tester.pump(const Duration(milliseconds: 100));
    final mid = clip();
    expect(mid.contains(const Offset(80, 640)), isTrue);
    expect(mid.width, greaterThan(120));
    expect(mid.width, lessThan(400));

    await tester.pumpAndSettle();
    expect(clip(), const Rect.fromLTWH(0, 0, 400, 800));

    // Back folds it into the same card.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    final closing = clip();
    expect(closing.width, lessThan(200));
    expect(closing.center.dy, greaterThan(560));
  });
}
