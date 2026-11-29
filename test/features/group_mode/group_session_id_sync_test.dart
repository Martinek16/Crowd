import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crowd/features/group_mode/group_repository.dart';
import 'package:crowd/features/group_mode/group_session.dart';
import 'package:crowd/features/group_mode/join_ack_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('JoinAckCodec & group_session_id wire correlation', () {
    test('round-trips valid UUIDv4 groupSessionId and survives 255B NAN trimming',
        () {
      const groupId = '11111111-2222-4333-8444-555555555555';
      final session = GroupSession(
        roomId: 'room_ABCDEF',
        role: VisualizerRole.host,
        eventCode: 'ABCDEF',
        eventName: 'Veliki koncertni šov z dolgimi šumniki čćžšđ ' * 2,
        isPublic: true,
        isLocked: false,
        holdingEffect: 1,
        groupSessionId: groupId,
      );

      final ackMap = JoinAckCodec.buildAckMap(session: session, phase: 1);
      final bytes = GroupRepository.fitNanPayloadForTest(
        ackMap,
        'eventName',
        headerBytes: 7,
      );

      // Header(7) + payload <= 255 bytes on NAN.
      expect(bytes.length + 7, lessThanOrEqualTo(255));

      final parsed = JoinAckCodec.decode(bytes);
      expect(parsed, isNotNull);
      expect(parsed!.roomId, 'room_ABCDEF');
      expect(parsed.phase, 1);
      expect(parsed.holdingEffect, 1);
      expect(parsed.groupSessionId, groupId);
    });

    test('legacy JOIN_ACK without groupSessionId decodes cleanly with null', () {
      final legacyBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'status': 'accepted',
            'roomId': 'room_OLD123',
            'eventName': 'Legacy Show',
            'flashWarning': true,
            'phase': 1,
            'holdingEffect': 0,
            'allowGuestEffects': false,
          }),
        ),
      );

      final parsed = JoinAckCodec.decode(legacyBytes);
      expect(parsed, isNotNull);
      expect(parsed!.roomId, 'room_OLD123');
      expect(parsed.groupSessionId, isNull);
    });

    test('sanitizes malformed or forged groupSessionId and extreme timestamps',
        () {
      final forgedBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'roomId': 'room_XYZ123',
            'phase': 99,
            'holdingEffect': -4,
            'scheduledStartMs': 9999999999999999,
            'flashWarning': false,
            'groupSessionId': 'not-a-uuid; DROP TABLE app_sessions;',
          }),
        ),
      );

      final parsed = JoinAckCodec.decode(forgedBytes);
      expect(parsed, isNotNull);
      expect(parsed!.phase, 3);
      expect(parsed.holdingEffect, 0);
      expect(parsed.scheduledStartMs, isNull);
      expect(parsed.groupSessionId, isNull);

      expect(
        JoinAckCodec.decode(Uint8List.fromList(utf8.encode('not-json'))),
        isNull,
      );
      expect(
        JoinAckCodec.decode(Uint8List.fromList(utf8.encode('[1,2,3]'))),
        isNull,
      );
    });
  });

  group('Supabase migration parity (MS-11)', () {
    test('migration and bootstrap.sql define group_session_id column & index',
        () {
      final migration = File('supabase/20261129_stage4_group_session_id.sql')
          .readAsStringSync();
      final bootstrap = File('supabase/bootstrap.sql').readAsStringSync();

      expect(migration, contains('add column if not exists group_session_id text'));
      expect(migration, contains('idx_app_sessions_group_session_id'));
      expect(bootstrap, contains('group_session_id text'));
      expect(bootstrap, contains('idx_app_sessions_group_session_id'));
    });
  });
}
