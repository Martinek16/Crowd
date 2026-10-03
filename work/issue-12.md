# issue-12 — group mode: no crashes, NAN join that works, then tighter sync (owner 2026-10-01)

**Status:** batch 1 (guards) in the working tree on `fix/group-connect`, under review. Batch 2
(NAN data path, join robustness) in design. Sync work (host re-anchor, ts2, no black overlay,
present-time flip) is batch 3. Nothing field-tested.

## Symptom

Owner: group mode must not crash, phones must connect fast and stay in sync, and it must scale to
as many phones as possible.

## Evidence (read from code; APK checked with aapt2)

- The merged release manifest (`app-release.apk`, 2026-10-01 17:49) has no
  `CHANGE_NETWORK_STATE`. `ConnectivityManager.requestNetwork` therefore throws SecurityException.
  In `WifiAwarePlugin` it ran inside Aware callbacks (`onServiceDiscovered` on the client,
  `onPublishStarted` on the host, API 29+), where an exception kills the process. So a client
  that discovered a NAN room crashed. The same missing permission means the NAN data path and the
  Android hotspot join (`BlePlugin.joinNetworkApi29`) have never worked.
- The host never stored the `PeerHandle` of a PASSIVE subscriber, so every NAN message reply
  (JOIN_ACK, reject, pong, message-fallback sync) was dropped. A no-router join timed out after
  30 s.
- NAN messages arrive with address `""`. Every `sourceAddress ?? nanPeerId` key collapsed to
  `""`, so all NAN guests shared one rate limit, one member slot and one heartbeat clock.

## Batch 1 — pure guards, no flag

- `WifiAwarePlugin.kt`:
  - try/catch around both `requestNetwork` calls.
  - Store the `PeerHandle` in `forwardNanMessage`.
  - Add `onSessionConfigFailed`.
  - A duplicate attach closes the second session.
  - publish/subscribe replace the previous session, and `onSessionTerminated` only clears the
    slot it owns.
  - Data-path capacity (`maxDataPaths` / `freeDataPaths`) goes into the state map and logcat,
    gated per API level.
- `BlePlugin.kt`:
  - Reply-once guards on the hotspot start and the network join.
  - Unbind the process network on loss and on cleanup.
  - try/catch around `requestNetwork` and `connectGatt`.
  - Use a `ConcurrentHashMap` for GATT clients.
- `group_repository.dart`:
  - Map NAN address `""` to null.
  - Serialise `stop()` against the next start.
- `udp_transport.dart`: a failed send no longer tears down the socket isolate.

Expected effect: no crash on NAN discovery or publish, and no-router join works over NAN
messages. Sync then runs at 5 Hz per peer, or every N·25 ms (max 2 s) above 12 peers.

## Field test (owner)

Two Android phones with NAN support. Wi-Fi on, no network joined. Host creates a room, guest joins
from the list. Run:

```
adb logcat | grep -E "WifiAware|SecurityException|FATAL"
```

Expected:
- no FATAL;
- the guest receives JOIN_ACK within a few seconds;
- `data paths (publish): max=… free=…` is logged.

## Revert

```
git revert <batch-1 commit>
```
