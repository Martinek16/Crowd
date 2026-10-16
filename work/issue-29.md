# Issue 29: Group Mode Connection Speed & Clock-Sync Latency Reduction

## Problem
1. **Asymmetric Client -> Host UDP Routing (`group_repository.dart:1566-1586`)**:
   On LAN / Hotspot without a NAN link, `GroupRepository.sendSyncPacket` routed all client-to-host packets (`timeSyncPing`, `heartbeat`, `basicShow`) exclusively via UDP broadcast (`255.255.255.255:4444`), even when the host's IPv4 address was known from discovery or `joinAck`. Meanwhile, the host answered `timeSyncPing` via UDP unicast (`_handleTimeSyncPing`). Because 802.11 broadcast frames are buffered for the AP's DTIM beacon interval (20–100 ms) and transmitted at the lowest basic rate while unicast is immediate, two-way `TimeSync` (`ts2`) suffered a systematic path-asymmetry offset error of $(\text{delay}_{\text{bcast}} - \text{delay}_{\text{ucast}}) / 2$.
2. **UI-Thread Jitter in Packet Receive Timestamps (`udp_transport.dart`, `WifiAwarePlugin.kt`, `WifiAwareStub.swift`, `group_repository.dart`, `visualizer_screen.dart`)**:
   Incoming packets were timestamped on the Flutter main UI isolate (`DateTime.now().millisecondsSinceEpoch` in `_handleTimeSyncPing`, `_onUdpPacket`, `_parseSyncPayload`, and `_noteSyncRx`) *after* crossing the UDP background isolate `SendPort` or Android `mainHandler.post` + Flutter `EventChannel`. Any 16 ms frame rasterization or GC pause on the UI thread injected 5–20 ms of synthetic jitter into `ClockSync` (`ow`), `TimeSync` (`ts2`), and `sync_rx` age telemetry.
3. **Android 13+ NAN Instant Communication Mode & LKG Config Cache (`WifiAwarePlugin.kt`, `di.dart`)**:
   - `WifiAwarePlugin.kt` did not enable `setInstantCommunicationModeEnabled(true)` on Android 13+ (API 33 / TIRAMISU) during `publish` and `subscribe`, missing faster NAN discovery, `JOIN_REQUEST`/`JOIN_ACK`, and low-latency NAN L2 follow-up messages.
   - `cachedRemoteConfigValue` in `lib/app/di.dart` only checked `'remote_config_cache'` (from the legacy `remote_config` table) and ignored `'dsp_config_lkg_v1'` (where `SupabaseService.fetchDspConfigV2` stores the active `dsp_config` v2 row), preventing pre-show flags in `dsp_config` v2 from being read before entering `VisualizerScreen`.
4. **Latent `LateInitializationError` on Client Visualizer Entry (`visualizer_screen.dart:803`)**:
   `VisualizerScreen.initState` called `_groupRepo.startBasicClient(widget.session!)` at line 803 before `_groupRepo = ref.read(groupRepositoryProvider)` was initialized at line 812.

## Changes
All new runtime transport behavior is gated behind a single dark-launch flag **`net_low_latency_enabled`** (default OFF / `0.0` in Dart):
1. **`lib/core/binary_protocol.dart` & `lib/core/udp_transport.dart`**:
   - Added optional `int? receivedAtMs` to `BinaryPacket` and `BinaryPacket.fromBytes`.
   - Stamped `rxMs: DateTime.now().millisecondsSinceEpoch` immediately upon `socket?.receive()` in `UdpTransport._isolateEntryPoint`.
2. **`android/app/src/main/kotlin/com/crowd/lightshow/WifiAwarePlugin.kt` & `ios/Runner/WifiAwareStub.swift`**:
   - Stamped `rxMs` (`System.currentTimeMillis()` / `Date().timeIntervalSince1970 * 1000`) at the socket / callback receive boundary before posting to the main thread.
   - Configured outgoing NAN DatagramSocket with `trafficClass = 0xB8` (DSCP Expedited Forwarding / IPTOS_LOWDELAY), mapping packets directly to 802.11e WMM `AC_VO` (Voice queue) on Wi-Fi chipsets to bypass background queues.
   - Increased socket send and receive buffers (`socket.receiveBufferSize = 65536`, `socket.sendBufferSize = 65536`) to absorb GC pauses on older devices.
   - Assigned `Process.THREAD_PRIORITY_MORE_FAVORABLE` to both the receive socket thread and `crowd-nan-send` `HandlerThread` so network I/O is not starved by UI or capture loads.
   - Added optional `instantMode` argument to `publish` and `subscribe`; on Android API 33+ (`Build.VERSION_CODES.TIRAMISU`), calls `setInstantCommunicationModeEnabled(true)` wrapped in `try/catch`.
3. **`lib/platform/channels/wifi_aware_channel.dart` & `lib/app/di.dart`**:
   - Threaded `bool instantMode = false` through `WifiAwareChannel.publish` and `subscribe`.
   - Updated `cachedRemoteConfigValue` in `lib/app/di.dart` to check `'dsp_config_lkg_v1'` first and fall back to `'remote_config_cache'`.
   - Wired `netLowLatencyEnabled` into `groupRepositoryProvider`.
4. **`lib/features/group_mode/group_repository.dart`**:
   - Added `netLowLatency` flag (pre-show via `netLowLatencyEnabled` + mid-session via `configureBasic(cfg)`).
   - Tracked `_hostUdpAddress` (`InternetAddress?`) for the client from `startBasicClient`, `sendJoinRequest`, `updateHostAddress`, and incoming UDP `joinAck` packets; cleared in `_stop()`.
   - When `netLowLatency` is ON, client-to-host UDP sends (`sendSyncPacket`, `sendRejoinRequest`) transmit unicast to `_hostUdpAddress` **plus** the `255.255.255.255:4444` broadcast fallback (preserving compatibility with AP client isolation while letting `TimeSync` min-RTT pick the fast unicast reply).
   - Passed `receivedAtMs: (event['rxMs'] as num?)?.toInt()` in `_onNanData`, and consumed `packet.receivedAtMs` in `_handleTimeSyncPing` when `netLowLatency` is ON.
5. **`lib/features/visualizer/visualizer_screen.dart`**:
   - Fixed `_groupRepo.startBasicClient` ordering in `initState()` so it runs after `_groupRepo = ref.read(groupRepositoryProvider)`.
   - Consumed `packet.receivedAtMs` (when `_groupRepo.netLowLatency` is ON) in `_onUdpPacket` (`timeSyncPong`), `_parseSyncPayload` (`_clockSync.addOneWaySample`), and `_noteSyncRx`.
   - Logged `'nll': cfgNum('net_low_latency_enabled')` in `remote_cfg` telemetry.

## A/B Expectations & Revert
- **Enable**: `tools/cfg_write.sh set net_low_latency_enabled=1`
- **Expected telemetry movement**: Lower `rttMs` and `clockErrMs` in `grid_diag`, smaller `age` (`p50`/`p95`) in `sync_rx`, and faster `join_to_sync_ms` on Android 13+ NAN and Wi-Fi LAN sessions.
- **Revert / Kill switch**: `tools/cfg_write.sh set net_low_latency_enabled=0`

## Verification
- `flutter analyze --no-pub`: No issues found! (0 errors, 0 warnings, 0 infos).
- `python .claude/hooks/verify.py`: PASS (8 test targets, 902 tests green).
- `software-architect`, `adversarial-reviewer`, `security-robustness-reviewer`: PASS.

