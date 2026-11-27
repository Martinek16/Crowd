# 06 — Synchronization & Networking Audit

## 1. Transport Matrix (Android vs. iOS)

| Transport | Mechanism / Ports | Android Status | iOS Status | Evidence |
|---|---|---|---|---|
| **UDP LAN Broadcast & Unicast** | Port **4444** in dedicated Dart `Isolate`. Broadcasts to `255.255.255.255:4444` + active `/24` directed subnet (`x.y.z.255:4444`). | **Working** (requires `MulticastLock`; `MainActivity.kt:221-242`). | **Partially blocked:** `Info.plist` has `NSLocalNetworkUsageDescription`, **but `Runner.entitlements` omits `com.apple.developer.networking.multicast`** (required since iOS 14+ for broadcast/multicast). No WifiLock equivalent. | `udp_transport.dart:34,192-299`, `Runner.entitlements:1-12` |
| **Wi-Fi Aware (NAN) Discovery & L2 Messages** | Service `crowd_lightshow` (Android SDF) / `_crowd-sync._udp` (iOS). Follow-up msgs capped at **255 B**. API 33+ Instant Comm Mode behind `net_low_latency_enabled`. | **Working** on API 26+ hardware. | **Broken & incompatible:** `WifiAwareStub.swift` omits `isAvailable`, `sendNanDataAll`, `sendNanMessageMany` → `MissingPluginException` on Dart calls; `isNanSupported()` hardcodes `true` for all iOS ≥14.1; uses DTLS on iOS 14–25 & `advertisedTXTRecord` (invalid `NWListener` property); Android SDF ↔ iOS Bonjour do not interoperate. | `WifiAwarePlugin.kt:399-585`, `WifiAwareStub.swift:19-539`, `group_repository.dart:1783-1849` |
| **Wi-Fi Aware IPv6 Data Path** | Native `DatagramSocket` on port **4445**, DSCP EF `0xB8` (`AC_VO`), 64 KB buffers. | **Implemented, dark-launched OFF** (`nan_data_path_enabled`, API 29+). Falls back to L2 msg when chip cap hits 0. | **Disabled in Dart** (`di.dart:139` gates to `Platform.isAndroid`); Swift `connect` is a no-op stub. | `WifiAwarePlugin.kt:587-803`, `di.dart:138-145` |
| **mDNS / DNS-SD** | `_crowd-sync._udp` on port **4447** (data stays on UDP 4444). | **Partial:** `NsdManager` only starts inside NAN `onPublishStarted`/`onSubscribeStarted` — devices without NAN hardware never run mDNS! | **Broken:** `WifiAwareStub.swift:279,310` uses **`.tcp`** instead of UDP and emits `hostIp: ""` (`:327`). | `WifiAwarePlugin.kt:805-935`, `WifiAwareStub.swift:274-342` |
| **BLE GATT + Local-Only Hotspot** | Service `a1b2c3d4-...890`, Android char `...891`, iOS char `...892`. Starts hotspot only when `!hasWifiNetwork()`. | **Working** (`BlePlugin.kt`, API < 29 `addNetwork`; API 29+ `joinNetwork` intentionally returns `false`). | **CRITICAL COMPILE ERROR:** `BlePlugin.swift:114` has a stray `}` closing `class BlePlugin` early. Also missing `HotspotConfiguration` entitlement in `Runner.entitlements`. | `BlePlugin.kt:44-628`, `BlePlugin.swift:95,114-146` |
| **BT PAN & USB Tethering LAN** | Accepts `bt-pan`, `bnep*`, `rndis*`, `usb*` RFC1918/`169.254/16` IPv4; excludes `rmnet*`/`ccmni*`/`pdp*`. | **Working** (Issue 69). | Works for `en*` (subject to missing multicast entitlement). | `connectivity_checker.dart:32-146` |
| **QR / Invite Code** | `https://crowdapp.live/join/{CODE}` (6-char code, 4 h TTL). | **QR works via `mobile_scanner`** (`3 s` scan window + UDP broadcast fallback). **Manual code entry unreachable** (`GroupModeScreen` dead); no App Links. | Same Flutter scanner; no Universal Links. | `qr_scanner_screen.dart:46-121`, `group_mode_screen.dart` |

---

## 2. Wire Protocol, Lifecycle & Clock Synchronization

