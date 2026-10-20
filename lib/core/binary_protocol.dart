import 'dart:typed_data';

enum PacketType {
  joinRequest(0x10),
  joinAck(0x13),
  joinReject(0x14),
  syncTick(0x20),
  settingsSync(0x21), // host → clients: palette + style update
  showPhase(0x22),    // host → clients: show phase change (0=waiting, 1=live, 2=ended, 3=paused)
  heartbeat(0x30),
  audienceCmd(0x40), // host → guests: raffle/message/poll; guests → host: poll vote
  roomAnnounce(0x50), // host → broadcast: presence beacon so the room is auto-discoverable on a LAN
  timeSyncPing(0x60), // client → host: [clientTxMs:u64] two-way clock sync probe (ts2)
  timeSyncPong(0x61), // host → client: [clientTxMs:u64][hostRxMs:u64][hostTxMs:u64] reply
  basicShow(0x62), // negotiated finite visual timeline and monotonic probes
  scheduledCue(0x25), // host → clients: high-precision time-triggered visual cue
  cueAbort(0x26), // host → clients: immediate cancellation of pending cues (drop/silence safety)
  unknown(0xFF);

  final int id;
  const PacketType(this.id);

  static PacketType fromId(int id) {
    return switch (id) {
      0x10 => PacketType.joinRequest,
      0x13 => PacketType.joinAck,
      0x14 => PacketType.joinReject,
      0x20 => PacketType.syncTick,
      0x21 => PacketType.settingsSync,
      0x22 => PacketType.showPhase,
      0x25 => PacketType.scheduledCue,
      0x26 => PacketType.cueAbort,
      0x30 => PacketType.heartbeat,
      0x40 => PacketType.audienceCmd,
      0x50 => PacketType.roomAnnounce,
      0x60 => PacketType.timeSyncPing,
      0x61 => PacketType.timeSyncPong,
      0x62 => PacketType.basicShow,
      _    => PacketType.unknown,
    };
  }
}

class BinaryPacket {
  /// Magic signature identifying authentic Crowd packets ('CRWD' in ASCII = 0x43525744).
  static const int magic = 0x43525744;

  /// Current framing protocol version.
  static const int protocolVersion = 2;

  final PacketType type;
  final int sequence;
  final Uint8List payload;

  /// Optional event hash token (CRC32 of eventCode). 0 = open/wildcard.
  final int eventHash;

  /// Protocol version this packet was encoded with or decoded from (1 = legacy, 2 = CRWD framed).
  final int version;

  /// Source address of the sender (populated on receive, null on send).
  final String? sourceAddress;

  /// Source port of the sender (populated on receive).
  final int? sourcePort;

  /// NAN peer ID — set when packet arrived via a NAN message (not UDP).
  /// Used to route the ACK back via NAN message to the correct peer.
  final String? nanPeerId;

  /// Wall-clock receive timestamp (`millisecondsSinceEpoch`) captured at the
  /// socket / native callback boundary before Isolate or EventChannel delivery.
  final int? receivedAtMs;

  BinaryPacket({
    required this.type,
    this.sequence = 0,
    required this.payload,
    this.eventHash = 0,
    this.version = protocolVersion,
    this.sourceAddress,
    this.sourcePort,
    this.nanPeerId,
    this.receivedAtMs,
  });

  /// Computes a fast 32-bit FNV-1a hash of an event code string for packet filtering.
  static int hashEventCode(String code) {
    if (code.isEmpty) return 0;
    var hash = 0x811c9dc5;
    for (final unit in code.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }

  /// Serializes packet to bytes.
  /// When [v2Framing] is false (default for v1 wire compatibility), uses the 7-byte layout:
  /// `[Type:1][Seq:4][Len:2][Payload:N]`
  /// When [v2Framing] is true, encodes with secure 'CRWD' framing:
  /// `[Magic:4 = 'CRWD'][Ver:1 = 2][EventHash:4][Type:1][Seq:4][Len:2][Payload:N]` (16 + N)
  Uint8List toBytes({bool v2Framing = false}) {
    final payloadLen = payload.length;
    if (!v2Framing) {
      final totalLen = 1 + 4 + 2 + payloadLen;
      final buffer = ByteData(totalLen);
      buffer.setUint8(0, type.id);
      buffer.setUint32(1, sequence, Endian.little);
      buffer.setUint16(5, payloadLen, Endian.little);
      final list = buffer.buffer.asUint8List();
      list.setRange(7, 7 + payloadLen, payload);
      return list;
    }

    // Version 2 framing
    const headerLen = 4 + 1 + 4 + 1 + 4 + 2; // 16 bytes
    final totalLen = headerLen + payloadLen;
    final buffer = ByteData(totalLen);

    buffer.setUint32(0, magic, Endian.big); // 0x43525744 'CRWD'
    buffer.setUint8(4, protocolVersion);    // 2
    buffer.setUint32(5, eventHash, Endian.little);
    buffer.setUint8(9, type.id);
    buffer.setUint32(10, sequence, Endian.little);
    buffer.setUint16(14, payloadLen, Endian.little);

    final list = buffer.buffer.asUint8List();
    list.setRange(headerLen, headerLen + payloadLen, payload);
    return list;
  }

  /// Parses packet from bytes. Returns null if invalid or incomplete.
  /// Automatically accepts both Version 2 ('CRWD' framed) and Version 1 (legacy 7-byte header).
  static BinaryPacket? fromBytes(
    Uint8List bytes, {
    String? sourceAddress,
    int? sourcePort,
    String? nanPeerId,
    int? receivedAtMs,
    int? expectedEventHash,
  }) {
    if (bytes.length < 7) return null; // Minimum possible header size

    final view = ByteData.sublistView(bytes);

    // Check for Version 2 magic prefix 'CRWD' (0x43525744)
    if (bytes.length >= 16 && view.getUint32(0, Endian.big) == magic) {
      final ver = view.getUint8(4);
      final hash = view.getUint32(5, Endian.little);
      final typeId = view.getUint8(9);
      final sequence = view.getUint32(10, Endian.little);
      final payloadLen = view.getUint16(14, Endian.little);

      final totalNeeded = 16 + payloadLen;
      if (bytes.length < totalNeeded) return null;

      // Filter by event hash if specified and packet carries non-zero hash
      if (expectedEventHash != null && expectedEventHash != 0 && hash != 0) {
        if (hash != expectedEventHash) return null;
      }

      final payload = Uint8List.sublistView(bytes, 16, totalNeeded);
      return BinaryPacket(
        type: PacketType.fromId(typeId),
        sequence: sequence,
        payload: payload,
        eventHash: hash,
        version: ver,
        sourceAddress: sourceAddress,
        sourcePort: sourcePort,
        nanPeerId: nanPeerId,
        receivedAtMs: receivedAtMs,
      );
    }

    // Version 1 legacy fallback
    final typeId = view.getUint8(0);
    final sequence = view.getUint32(1, Endian.little);
    final payloadLen = view.getUint16(5, Endian.little);

    final totalNeeded = 7 + payloadLen;
    if (bytes.length < totalNeeded) return null;

    final payload = Uint8List.sublistView(bytes, 7, totalNeeded);

    return BinaryPacket(
      type: PacketType.fromId(typeId),
      sequence: sequence,
      payload: payload,
      eventHash: 0,
      version: 1,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      nanPeerId: nanPeerId,
      receivedAtMs: receivedAtMs,
    );
  }
}
