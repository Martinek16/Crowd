# Issue 69 — Offline/No-Wi-Fi Device Testing Support (Tethering Group Mode & USB Supabase Sync) (`1.7.2+148`)

## Problem
Devices with a failed Wi-Fi/NAN adapter (such as the Samsung Galaxy Z Fold4 test phone where Bluetooth and USB tethering/ADB work, but Wi-Fi hardware is dead) hit two blockers during solo and multi-device testing:
1. **Group Mode blocked without Wi-Fi:** `ConnectivityChecker.hasWifiNetwork()` only accepted `wlan*`, `en*`, `eth*`, `ap*`. Even when connected over Bluetooth PAN (`bt-pan`, `bnep*`) or USB RNDIS (`rndis*`, `usb*`) with a private IPv4 address, `SetupScreen` stayed `LinkTier.offline` (disabling the Public show toggle), `GroupRepository` tried to start an unusable `LocalOnlyHotspot`, and UDP broadcasts only targeted `255.255.255.255` (which Android often drops or routes past when cellular `rmnet*` is active).
2. **Offline telemetry & ShowLog unreachable on release APKs:** `SupabaseOutbox` wrote to internal `getApplicationDocumentsDirectory()/supabase_outbox` (inaccessible to `adb` without `run-as` on release builds), `SupabaseService.upsertShowLog()` dropped failed offline writes instead of queueing them, and there was no unified USB script to push config and pull/replay offline logs to Supabase.

## Changes
1. **Tethering LAN Detection & Directed Subnet Broadcasts (`lib/core/connectivity_checker.dart`, `lib/features/group_mode/group_repository.dart`):**
   - Extracted pure static helpers `isLocalLanInterfaceName`, `isPrivateIpv4`, `ipv4SubnetBroadcast`, `extractSubnetBroadcasts`, and `localSubnetBroadcasts()` in `ConnectivityChecker`.
   - `hasWifiNetwork()` now accepts Bluetooth PAN (`bt-pan`, `bnep*`) and USB tethering (`rndis*`, `usb*`) alongside `wlan*`/`en*`/`eth*`/`ap*` when carrying a private/link-local IPv4 address, while keeping cellular (`rmnet*`, `ccmni*`, `pdp*`) excluded.
   - `GroupRepository` refreshes active mobile `/24` directed subnet broadcast addresses (`x.y.z.255`) on discovery/hosting/transport restart and fans out UDP broadcasts to both `255.255.255.255` and each active local `/24` subnet broadcast address.
2. **USB-Accessible Outbox & Offline `show_logs` Queueing (`lib/core/supabase_outbox.dart`, `lib/core/supabase_service.dart`, `lib/features/visualizer/visualizer_screen.dart`):**
   - Added `SupabaseOutbox.keepLocal` (`outbox_keep_local` key from `probe_on` via `BeatProbe.readOverrides()` at `SupabaseService.init()`, in `_dir()`, and in `VisualizerScreen._fetchAndApplyRemoteConfig()`).
   - When `outbox_keep_local >= 0.5` on Android, `SupabaseOutbox` stores its queue in `/sdcard/Android/data/com.crowd.lightshow/files/supabase_outbox/` as the single active queue (normal production users have no `probe_on` and stay unchanged).
   - Updated `SupabaseService.upsertShowLog()` to queue failed network writes into `SupabaseOutbox` (`table: 'show_logs'`, `mode: WriteMode.upsert`, `onConflict: 'session_id'`, `dedupKey: 'show_logs_$sessionId'`).
3. **USB Sync Tool (`tools/device/usb_sync.py`):**
   - `push-config`: fetches/reads active `dsp_config` for `pubspec.yaml`'s version and pushes `/sdcard/Android/data/com.crowd.lightshow/files/probe_on` with `showlog_enabled=1`, `showlog_keep_local=1`, `outbox_keep_local=1`.
   - `pull-upload [--dry-run]`: pulls `show_logs` and `supabase_outbox` over `adb`, uploads un-uploaded `part_*.jsonl.gz` parts to Storage `show-logs` (`409` treated as success) and renames them `*.uploaded` on the phone, replays `supabase_outbox/*.json` in strict `<seq>` order to PostgREST (`409` on `insert` treated as success) and removes uploaded files after local backup, stopping immediately on error without deleting un-uploaded device files.
4. **Tests (`test/core/connectivity_checker_test.dart`, `test/core/supabase_outbox_test.dart`, `test/features/group_mode/group_repository_test.dart`, `tools/device/test_usb_sync.py`):**
   - Added unit tests for interface classification, `/24` subnet broadcast extraction and fan-out, external outbox switching, offline `upsertShowLog` queueing, and `usb_sync.py` replay/idempotency/error-preservation.
