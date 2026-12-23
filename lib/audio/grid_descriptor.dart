import 'dart:typed_data';

import 'beat_clock.dart';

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
/// Wire layout (little-endian, [byteLength] bytes; +2 optional lead tail):
///   [0..8)   hostTimeMs   u64 — host clock when this packet was sent
///   [8..16)  anchorHostMs u64 — host clock of a swap boundary (grid origin)
///   [16]     swapStride   u8  — beats per swap (>= 1)
///   [17]     paletteSeed  u8  — seeds deterministic palette selection
///   [18..20) epoch        u16 — bumps whenever the grid is re-anchored
///   [20..22) hostLeadMs   i16 — host's effective fire lead (v0x06 tail,
///            gs_shared_lead). [kLeadUnavailable] = no lead this packet.
///            Length-guarded like every prior tail: old parsers read 20
///            bytes and ignore it; new parsers on old payloads get null.
class GridDescriptor {
  static const int byteLength = 20;

  /// Where the descriptor sits in a syncTick payload (v0x05, bytes 77..97):
  /// the visualizer writes it there and parses it from there.
  static const int syncTickOffset = 77;

  /// The host's send time from a syncTick payload, or null when the payload
  /// predates the descriptor (too short).
  static int? hostTimeInSyncTick(Uint8List payload) {
    if (payload.length < syncTickOffset + byteLength) return null;
    return ByteData.sublistView(
      payload,
      syncTickOffset,
      syncTickOffset + 8,
    ).getUint64(0, Endian.little);
  }

  /// Length including the shared fire-lead tail (2026-07-27).
  static const int byteLengthV2 = 22;

  /// Sentinel i16 for "host has no lead to share" (non-Swap effect active).
  static const int kLeadUnavailable = 0x7FFF;

  /// The wire range of the lead tail. A cut here is silent by construction: the
  /// receiver gets a number that looks exactly like a measured one.
  static const int kLeadWireLimitMs = 300;

  // ── §13-d: a silent cut without a counter is an invisible fault ───────────
  //
  // The +/-300 ms clamp has been in this codec since the tail was added and
  // nothing has ever said whether it bit. A lead beyond 300 ms is either a real
  // device (and the group is then wrong by however much was cut) or a runaway
  // loop (and the cut is hiding the runaway) — and the two are indistinguishable
  // from the outside as long as the number arrives looking measured.
  //
  // Four counters, not two: a count of cuts without a count of leads carried is
  // a numerator without a denominator, and one window with no group traffic
  // then reads the same as one where nothing was cut.
  static int leadsWritten = 0;
  static int leadsClampedOut = 0;
  static int leadsRead = 0;
  static int leadsClampedIn = 0;

  /// `(written, clampedOut, read, clampedIn)`, and clears them.
  ///
  /// A pull, like every other window metric, so the counters reset on the same
  /// boundary as the window they belong to.
  static (int, int, int, int) drainLeadClamps() {
    final r = (leadsWritten, leadsClampedOut, leadsRead, leadsClampedIn);
    leadsWritten = 0;
    leadsClampedOut = 0;
    leadsRead = 0;
    leadsClampedIn = 0;
    return r;
  }

  final int hostTimeMs;
  final int anchorHostMs;
  final int swapStride;
  final int paletteSeed;
  final int epoch;

  /// Host's effective chain fire lead (ms, may be negative). Null when the
  /// packet predates the tail or the host had no lead to share.
  final int? hostLeadMs;

  const GridDescriptor({
    required this.hostTimeMs,
    required this.anchorHostMs,
    required this.swapStride,
    required this.paletteSeed,
    required this.epoch,
    this.hostLeadMs,
  });

  Uint8List toBytes() {
    final out = Uint8List(hostLeadMs == null ? byteLength : byteLengthV2);
    writeInto(out, 0);
    return out;
  }

  /// Serialize into [buffer] starting at [offset]. Caller guarantees
  /// `buffer.length >= offset + byteLength`; the lead tail is written only
  /// when it also fits ([byteLengthV2]) and [hostLeadMs] is non-null.
  void writeInto(Uint8List buffer, int offset) {
    final v = ByteData.sublistView(buffer, offset, offset + byteLength);
    v.setUint64(0, hostTimeMs, Endian.little);
    v.setUint64(8, anchorHostMs, Endian.little);
    v.setUint8(16, swapStride & 0xFF);
    v.setUint8(17, paletteSeed & 0xFF);
    v.setUint16(18, epoch & 0xFFFF, Endian.little);
    final lead = hostLeadMs;
    if (lead != null && buffer.length >= offset + byteLengthV2) {
      // The sentinel must survive the range clamp — clamping it would turn
      // "no lead" into a real 300 ms lead on every receiver.
      final int wire;
      if (lead == kLeadUnavailable) {
        wire = lead;
      } else {
        wire = lead.clamp(-kLeadWireLimitMs, kLeadWireLimitMs);
        leadsWritten++;
        if (wire != lead) leadsClampedOut++;
      }
      ByteData.sublistView(buffer, offset + byteLength, offset + byteLengthV2)
          .setInt16(0, wire, Endian.little);
    }
  }

