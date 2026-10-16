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
  final PacketType type;
  final int sequence;
  final Uint8List payload;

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
    this.sourceAddress,
    this.sourcePort,
    this.nanPeerId,
    this.receivedAtMs,
  });

  /// Serializes packet to bytes: [Type:1][Seq:4][Length:2][Payload:N]
  Uint8List toBytes() {
    final payloadLen = payload.length;
    final totalLen = 1 + 4 + 2 + payloadLen;
    final buffer = ByteData(totalLen);
    
    buffer.setUint8(0, type.id);
    buffer.setUint32(1, sequence, Endian.little);
    buffer.setUint16(5, payloadLen, Endian.little);
    
    final list = buffer.buffer.asUint8List();
    list.setRange(7, 7 + payloadLen, payload);
    
    return list;
  }

  /// Parses packet from bytes. Returns null if invalid or incomplete.
  static BinaryPacket? fromBytes(
    Uint8List bytes, {
    String? sourceAddress,
    int? sourcePort,
    String? nanPeerId,
    int? receivedAtMs,
  }) {
    if (bytes.length < 7) return null; // Header size

    final view = ByteData.sublistView(bytes);
    final typeId = view.getUint8(0);
    final sequence = view.getUint32(1, Endian.little);
    final payloadLen = view.getUint16(5, Endian.little);

    final totalNeeded = 7 + payloadLen; // payloadLen is uint16 (max 65535), so max 65542 — no overflow
    if (bytes.length < totalNeeded) return null;

    final payload = Uint8List.sublistView(bytes, 7, totalNeeded);

    return BinaryPacket(
      type: PacketType.fromId(typeId),
      sequence: sequence,
      payload: payload,
      sourceAddress: sourceAddress,
      sourcePort: sourcePort,
      nanPeerId: nanPeerId,
      receivedAtMs: receivedAtMs,
    );
  }
}
