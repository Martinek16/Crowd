# issue-24 — group sync M1: field baseline, Wi-Fi locks off vs on (owner 2026-10-05)

**Status:** runbook ready, nothing run. Spec step M1 of
[`work/crowd-sync-kakovost-spec.md`](crowd-sync-kakovost-spec.md). Measure only — no behaviour is
tuned here. Tools from issue-23 (M0) plus the receive statistics and the click device list added
on `feat/sync-m1-prep` (below).

## What M1 must produce

For each case — Wi-Fi locks OFF and ON (`net_wifi_locks_enabled` 0 / 1) — from 3 runs of 70 s:
- click test: phone-to-phone spread per beat, p50 / p95 / max, missing beats;
- sync-tick reception on the guest, per channel: spacing between arrivals (p50/p95/max +
  histogram, burst share), age at arrival (p50/p95/max), loss.

## Added for M1 (`sync_tel_enabled`, dark)

- `sync_sum.rx.<channel>` on the GUEST, from every copy of every host sync tick before the
  cross-channel dedupe (`nm` NAN message, `nd` NAN data path, `udp`):
  - `n`, `dup` (same seq again on the same channel);
  - `gap` p50/p95/max ms and `gap_hist` — buckets `<10, 10–50, 50–150, 150–300, 300–450,
    450–600, ≥600` ms — plus `burst` = share of gaps < 10 ms. Ticks that pile up and arrive
    together every ~524 ms read as `gap.p50` near 0, `gap.p95` ~520, `burst` high and the
    450–600 bucket full;
  - `age` p50/p95/max = host-clock estimate at arrival − host send time (bytes 77..85 of the
    tick). `age_clock` says which clock: `ow` (one-way, the live default) gives the delay ABOVE
    the fastest packet of the last 4 s, `ts2` the full one-way delay;
  - `loss` = sequence numbers missing between the first and the highest seen (a host restart
    opens a new segment). A second copy of one of the last 128 ticks on the same channel —
    UDP sends unicast AND broadcast, the broadcast often held back to the AP's DTIM beacon —
    is counted in `dup`, not as a sample, so it adds no fake burst. Exact for `udp` / `nd`,
    where every tick is sent; a tick lost on unicast but caught by broadcast is not lost.
- `sync_sum.tx` on the HOST: ticks sent per channel. NAN messages carry only every ~6th tick
  (5 Hz), so for `nm` the loss is `1 − guest rx.nm.n / host tx.nm`.
- `sync_click_devices` (list of device ids, or a comma string; an entry of 8+ characters matches
  as a prefix): `sync_click_enabled` now clicks ONLY on these devices. No list → no click.
- `tools/sync_clicks.py --json` (per-beat spreads kept) and `--table` (the M1 table, runs pooled).

## Pre-check with ONE phone + laptop (before M1)

One phone cannot connect to itself (it never discovers its own NAN room; one role per app;
host and guest share UDP port 4444). What one phone CAN prove is the host side end to end, so
M1 does not stall on a broken click, lock or log line. The guest side (join, reception, clock)
is covered offline by `test/features/group_mode/sync_loopback_test.dart`: host and guest
`GroupRepository` on a simulated NAN link — join, 5 Hz thinning (231 ms at 30 Hz ticks),
jitter, loss (`1 − rx/tx`), ~524 ms bursts, a guest clock 5 s ahead.

Phone A (SM-G780G, `f61da038-0500-4786-b878-b0d78839144c`) supports Wi-Fi Aware (checked
2026-10-05).

1. Install `main` (build ≥ 1.6.7+115 — the phone has +113 from another session's DSP campaign;
   only when that campaign is done).
2. I set `sync_tel_enabled=1`, `sync_click_enabled=1`, `sync_click_devices=[f61da038…]`,
   `net_wifi_locks_enabled=1` ("predtest").
3. Music on the speaker; start a GROUP show as host (no guest needed). The host's grid follows
   the music, so the click starts once the beat is found.
4. Logcat (`adb logcat -s flutter`, plus the native line):
   - `Group network locks: {multicast=true, lowLatency=true, highPerf=true}`
   - `NAN host service published`
   - `sync click ON, tone <Hz> Hz, device f61da038…`
5. Laptop: record 60 s, then
   `tools/corpus/.venv/Scripts/python.exe tools/sync_clicks.py pre.wav --phones 1 --json pre.json`
   → clicks on every beat (`MISSING` 0), interval vs beat period p95 ≈ one render frame
   (8–17 ms) or less, BPM ≈ the track.
6. Stop the show. I check the session: `sync_ctx.locks = "mc+ll+hp"`, `sync_sum.click.late` 0,
   `sync_sum.tx.udp` > 0 (no guest: broadcast only), `tx.nm` 0.
7. "predtest izklopi" → click and locks back to 0.

## Runbook

### 0. Once, before the first run

0. **Both phones must support Wi-Fi Aware (NAN). If either does not, M1 is not run** — without
   NAN two phones with no network have no sync link, and the numbers would describe a
   different setup. Check each phone (USB debugging on):
   ```
   adb devices                                  # the serial of each phone
   adb -s <serial> shell pm list features | grep wifi.aware
   ```
   Supported: the line `feature:android.hardware.wifi.aware`. No line: not supported → stop and
   tell me. Second check once the config is on (step 2): in the first trial group show both
   phones' `sync_ctx.nan` must be 1, and logcat must not show
   `Wi-Fi Aware NOT supported` (`adb -s <serial> logcat -s flutter | grep "Wi-Fi Aware"`).
1. Build the APK from `main` and install it on both phones with `adb install -r` (keeps app
   data, so the device id stays).
