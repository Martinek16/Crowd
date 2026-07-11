import 'dart:typed_data';

/// Host-authoritative shared beat-grid descriptor.
///
/// Broadcast by the host inside the sync payload so every client can schedule
/// the *same* swap at the *same* host-clock instant, instead of flipping when a
/// packet happens to arrive. Combined with the per-client clock offset
/// (`ClockSync`) this is what makes the whole group swap simultaneously.
///
/// bpm is intentionally NOT carried here — it already rides in the v1 beat block
/// of the sync payload, so duplicating it would only invite the two copies to
/// disagree. The client feeds bpm + this descriptor into a `SwapScheduler`.
///
/// Wire layout (little-endian, [byteLength] bytes):
///   [0..8)   hostTimeMs   u64 — host clock when this packet was sent
///   [8..16)  anchorHostMs u64 — host clock of a swap boundary (grid origin)
///   [16]     swapStride   u8  — beats per swap (>= 1)
///   [17]     paletteSeed  u8  — seeds deterministic palette selection
///   [18..20) epoch        u16 — bumps whenever the grid is re-anchored
class GridDescriptor {
  static const int byteLength = 20;

  final int hostTimeMs;
  final int anchorHostMs;
  final int swapStride;
  final int paletteSeed;
  final int epoch;

  const GridDescriptor({
    required this.hostTimeMs,
    required this.anchorHostMs,
    required this.swapStride,
    required this.paletteSeed,
    required this.epoch,
  });

  Uint8List toBytes() {
    final out = Uint8List(byteLength);
    writeInto(out, 0);
    return out;
  }

  /// Serialize into [buffer] starting at [offset]. Caller guarantees
  /// `buffer.length >= offset + byteLength`.
  void writeInto(Uint8List buffer, int offset) {
    final v = ByteData.sublistView(buffer, offset, offset + byteLength);
    v.setUint64(0, hostTimeMs, Endian.little);
    v.setUint64(8, anchorHostMs, Endian.little);
    v.setUint8(16, swapStride & 0xFF);
    v.setUint8(17, paletteSeed & 0xFF);
    v.setUint16(18, epoch & 0xFFFF, Endian.little);
  }

  /// Decode from the first [byteLength] bytes of [bytes]. Returns null if the
  /// buffer is too short. swapStride is clamped to >= 1 so a malformed packet
  /// can never produce a divide-by-zero swap interval downstream.
  static GridDescriptor? fromBytes(Uint8List bytes) {
    if (bytes.length < byteLength) return null;
    final v = ByteData.sublistView(bytes, 0, byteLength);
    final stride = v.getUint8(16);
    return GridDescriptor(
      hostTimeMs: v.getUint64(0, Endian.little),
      anchorHostMs: v.getUint64(8, Endian.little),
      swapStride: stride < 1 ? 1 : stride,
      paletteSeed: v.getUint8(17),
      epoch: v.getUint16(18, Endian.little),
    );
  }
}
