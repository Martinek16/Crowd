# Issue 33: Secure Zero-Config Protocol & Scheduled Cue Engine

## 1. Context & Motivation
Crowd connects phones (and in future, master show consoles / PCs) for synchronized light shows across both small ad-hoc groups (3 phones) and stadium-scale gatherings (1,000+ phones).
Key requirements from analysis:
1. **Perception Threshold:** Human visual flash fusion occurs under 10–15 ms. Target synchronization error: **$\le 5 - 8$ ms**.
2. **Scheduled Cues (Time-Triggered Architecture):** Network jitter (5–80 ms) is eliminated by scheduling swaps at future timestamps ($T_{\text{target}}$) rather than reactive commands ("swap now").
3. **Magic Signature & Event Security:** Rejection of rogue LAN/WiFi packets via a 4-byte magic signature (`CRWD` = `0x43525744`), protocol versioning, and event-hash token matching.
4. **Zero-Uplink Scalability:** For 1,000+ devices, clients never transmit responses (no ACKs/pings) to avoid CSMA/CA airtime collapse; passive one-way minimum-filtered clock synchronization (`ClockSync`).
5. **Live Sound Adaptability & Drop/Silence Safety:**
   - Horizont napovedovanja je omejen na en sam prihajajoči udarec (~100–300 ms).
   - `PacketType.cueAbort` (0x26) takoj prekliče načrtovane bliske in ustavi coasting ob tišini ali breakdownu.

## 2. Components Implemented

### A. Secure Wire Framing (`lib/core/binary_protocol.dart`)
- `BinaryPacket` magic header and backward compatibility:
  `[Magic: 4B = 'CRWD'] [Version: 1B = 0x02] [EventHash: 4B] [PacketType: 1B] [Seq: 4B] [PayloadLen: 2B] [Payload: NB]`
- `PacketType.scheduledCue (0x25)`:
  - `masterTimestampMs` (u64): Master sender timestamp for ClockSync
  - `targetCueMs` (u64): Future target timestamp when visual transition must trigger
  - `bpmX10` (u16): Tempo for local drift coasting (clamped, safe on NaN)
  - `effectId` (u8): Target effect
  - `paletteId` (u8): Target palette seed
  - `epoch` (u16): Bumps on re-anchor
- `PacketType.cueAbort (0x26)`:
  - Instantaneous kill switch for drops/breakdowns/silence.

### B. Scheduled Cue Engine (`lib/audio/scheduled_cue_engine.dart`)
- Receives `ScheduledCue` packets and synchronizes timebase via one-way `ClockSync`.
- Eliminates visual jitter: polls frame-aligned local target instant.
- Double-fire guard: late packets arriving after coasting took over are cleanly dropped.
- Coasting timeout (`kMaxCoastMs = 4000`): stops coasting after 4s without packets to prevent infinite drift.
- `abortCue()`: emergency cancellation of pending cues and coasting.

## 3. Verification & Tests
- `test/core/binary_protocol_test.dart` (30/30 green)
- `test/core/binary_protocol_v2_test.dart` (3/3 green)
- `test/audio/scheduled_cue_engine_test.dart` (7/7 green)
- `flutter analyze --no-pub lib/ test/`: No issues found!
