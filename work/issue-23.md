# issue-23 — group sync quality, step M0: tools to measure it (owner 2026-10-05)

**Status:** on `feat/sync-m0`, not built, not field-tested. Spec:
[`work/crowd-sync-kakovost-spec.md`](crowd-sync-kakovost-spec.md) (owner). This issue covers M0
only: measurement. No sync behaviour changes with every flag at 0. Two lock-hygiene fixes
are NOT flagged (owner's OK needed, see "Unflagged").

## Request

M0 of the spec: WAKE_LOCK; both Wi-Fi locks; screen on and a foreground service during the
show (check); telemetry (model, Android version, NAN support, channel, clock source, clock
error, confidence, per-beat display time in host time, join time, calm time and reason); a
debug click on every beat with a different tone per phone; a Python script that finds the
clicks in a laptop recording and prints phone-to-phone differences per beat (p50/p95/max).

## What existed (checked before building)

- Shared beat grid (SP2): `SwapScheduler` + `ClockSync` (one-way) + `TimeSync` (ts2, dark),
  `grid_sync_enabled` (NULL in the live row ⇒ Dart default ON). The spec's "plan" (2.1) is
  largely this. Not touched here.
- Telemetry: `app_sessions` already has device_model, os_version, api_level, role.
  `grid_swap` (per swap, host time) and `grid_diag` (client, every 3 s: offset, rtt, age) exist.
  `join_attempts` has the join → ack latency.
- Screen: `WakelockPlus.enable()` for every role in the visualizer's initState.
- Foreground service: only the HOST runs one (`AudioCaptureService`, type microphone, started
  with mic capture). A guest never captures, so it never has one. **Not changed** (see Open).
- Wi-Fi lock: the code tried to hold one, but the APK had no WAKE_LOCK (aapt2 on 1.6.7+108),
  so `WifiLock.acquire()` threw and the lock was never held.

## Changes

| Flag (default 0) | What it does |
|---|---|
| `net_wifi_locks_enabled` | A group SHOW holds LOW_LATENCY (API 29+) **and** HIGH_PERF Wi-Fi locks, each in its own try/catch with a log line. 0 = multicast lock only, which is what every phone has effectively run so far. |
| `sync_tel_enabled` | `sync_ctx` event (role, NAN support, locks held, tone; logged only when its content changes); `grid_diag` gains `src` (ts2/ow), `err` (ts2 rtt/2; -1 for one-way, whose bias is unobservable), `bconf` (host beat confidence); `sync_sum` event at session end: per-beat host times (delta-coded, max 4000), unsynced ms by reason (`off`, `eff`, `basic`, `no_grid`, `coast`, `lost`), first-copy sync ticks per channel (`nm` NAN message, `nd` NAN data, `udp`), `join_sync_ms` (first join request → first beat shown off a fresh grid). |
| `sync_click_enabled` | Every phone plays a 25 ms tone 300 ms after each beat of the shared grid. Debug only — audible. The player stops on app pause and restarts on resume; click counts add up across runs. |

- `AndroidManifest.xml`: WAKE_LOCK.
- `MainActivity.kt`: two Wi-Fi locks, `setWifiLocks`, lock state returned to Dart;
  click channel methods. The Wi-Fi locks are dropped in `onPause` and taken back in `onResume`
  (only while wanted); `onDestroy` releases everything.
- `BeatClickPlayer.kt` (new): a streaming AudioTrack places each click by
  `AudioTrack.getTimestamp`, so per-phone output latency does not enter the measurement. Late
  clicks are dropped and counted. The timestamp is re-read every 5 ms block and each click is
  turned into a frame only in the block before it plays, so a stall between queueing and
  playing does not shift it; a track that dies mid-run is reported as
  `click.dead` in `sync_sum`. `clickAt` accepts only -1 s..+10 s from now, queues capped at
  64; `stop()` waits at most 50 ms (it runs on the main thread).
- `network_lock_service.dart`: flag, `heldLocks` for telemetry. Wi-Fi locks are for a group
  SHOW only: the visualizer (non-solo) calls `acquire(show: true)`; Home / group_mode
  discovery `acquire()` takes the multicast lock only. The visualizer no longer calls
  `release()` for solo: it never acquired, and that pre-existing refcount bug dropped the
  reference Home held.
- `swap_scheduler.dart`: `currentBeatIndex`.
- `sync_telemetry.dart` (new, pure): beat-crossing detection (same jitter rule as the swap),
  the summary, the tone table.
- `beat_click_service.dart` (new): Dart side of the click.
- `session_event_logger.dart`: `logSyncContext`, `logSyncSummary` (written past the event cap,
  like session_end), optional `grid_diag` fields.
- `group_repository.dart`: `consumeJoinRequestedAtMs()` — first request of an attempt (retries
  within 60 s join it), taken once at the first synced beat, so a quick leave/rejoin starts a
  new attempt.
- `visualizer_screen.dart`: wiring — config, per-frame `_syncBeatTick`, channel count on the
  first copy of each tick, session-end summary. `_closeSession` awaits the click player only
  when it runs, so with the flag off `finish()` stays in the synchronous head as before.
  `sync_ctx` is logged after the native lock answer, so `locks` is what is held.
- `tools/sync_clicks.py` (new): click finder + per-beat differences, `--selftest`. Tones
  2900–5400 Hz in 250 Hz steps (11): a distorting speaker's 2nd/3rd harmonics land above every
  tone and its guard bands. Fewer tones found than `--phones` FAILS. Judged only where every phone clicks; inside that span a beat
  with a phone more than `--pair-ms` (150) off is MISSING and fails the test.

What the click measures: when each phone's render loop crossed the beat on its own estimate of
host time (clock + grid error).

**The host's microphone hears every click** (25 ms, 2.9–5.7 kHz, 300 ms after each beat). The
phone-to-phone spread stays valid, but DSP/beat telemetry from click sessions is not
comparable with real shows — never mix them. Not measured: display/panel latency, and DAC/speaker delay
after the reported audio timestamp (a few ms; vendor dependent). Resolution of the script
(selftest with a snare on every click): one onset p95 1.5 ms, max 3 ms.

## A/B expectation

- `net_wifi_locks_enabled` 0 → 1: the click spread drops if Wi-Fi power-save (DTIM buffering)
  is what delays the ticks, on UDP mostly. NAN message paths may not move. Battery: higher radio
  draw while a group screen is open.
- The other two flags measure; they change no visuals. `sync_click_enabled` makes sound.

## Verification

- `test/core/sync_telemetry_test.dart`: beat crossing (jitter hold, timeline drop, epoch
  change, stall), cap, frame clamp, join time edges, channel, tone table = the Python table.
- `python tools/sync_clicks.py --selftest`: (1) 3 synthetic phones (+0/+7/−12 ms, 2 ms jitter,
  one with 2nd/3rd harmonics) over noise, kick and snares: no phantom phone, all clicks found,
  offsets recovered within 1 ms; (2) a phone 200 ms late on every 5th beat: MISSING, FAIL.
- `test/core/sync_logger_test.dart`: grid_diag has exactly the old keys with the flag off;
  `sync_sum` survives the 5000-event cap and session_end stays last.
- `test/platform/network_lock_service_test.dart`: lock ownership / refcount.
- Not tested: anything on a phone (Kotlin compiles in the harness only).

## Open

- Guest foreground service: a guest has none. With the screen on and the app in front that is
  fine for a show; it matters for M5 (background/lock). A guest service needs its own FGS type
  (`connectedDevice`; `microphone` would throw without mic use). Owner decision.
- `grid_sync_enabled` is NULL in the live row (Dart default ON). Measurements run on that.

## Unflagged (owner's OK needed)

Both run with every flag at 0; both are resource fixes, not sync behaviour:
- `visualizer_screen.dart` dispose: no `NetworkLockService.release()` for a SOLO show. It never
  acquired, so the old release took away the multicast lock the Home discovery screen held, and
  Home stopped hearing room beacons until it re-acquired.
- `MainActivity.onDestroy`: releases the multicast/Wi-Fi locks instead of leaving them to the
  finalizer when the activity dies and the process lives on.

Revert either by hunk if unwanted.

## Config

Live row id 10 (`dsp_config` v2, JSONB params, written by SQL; no migration, one-table rule) now
carries `net_wifi_locks_enabled=0`, `sync_tel_enabled=0`, `sync_click_enabled=0`.

## Follow-up

M1 prep (receive statistics, `sync_click_devices`, `--json/--table`) and the M1 runbook:
work/issue-24.md. Merged to main 2026-10-05 with the owner's OK, including the unflagged fixes.

## Revert

```
tools/cfg_write.sh set net_wifi_locks_enabled=0 sync_tel_enabled=0 sync_click_enabled=0
git revert <commit>
```
