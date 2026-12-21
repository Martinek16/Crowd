import 'package:crowd/features/settings/invite_qr_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('InviteQrView paints for short and long payloads, even sizes', (
    tester,
  ) async {
    for (final data in [
      'https://crowdapp.live/join/ABCD12',
      'https://crowdapp.live/join/ABCD12#s=DIRECT-Crowd-7F3A&p=k3j9xq2mZp0w',
    ]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 320,
            height: 320,
            child: InviteQrView(
              data: data,
              ink: Colors.white,
              background: Colors.black,
              dot: Colors.orange,
              clearCols: 10, // even sizes are made odd, never throw
              clearRows: 8,
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(InviteQrView), findsOneWidget);
    }
  });
}
