---
name: crowd-networking
description: Wire formats, UDP/NAN transport details and group-sync constraints for Crowd group mode. Use when working on lib/features/group_mode, lib/core/binary_protocol.dart, lib/core/udp_transport.dart, lib/audio/clock_sync.dart, lib/platform/ WiFi Aware / BLE channels, or the native WifiAwarePlugin (Kotlin/Swift) — i.e. anything touching phone-to-phone sync, packet layout, or peer discovery.
---

# Crowd — Networking / Wire Formats

## Transport

- UDP port **4444** both sides; host broadcasts `255.255.255.255`; clients **bind 4444** (not ephemeral).
- NAN passphrase is per room, derived from `roomId` (`WifiAwarePlugin.kt` ~:110, :317, :400);
  NAN data-path port 4445, NSD registration port 4447, data always on UDP 4444 (re-read the
  constants at `WifiAwarePlugin.kt:113-117` before relying on them).

## Packet layout

```
[Type:U8][Seq:U32LE][Len:U16LE][Payload:N]     # 7-byte header
```

- **AudioFeatures = 44 bytes** (11×F32: Env, Onset, Band0–5, RMS, Peak, Centroid).
- **SyncTick payload = 61 bytes** (v1 core): AudioFeatures(44) + BPM(F32) + BeatPhase(F32) + Conf(F32) + Energy(F32) + IsBeat(U8).
  A v2 extension is appended after byte 61 so pre-v2 clients still parse
  Flags byte 74: 0x01 downbeat, 0x02 drop edge, bits 2..3 beat-clock state (`gs_state_sync`),
  0x10 = the beat fields (bytes 48, 60, 62-69, 0x01) come from the host's ShowClock
  (issue-123, `shc_enabled`, non-Basic effect); a client with `shc_enabled` then fires on the
  host's `isBeat` instead of ticking its own clock. Old clients ignore 0x10.
  (`lib/core/binary_protocol.dart` & `lib/features/visualizer/visualizer_screen.dart`) — read them before changing the layout.
- **`JOIN_ACK` payload (MS-11):** JSON-encoded via `JoinAckCodec` (`lib/features/group_mode/join_ack_codec.dart`)
  through `_fitNanPayload(..., headerBytes: 7)` (<= 255 bytes on NAN). Additively carries host
  `groupSessionId` (UUIDv4, sanitized cleanly; legacy hosts yield `null`).

## SP2 group sync

Host-driven shared beat grid: `ClockSync` + `GridDescriptor` + `SwapScheduler`.
Kill switch: `grid_sync_enabled`.

## Constraints that still bind

- NAN-only transport.
- NAN data path ~4–8 peers/device.
- iOS 26+ with `com.apple.developer.wifi-aware` entitlement.
- Android SDF ↔ iOS Bonjour are **NOT** cross-compatible.
- Client must call `connect(peerId)` after JOIN_ACK.
- UDP isolate dies on app pause → restart on resume.
- `WAKE_LOCK` is in the manifest since issue-23 (before, the WifiLock step of
  `acquireMulticastLock` threw and no lock was held). Wi-Fi locks (LOW_LATENCY + HIGH_PERF) are for
  a group SHOW only (`NetworkLockService.acquire(show: true)`), behind `net_wifi_locks_enabled`
  (default 0), and `MainActivity` drops them in onPause. Home/discovery holds the multicast lock
  only. Check the lock state in `sync_ctx` before blaming sync math for group lag.

## Change procedure

1. Map the path first: `group_repository.dart` -> `binary_protocol.dart` -> `udp_transport.dart`
   -> `clock_sync.dart` / `time_sync.dart` / `grid_descriptor.dart` / `swap_scheduler.dart`.
2. Wire change: keep old builds in the same room working (unknown types ignored, lengths checked)
   or state the break explicitly. Update the packet layout above in the same change.
3. Every received field is untrusted: bounds-check `Len` and counts before reading.
4. Tests are pure Dart and deterministic: encode/decode round trip + malformed input
   (`test/core/binary_protocol_test.dart`), injected clocks + seeded loss/jitter
   (`test/audio/clock_sync_test.dart`), state transitions (`test/features/group_mode/`).
5. New sync behaviour sits behind a remote flag (like `grid_sync_enabled`); remember NULL in the
   config row means the Dart default, not "off".
6. Real radios are the owner's field test — list phones, steps and what to compare.