  /// Decode from the first [byteLength] (or [byteLengthV2]) bytes of [bytes].
  /// Returns null if the buffer is too short. swapStride is clamped to >= 1
  /// so a malformed packet can never produce a divide-by-zero swap interval
  /// downstream. The lead tail is optional: short buffers and the
  /// [kLeadUnavailable] sentinel both yield hostLeadMs == null.
  static GridDescriptor? fromBytes(Uint8List bytes) {
    if (bytes.length < byteLength) return null;
    final v = ByteData.sublistView(bytes, 0, byteLength);
    final stride = v.getUint8(16);
    int? lead;
    if (bytes.length >= byteLengthV2) {
      final raw = ByteData.sublistView(bytes, byteLength, byteLengthV2)
          .getInt16(0, Endian.little);
      if (raw != kLeadUnavailable) {
        lead = raw.clamp(-kLeadWireLimitMs, kLeadWireLimitMs);
        leadsRead++;
        if (lead != raw) leadsClampedIn++;
      }
    }
    return GridDescriptor(
      hostTimeMs: v.getUint64(0, Endian.little),
      anchorHostMs: v.getUint64(8, Endian.little),
      swapStride: stride < 1 ? 1 : stride,
      paletteSeed: v.getUint8(17),
      epoch: v.getUint16(18, Endian.little),
      hostLeadMs: lead,
    );
  }
}

// ── syncTick flags byte: beat-clock state (2026-09-21) ──────────────────────
//
// Byte 74 of the sync payload carried only two booleans (isDownbeat bit 0,
// isDropEdge bit 1). Bits 2..3 were free, and their absence was silently
// breaking every non-Basic effect on a client: `_parseSyncPayload` never set
// `beatClockState`, so the client's AnalyzedAudio fell back to the constructor
// default `searching`. FlashEffect's trust gate, BarsEffect's grid anchor and
// PulseEffectV2's downbeat accent all test `!= searching`, so a guest ran a
// permanently untrusted show while the host ran a locked one.
//
// Encoding is offset by one ON PURPOSE. BeatConfidence.locked is index 0, so
// writing the raw index would make an OLD host (which leaves these bits at 0)
// decode as `locked` on a NEW client — trusting a state that was never sent.
// Wire 0 therefore means "not carried", which decodes to `searching`: exactly
// the behaviour of every build before this one.
//
//   wire 0 → not sent      → searching (legacy default)
//   wire 1 → locked
//   wire 2 → drifting
//   wire 3 → searching
//
// Old clients mask `& 0x01` / `& 0x02` and ignore bits 2..3, so a new host is
// wire-compatible with them.

/// Bit offset of the beat-clock state inside the sync-payload flags byte.
const int kClockStateFlagShift = 2;

/// Mask of the beat-clock state bits once shifted into place.
const int kClockStateFlagMask = 0x03 << kClockStateFlagShift;

/// issue-123 step 4: the flags-byte bit that says this syncTick's beat
/// fields (beatPhase, isBeat, msToNextBeat, flywheelPhase, downbeat) come
/// from the host's ShowClock (`shc_enabled`, Pulse / Flash on screen).
/// Older clients read bits 0, 1 and 2..3 only, so it is invisible to them.
const int kShowClockBeatFlag = 0x10;

/// issue-177: flags-byte bit 6 — host's shared `ShowState` is holding
/// (`locked || holds || over`), so Pulse/Flow guests suppress beats and
/// inverted Flash guests turn OFF immediately instead of waiting out the
/// 2.5 s stale-torch timeout. Older clients ignore bit 6; older hosts write 0.
const int kShowHoldFlag = 0x40;

/// Decode whether the host signalled a ShowState hold in flags byte 74.
bool decodeShowHoldFlag(int flags) => (flags & kShowHoldFlag) != 0;

/// Decide whether an inverted group Flash guest should light its torch.
/// While the host is holding ([hostHold]), the inverted half turns OFF
/// immediately; against an older host ([hostHold] == false) it falls back to
/// the [_invertHoldStaleMs] cycling timeout.
bool shouldInvertedGuestTorchRun({
  required bool hostTorchOn,
  required bool hostHold,
  required int nowMs,
  required int lastHostTorchChangedMs,
  int staleMs = 2500,
}) {
  if (hostHold || hostTorchOn) return false;
  return nowMs - lastHostTorchChangedMs < staleMs;
}

