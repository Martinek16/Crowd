import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/matte_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('MatteGlassSurface renders RoundedSuperellipseBorder with directional gradient', (
    tester,
  ) async {
    const t = CrowdTokens.dark;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true).copyWith(
          extensions: const [CrowdTokens.dark],
        ),
        home: Scaffold(
          backgroundColor: t.bg,
          body: MatteGlassSurface(
            topColor: t.surface1Top,
            bottomColor: t.surface1Bottom,
            radius: CrowdTokens.r22,
            padding: const EdgeInsets.all(16),
            child: const Text('Audio'),
          ),
        ),
      ),
    );

    expect(find.byType(ClipRSuperellipse), findsOneWidget);
    expect(find.text('Audio'), findsOneWidget);

    final container = tester.widget<AnimatedContainer>(
      find.byType(AnimatedContainer),
    );
    final decoration = container.decoration! as ShapeDecoration;
    expect(decoration.shape, isA<RoundedSuperellipseBorder>());
    final gradient = decoration.gradient! as LinearGradient;
    expect(gradient.colors, equals([t.surface1Top, t.surface1Bottom]));
    expect(tester.takeException(), isNull);
  });
}
