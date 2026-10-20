import 'package:crowd/common/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a page glides in with smooth rise, scale and fade, and reverses on pop', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final card = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              key: card,
              builder: (context) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.push(
                  context,
                  appRoute(
                    const Scaffold(body: Text('page')),
                    from: context,
                  ),
                ),
                child: const SizedBox(width: 100, height: 50),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(card));
    // Navigator's initial push frame
    await tester.pump();
    await tester.pump();

    // Check transition widgets are present
    final fadeFinder = find.ancestor(
      of: find.text('page', skipOffstage: false),
      matching: find.byType(FadeTransition, skipOffstage: false),
    );
    final slideFinder = find.ancestor(
      of: find.text('page', skipOffstage: false),
      matching: find.byType(SlideTransition, skipOffstage: false),
    );
    final scaleFinder = find.ancestor(
      of: find.text('page', skipOffstage: false),
      matching: find.byType(ScaleTransition, skipOffstage: false),
    );

    expect(fadeFinder, findsOneWidget);
    expect(slideFinder, findsOneWidget);
    expect(scaleFinder, findsOneWidget);

    // Mid-transition: partial opacity, rising offset, micro-scale
    await tester.pump(const Duration(milliseconds: 100));
    final fadeMid = tester.widget<FadeTransition>(fadeFinder);
    final slideMid = tester.widget<SlideTransition>(slideFinder);
    final scaleMid = tester.widget<ScaleTransition>(scaleFinder);

    expect(fadeMid.opacity.value, greaterThan(0.0));
    expect(fadeMid.opacity.value, lessThan(1.0));
    expect(slideMid.position.value.dy, greaterThan(0.0));
    expect(scaleMid.scale.value, greaterThan(0.97));
    expect(scaleMid.scale.value, lessThan(1.0));

    // Settled: full opacity, exact zero offset, 1.0 scale
    await tester.pumpAndSettle();
    final fadeDone = tester.widget<FadeTransition>(fadeFinder);
    final slideDone = tester.widget<SlideTransition>(slideFinder);
    final scaleDone = tester.widget<ScaleTransition>(scaleFinder);

    expect(fadeDone.opacity.value, 1.0);
    expect(slideDone.position.value, Offset.zero);
    expect(scaleDone.scale.value, 1.0);

    // Pop reverses smoothly
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('page'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('page'), findsNothing);
  });

  testWidgets('disableAnimations renders immediately without motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Builder(
            builder: (context) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.push(
                context,
                appRoute(const Scaffold(body: Text('instant-page'))),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('instant-page'), findsOneWidget);
  });
}
