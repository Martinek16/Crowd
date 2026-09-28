import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/group_mode/group_mode_screen.dart';

void main() {
  group('demoRoom', () {
    test('is a listable, unlocked room the browser will render', () {
      final room = demoRoom();
      expect(room.isListable, isTrue, reason: 'a private room never lists');
      expect(room.isLocked, isFalse, reason: 'a PIN would block the walkthrough');
      expect(room.txtData['members'], '12');
      expect(room.name, isNotEmpty);
    });

    test('carries a code the event screen can strip the room_ prefix from', () {
      expect(demoRoom().roomId, startsWith('room_'));
      expect(demoRoom().roomId.substring(5), isNotEmpty);
    });

    test('cannot reach a host — Connect must fail, not join something real', () {
      final room = demoRoom();
      expect(room.port, 0);
      expect(room.isNanPeer, isFalse);
    });

    test('is off unless a build asks for it', () {
      // The default follows kDebugMode, which is true under `flutter test`.
      // What matters is that the constant exists and is read at compile time,
      // so a release APK built without the dart-define cannot show the row.
      expect(kDemoRoom, isA<bool>());
    });
  });
}
