import 'dart:convert';
import 'dart:typed_data';

import 'group_session.dart';

/// Parsed fields from an incoming [PacketType.joinAck] payload.
class ParsedJoinAck {
  final String roomId;
  final int phase;
  final int holdingEffect;
  final int? scheduledStartMs;
  final bool allowGuestEffects;
  final String? groupSessionId;

  const ParsedJoinAck({
    required this.roomId,
    required this.phase,
    required this.holdingEffect,
    required this.scheduledStartMs,
    required this.allowGuestEffects,
    required this.groupSessionId,
  });
}

/// Canonical wire encoder/decoder for `PacketType.joinAck` JSON payloads.
///
/// Carries the host-generated UUIDv4 `groupSessionId` additively so older
/// builds continue decoding the existing fields unchanged, while invalid or
/// forged fields from untrusted peers are rejected/sanitized safely.
abstract final class JoinAckCodec {
  static final RegExp uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Returns trimmed UUID string when [raw] matches canonical 8-4-4-4-12 UUID
  /// format, otherwise `null`.
  static String? sanitizeGroupSessionId(Object? raw) {
    if (raw is! String) return null;
    final clean = raw.trim();
    if (clean.isEmpty || !uuidPattern.hasMatch(clean)) return null;
    return clean;
  }

  /// Builds the outgoing `JOIN_ACK` JSON map for [session] at [phase].
  static Map<String, dynamic> buildAckMap({
    required GroupSession session,
    required int phase,
  }) {
    final validGroupId = sanitizeGroupSessionId(session.groupSessionId);
    return <String, dynamic>{
      'status': 'accepted',
      'roomId': session.roomId,
      'eventName': session.eventName,
      'flashWarning': session.flashWarning,
      'phase': phase,
      'holdingEffect': session.holdingEffect,
      'allowGuestEffects': session.allowGuestEffects,
      if (session.scheduledStartMs != null)
        'scheduledStartMs': session.scheduledStartMs,
      'groupSessionId': ?validGroupId,
    };
  }

  /// Decodes an untrusted `JOIN_ACK` payload. Returns `null` when malformed or
  /// missing a valid `roomId`.
  static ParsedJoinAck? decode(Uint8List payload, {int? nowEpochMs}) {
    try {
      final decoded = jsonDecode(utf8.decode(payload));
      if (decoded is! Map<String, dynamic>) return null;
      final ackRoomId = decoded['roomId'];
      if (ackRoomId is! String || ackRoomId.trim().isEmpty) return null;

      final rawPhase = decoded['phase'];
      final phase = rawPhase is num ? rawPhase.toInt().clamp(0, 3) : 0;

      final rawHolding = decoded['holdingEffect'];
      final holdingEffect =
          rawHolding is num ? rawHolding.toInt().clamp(0, 1) : 1;

      final rawStart = decoded['scheduledStartMs'];
      final nowMs = nowEpochMs ?? DateTime.now().millisecondsSinceEpoch;
      const yearMs = 365 * 24 * 3600 * 1000;
      final scheduledStartMs =
          rawStart is int && (rawStart - nowMs).abs() <= yearMs
              ? rawStart
              : null;

      final allowGuestEffects = decoded['allowGuestEffects'] == true;
      final groupSessionId = sanitizeGroupSessionId(decoded['groupSessionId']);

      return ParsedJoinAck(
        roomId: ackRoomId,
        phase: phase,
        holdingEffect: holdingEffect,
        scheduledStartMs: scheduledStartMs,
        allowGuestEffects: allowGuestEffects,
        groupSessionId: groupSessionId,
      );
    } catch (_) {
      return null;
    }
  }
}
