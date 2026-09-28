import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/crowd_avatar.dart';
import 'package:crowd/common/crowd_tokens.dart';
import 'package:crowd/common/show_card.dart';

/// The two claims the card's first line makes about its own geometry, and the
/// one glyph that is a state rather than decoration.
void main() {
  Widget harness(Widget child, {double scale = 1.0}) => MaterialApp(
    theme: ThemeData.light().copyWith(
      extensions: const <ThemeExtension<dynamic>>[CrowdTokens.light],
    ),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        textScaler: TextScaler.linear(scale),
      ),
      child: Scaffold(
        body: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  );

  testWidgets('name and count together are as tall as the avatar', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const ShowCard(
          name: 'Night Shift',
          avatarSeed: 'abc123',
          avatarSize: 48,
          phonesLabel: '3 joined',
          filled: true,
        ),
      ),
    );

    // The block is the Column the name and the count share. At the default text
    // scale the two lines come to 40 dp, so anything short of 48 means the
    // minHeight tie was dropped and the name floats beside a taller picture.
    final block = tester.getSize(
      find
          .ancestor(
            of: find.text('Night Shift'),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(block.height, 48);
  });

  testWidgets('a large text scale grows the block instead of clipping it', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const ShowCard(
          name: 'Night Shift',
          avatarSeed: 'abc123',
          avatarSize: 48,
          phonesLabel: '3 joined',
          filled: true,
        ),
        scale: CrowdTokens.maxTextScale,
      ),
    );
    expect(tester.takeException(), isNull);
    final block = tester.getSize(
      find
          .ancestor(
            of: find.text('Night Shift'),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(block.height, greaterThan(48));
  });

  testWidgets('the padlock appears only when the show is locked', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        const ShowCard(
          name: 'Night Shift',
          avatarSeed: 'abc123',
          phonesLabel: '3 joined',
        ),
      ),
    );
    expect(find.byIcon(Icons.lock_rounded), findsNothing);

    await tester.pumpWidget(
      harness(
        const ShowCard(
          name: 'Night Shift',
          avatarSeed: 'abc123',
          phonesLabel: '3 joined',
          phonesLocked: true,
        ),
      ),
    );
    expect(find.byIcon(Icons.lock_rounded), findsOneWidget);
  });

  testWidgets('the avatar is its own target only when it is given one', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      harness(
        ShowCard(
          name: 'Night Shift',
          avatarSeed: 'abc123',
          avatarSize: 48,
          phonesLabel: '3 joined',
          onAvatarTap: () => taps++,
        ),
      ),
    );
    // The Celebration egg's home: taps land on the picture, not on the signal,
    // which now opens a sheet instead of counting.
    await tester.tap(find.byType(CrowdAvatar));
    await tester.pump();
    expect(taps, 1);
  });
}