/// Write the host ShowClock's beat into a syncTick payload [buf] (layout in
/// visualizer_screen `_buildSyncPayload`): beatPhase [48..52), isBeat [60],
/// msToNextBeat [62..66), flywheelPhase [66..70), all f32 LE. Returns the
/// flags byte (74) with [kShowClockBeatFlag] set and bit 0 (downbeat) taken
/// from the clock: set only on a beat that starts a bar. When [hold] is true,
/// `isBeat` and `downbeat` are cleared and [kShowHoldFlag] is set so both new
/// and legacy guests stay calm while the host holds. [buf] must hold at least
/// 75 bytes. Pure; the screen calls it only under `shc_enabled`.
int writeShowClockBeat(
  Uint8List buf, {
  required double phase,
  required double msToNext,
  required bool isBeat,
  required bool downbeat,
  required int flags,
  bool hold = false,
}) {
  final emitBeat = isBeat && !hold;
  final bd = ByteData.sublistView(buf);
  bd.setFloat32(48, phase, Endian.little);
  buf[60] = emitBeat ? 1 : 0;
  bd.setFloat32(62, msToNext, Endian.little);
  bd.setFloat32(66, phase, Endian.little);
  return (flags & ~(0x01 | kShowHoldFlag)) |
      kShowClockBeatFlag |
      (emitBeat && downbeat ? 0x01 : 0) |
      (hold ? kShowHoldFlag : 0);
}

/// Encode [state] into the flags-byte bits. Returns the bits already shifted,
/// ready to be OR-ed into the flags byte.
int encodeClockStateBits(BeatConfidence state) =>
    switch (state) {
      BeatConfidence.locked => 1,
      BeatConfidence.drifting => 2,
      BeatConfidence.searching => 3,
    } <<
    kClockStateFlagShift;

/// Decode the beat-clock state from a whole [flags] byte. A host that does not
/// carry the field (wire 0) yields [BeatConfidence.searching], which is what
/// the client defaulted to before the field existed.
BeatConfidence decodeClockStateBits(int flags) =>
    switch ((flags & kClockStateFlagMask) >> kClockStateFlagShift) {
      1 => BeatConfidence.locked,
      2 => BeatConfidence.drifting,
      _ => BeatConfidence.searching,
    };

// ── syncTick byte 75: host Swap A/B + Flash torch state (MS-07) ─────────────
//
// Byte 75 previously carried only bit 0 (`showingA = 1 / 0`). MS-07 extends
// unused bits 1..2 while leaving bit 0 untouched so legacy clients reading
// `(byte & 0x01) != 0` continue behaving bit-identically.

/// Mask for `SwapEffect.isShowingA` in syncTick byte 75 (bit 0).
const int kSyncByte75ShowingAMask = 0x01;

/// Mask for `FlashEffect.active` in syncTick byte 75 (bit 1).
const int kSyncByte75TorchOnMask = 0x02;

/// Mask indicating the host is actively running `EffectStyle.flash` (bit 2).
const int kSyncByte75TorchValidMask = 0x04;

/// Shift & mask for the 4-bit Flash accent position mask in syncTick byte 75
/// (bits 4..7, issue-128). Bit `p` (0..3) = bar position `p` is accented;
/// `0` = no standout (fallback to section stride). Legacy clients only inspect
/// bits 0..2 and ignore bits 4..7.
const int kSyncByte75AccentMaskShift = 4;
const int kSyncByte75AccentMaskBits = 0xF0;

/// Encode [showingA], [torchOn], [torchStateValid], and [flashAccentMask]
/// (0..15) into syncTick byte 75.
int encodeSyncTickByte75({
  required bool showingA,
  bool torchOn = false,
  bool torchStateValid = false,
  int flashAccentMask = 0,
}) {
  var b = showingA ? kSyncByte75ShowingAMask : 0;
  if (torchStateValid) {
    b |= kSyncByte75TorchValidMask;
    if (torchOn) b |= kSyncByte75TorchOnMask;
    b |= ((flashAccentMask & 0x0F) << kSyncByte75AccentMaskShift);
  }
  return b;
}

/// Decode host swap polarity, rear-torch state, and 4-bit Flash accent mask
/// from syncTick byte 75.
({
  bool showingA,
  bool torchOn,
  bool torchStateValid,
  int flashAccentMask,
}) decodeSyncTickByte75(int byte) {
  final showingA = (byte & kSyncByte75ShowingAMask) != 0;
  final torchStateValid = (byte & kSyncByte75TorchValidMask) != 0;
  final torchOn = torchStateValid && (byte & kSyncByte75TorchOnMask) != 0;
  final flashAccentMask = torchStateValid
      ? ((byte & kSyncByte75AccentMaskBits) >> kSyncByte75AccentMaskShift)
      : 0;
  return (
    showingA: showingA,
    torchOn: torchOn,
    torchStateValid: torchStateValid,
    flashAccentMask: flashAccentMask,
  );
}