2. On each phone start any show for a few seconds (solo is enough), then stop it. Tell me
   ("M1 id-ji") and I read both device ids from `app_sessions` (model + time) and set:
   `sync_tel_enabled=1`, `sync_click_enabled=1`, `sync_click_devices=[<id A>, <id B>]`,
   `net_wifi_locks_enabled=0`. (`.env.local` has no service key, so I write the row by SQL.)
   Before I switch the click on I check that no phone sent a session from a build between the
   M0 merge and this one: those builds read `sync_click_enabled` without the device list and
   would click on every phone.
   Alternative: in a group show with the click flag on, an unlisted phone prints its id:
   `adb logcat -s flutter | grep "sync click"` → `sync click: device <id> not listed`.
3. Laptop: a WAV recorder. Audacity (mono, 48 kHz, export WAV) or ffmpeg:
   `ffmpeg -list_devices true -f dshow -i dummy` (find the mic name), then per run
   `ffmpeg -f dshow -i audio="<mic>" -t 70 -ac 1 -ar 48000 m1_off_1.wav`.

### 1. Setup (same for all 6 runs)

- Both phones: Wi-Fi ON, connected to NO network; mobile data OFF (no internet); same
  brightness; media volume ~60 %.
- Phone A = host, next to the music speaker (it listens). Phone B = guest.
- Both phones side by side, speakers facing the laptop, **same distance** from its microphone
  (30–50 cm). 34 cm of difference = 1 ms of error.
- Music at a normal level, with a clear beat, the same track for all runs.

### 2. One run (≈ 2 min)

1. Host: start a group show. Guest: join it from the room list. Write down the clock time.
2. Wait until both phones click steadily (≈ 20 s). Each phone logs its tone (warning level,
   visible in release builds since the logger fix of 2026-10-05):
   `adb logcat -s flutter | grep "sync click ON"`. The same tone on both → change the avatar
   on one. (The tone is also in `sync_ctx.tone` / `sync_sum.click.hz` after the session.)
3. Record 70 s → `m1_off_<n>.wav` (locks off) or `m1_on_<n>.wav` (locks on).
4. Stop the show: **host first, then the guest within a few seconds**. That closes both
   sessions and sends `sync_sum`. One run = one session per phone, so telemetry maps 1:1 to
   the recording. (A guest that leaves first is still sent NAN messages until the host prunes
   it 45 s later — there is no leave packet — so the host's `tx.nm` would count ticks nobody
   was there to receive and the `nm` loss would read too high.)
5. Analyse at once:
   `tools/corpus/.venv/Scripts/python.exe tools/sync_clicks.py m1_off_1.wav --phones 2 --ref <host tone> --json m1_off_1.json`

### 3. Order

- Runs 1–3 with `net_wifi_locks_enabled=0`.
- Tell me "M1 zaklepi" → I set `net_wifi_locks_enabled=1`. The config is read when the show
  screen opens, so start the next run after the change. Check in logcat (native line, visible
  in release builds): `Group network locks: {multicast=true, lowLatency=true, highPerf=true}`.
- Runs 4–6 with locks on.
- Afterwards I set `sync_click_enabled=0` and `net_wifi_locks_enabled=0`; `sync_tel_enabled`
  stays 1 only if you want field data from normal shows.

### 4. The table

Click part (laptop):
```
tools/corpus/.venv/Scripts/python.exe tools/sync_clicks.py --table off=m1_off_1.json,m1_off_2.json,m1_off_3.json on=m1_on_1.json,m1_on_2.json,m1_on_3.json
```
Reception part: tell me "M1 tabela" with the run times; I pull the 12 `sync_sum` events:
```sql
select s.started_at, s.role, s.device_model, ev->'rx' rx, ev->'tx' tx, ev->'age_clock' age_clock,
       ev->'join_sync_ms' join_ms, ev->'unsync' unsync, ev->'show_ms' show_ms, ev->'click' click
from app_sessions s, jsonb_array_elements(s.events) ev
where s.started_at > '<first run>' and ev->>'e' = 'sync_sum'
order by s.started_at;
```
and fill:

| case | clicks p50 / p95 / max ms | missing | channel | rx n | gap p50 / p95 / max ms | burst | age p50 / p95 / max ms | loss | join→sync ms | unsynced % |
|---|---|---|---|---|---|---|---|---|---|---|
| locks OFF (3 runs pooled) | | | nm | | | | | 1 − rx/tx | | |
| | | | udp / nd | | | | | seq | | |
| locks ON (3 runs pooled) | | | nm | | | | | 1 − rx/tx | | |
| | | | udp / nd | | | | | seq | | |

With no network joined only `nm` (and `nd` if the data path were on — it is not) should carry
ticks; a `udp` row with data means a shared network existed after all.

## Known limits

- The host's microphone hears every click; DSP telemetry from these sessions is not comparable
  with real shows.
- The click shows clock + grid error, not display latency.
- `age` on the one-way clock cannot see a constant delay, only delay above the fastest packet.
- `net_wifi_locks_enabled` may change nothing on a NAN-message-only link (no AP, no DTIM);
  that is a result, not a failure.
- `recvMs` is taken in the Dart packet handler, not by the radio: a long frame or a GC pause
  that releases several queued packets at once also shows as gaps < 10 ms. A radio burst
  cycle still stands out as the 450–600 ms bucket and the age max.
- The host's `tx.nm` counts one send per tick for all joined guests without a data path, so
  `1 − rx/tx` is per guest only with one guest (true for M1).

## Revert

Config: tell me "M1 izklopi" — I set `sync_click_enabled=0`, `sync_tel_enabled=0`,
`net_wifi_locks_enabled=0`, `sync_click_devices=[]` by SQL (`tools/cfg_write.sh set …` works
only with the service key in `.env.local`, which this machine does not have).
Code: `git revert <merge of feat/sync-m1-prep>`.