- **Wire Framing (`lib/core/binary_protocol.dart`):**
  - **v1 (7 B header — ONLY framing emitted live):** `[Type:U8][Seq:U32LE][Len:U16LE][Payload]`.
  - **v2 (16 B header `'CRWD'` + FNV1a-32 `eventHash`):** Implemented and tested, **0 callers pass `v2Framing: true`**.
  - **Dead engine:** `ScheduledCueEngine` (`scheduled_cue_engine.dart`, 22 B `0x25` cue / `0x26` abort) has **0 runtime callers**.
- **SyncTick Payload (`visualizer_screen.dart:560-596, 4134-4360`):** **100 bytes** (+ 7 B v1 header = **107 B UDP payload**): 44 B `AudioFeatures` + 17 B v1 beat + 14 B v2 ext (`syncVersion=0x04`, bar/beat/section/flags) + 1 B `swapState` + 1 B `brightness` + 22 B `GridDescriptor` (`hostTimeMs`, `anchorHostMs`, `swapStride`, `paletteSeed`, `epoch`, `hostLeadMs`) + 1 B `sectionLevelWire`.
- **Host/Client Lifecycle & Recovery:**
  - Host broadcasts `roomAnnounce` every **1 s** (Issue 72) and `heartbeat` every **3 s**; prunes silent guests after **45 s** (`GuestRoster`, `maxKnown = 1024`). **No explicit client leave packet exists.**
  - Client discovery (`DiscoveryRescanSchedule`, `net_fast_discovery_enabled=1`): **4 s** burst for **32 s**, then **12 s** steady; NAN resubscribe max every **16 s**; `roomTtl = 8 s`. Join retries at `[0, 6000, 15000]` ms (30 s timeout); host `JoinRateLimiter` caps at **5 attempts / 60 s** (`maxSources = 256`).
  - Client pins `_allowedHostAddress` + `hostNanIpv6` (source IP allowlist), dedupes `seq` (`_seqReorderWindow = 64`), and re-syncs on host restart (`seq` backward > 64).
  - **Single-host star topology (no failover):** Host silence > **5 s** triggers exponential auto-rejoin (`2 s → 30 s`), coasting on `GridDescriptor` up to **30 s** (`_gridCoastMs = 30_000`) before declaring host gone at **2 min**.
  - **Guest backgrounding gap:** Only host runs a foreground service (`AudioCaptureService`); guests lack a FGS, so OS Doze kills backgrounded client UDP sockets.
- **Clock Sync & Scheduling:**
  - **Live default (`ClockSync`):** One-way **4,000 ms** sliding minimum of `localRecvMs - hostSendMs` (zero extra packets, absorbs 5–15 ms cross-transport delay bias).
  - **Dark (`TimeSync`, `ts2_enabled=0`):** Two-way 4-timestamp NTP (10 s min-RTT window, 3 ms/s slew, 25 ms snap), 8-ping join burst @ 60 ms then 1 Hz.
  - **Dark (`BasicShowLink`, `basic_group_enabled=0`):** JSON capability negotiation (`0x62`) + 5 Hz cue plan push.
  - **Dark (`net_low_latency_enabled=0`):** Socket/callback-boundary `rxMs` timestamping + client→host unicast + Android 13 NAN Instant Comm.
  - **Grid steering (`SwapScheduler`):** `grid_sync_enabled` is `0` in `1.7.3.json` (`FLAGS_AUDIT.md:456`); when on, anchors parity deterministically (`byte75 ^ sendIdx.isOdd`).

---

## 3. Android Radio HAL Hardening (Issues 23, 70, 72)

- `MainActivity.kt` (`CrowdWifiLock`), `WifiAwarePlugin.kt` (`CrowdWifiAware` + `crowd-nan-send`), and `BlePlugin.kt` (`CrowdBle`) isolate blocking HAL calls onto dedicated `HandlerThread`s with `Throwable` protection, session generation counters, and serialized `LocalOnlyHotspot` guards.
- `NetworkLockService` refcounts `MulticastLock` + `WIFI_MODE_FULL_LOW_LATENCY` + `WIFI_MODE_FULL_HIGH_PERF` (`net_wifi_locks_enabled=1`, `WAKE_LOCK` manifest permission) and pauses Wi-Fi locks on `onPause`.
- `AppHealthDiagnostics` (`RadioCircuitBreaker`: 400 ms stall threshold, trips after 2 errors/stalls or 1 timeout for 60 s cooldown) stops dead-radio devices from freezing Home discovery.

---

## 4. Scalability Engineering Assessment (Evidence-Based)

*Constants governing load: Host `syncTick` = **30 Hz peak / 20 Hz normal / 8 Hz silent** (107 B). UDP fan-out rotates `ceil(N/4)` unicasts when `N > 12` (`_unicastRotateThreshold = 12`) + **2 broadcasts/tick** (`255.255.255.255` + `/24` subnet). Control packets (`heartbeat` 3 s, `settingsSync` 5 s, `basicShow` 5 Hz) do **full `N` unicast fan-out** (`group_repository.dart:1757`). Soft UI caps: Wi-Fi = **20**, NAN DP = **12**, NAN msg/Hotspot = **8**, easter egg = **50**.*

| Scale Tier | Viability Today | Host TX Load (30 Hz Peak, `B=1`) | Client→Host Load (`ts2=ON`) | Bottlenecks & Failure Modes |
|---|---|---|---|---|
| **2 devices** | **Viable (Android)** | `90 pkt/s` (~10 KB/s) | `1 ping/s + 1 pong/s` | AP DTIM power-save can add 100–500 ms jitter without `net_wifi_locks_enabled=1`. |
| **5–10 devices** | **Viable (Wi-Fi); Tight (Hotspot/NAN)** | `330 pkt/s` (~35 KB/s) | `9 ping/s + 9 pong/s` (join burst `150 pkt/s`) | Android SoftAP caps around **8–10 STAs**. NAN chip `numberOfSupportedDataPaths` caps around **4–8 peers**, spilling others to 5 Hz NAN messages. |
| **20–30 devices** | **Wi-Fi LAN only** (must lift `hostMaxGuests=20`) | `300 pkt/s` (quarter-rotated) + `+155 pkt/s` if `basic_group_enabled` | `29 ping/s + 29 pong/s` (join burst `~480 pkt/s`) | Every broadcast transmits **twice** at 802.11 basic rate (1–6 Mbps); venue APs often drop broadcast or enable **client isolation**; NAN-only cadence degrades to 1.3–2 Hz. |
| **100 devices** | **High risk / Unverified** (exceeds cap 20/50) | `810 pkt/s` + 101-pkt control bursts + `+505 pkt/s` if `basic_group` | `198 pkt/s` steady; join storm `~1,650 pings/s` + `400+` L2 broadcasts | **Join broadcast storm** saturates airtime; `UdpTransport` allocates a `SendPort` Map per packet (`810+` IPC msgs/s); if `ts2=ON` & `net_low_latency=OFF`, pings broadcast over L2! |
| **500+ devices** | **Architecturally unviable** | `3,810 pkt/s` (~408 KB/s) + 500-pkt bursts + `+2,500 pkt/s` if `basic_group` | `1,000 pkt/s` steady; join storm `~8,300 pkt/s` | `JoinRateLimiter.maxSources = 256` thrashes; single-phone Wi-Fi TX queue + Dart Isolate IPC collapse; single Wi-Fi AP collapses under 500 STAs + broadcast flooding. |

---

## 5. Verification Status: Offline Tests vs. Physical Hardware

- **Verified Offline (Fact):** `binary_protocol_test.dart` (incl. 2,000-iter fuzz), `binary_protocol_v2_test.dart`, `group_repository_test.dart` (22 tests), `group_repository_datapath_test.dart` (17 tests), `sync_loopback_test.dart` (7 tests), `guest_roster_test.dart` (16 tests), `clock_sync_test.dart` (6), `time_sync_test.dart` (18), `grid_descriptor_test.dart` (9), `swap_scheduler_test.dart` (7), `sync_telemetry_test.dart` (35), `app_health_diagnostics_test.dart` (11), `BeatClickPlayer.kt` + `tools/sync_clicks.py --selftest` (<1.5 ms synthetic error).
- **Unverified on Physical Hardware (Critical Gaps):**
  1. **`work/issue-24.md` M1 2-phone acoustic click test is explicitly unrun** (results table blank) — zero empirical proof of `net_wifi_locks_enabled` impact or actual phone-to-phone flash offset.
  2. **NAN data-path chip limits (`WifiAwarePlugin.kt:985`)** and `setup_screen.dart` group size tiers (`12` / `8`) are explicitly marked *"reasoned, not measured"*.
  3. **`ts2_enabled` and `net_low_latency_enabled`** have never been enabled in fleet config.
  4. **Zero >2-phone load tests** exist anywhere in the repo.
  5. **iOS networking** is uncompiled/unverified and has known syntax/entitlement/stub defects.
