# Issue 164: chaotic first seconds of a show

Owner, 2026-12-23: in recent sessions the lights do anything for the first
seconds; it used to work.

## Measured (phone logs, first 60 s, shows with a steady tempo at 45-90 s)

Time until the shown tempo is within 5 % and stays (median / p75):

| builds | shows | seconds |
|---|---|---|
| 160-167 (no model) | 33 | 10.1 / 32.0 |
| 179-184 | 8 | 5.0 / 19.6 |
| 185 | 5 | 1.8 / 2.4 |
| 186 | 4 | 5.8 / 31.6 |
| 187 (bdc22e3b) | 1 | 39.2 |

Split by when the on-device model first answered (`beat_sample.btl_bpm`,
10 s windows), builds 179-187:

| model | shows | right after (median) | changes before right (median) |
|---|---|---|---|
| answers in the first 10 s | 13 | 2.6 s | 4 |
| answers after 30-60 s | 8 | 25.6 s | 15.5 |

Late shows: the first show of builds 179, 180, 181, 183, 184, 186 and 187,
plus ac5ded71. Meanwhile the old trackers name 175-188 BPM as "locked" with
confidence 0.85, sureness still reads 1, and the lights change every 2 beats.

## Cause (inferred)

The model is loaded when the show starts (`setEnabled` from the config), with
`computeUnits = .all`. After an install iOS compiles it for the Neural Engine
on first load, which takes tens of seconds. Not measured: load time itself.
The show log's `br` field (issue-163) shows when the first reading arrives.
ac5ded71 was not the first show of 186 (reinstall or cache drop: unknown).

## Change (both off)

- `native_btl_fast_start` (iOS): load for the CPU first (no compile wait),
  then swap in the `.all` copy from a background queue. Not compiled here and
  not run on a phone. CPU inference cost on the phone unknown (`btl_ms`).
- `fe_start_wait_s` (seconds, 45 proposed): until the model has answered once,
  and at most this long, change every 4 beats instead of 2. Needs
  `fe_steady_pace`, `btl_tempo_src`. It does not fix the wrong tempo; it
  halves the changes made on it. Basic's own fast start (before the grid
  takes over) is unchanged.

## To check on the next build

First show right after installing: `br` within 5 s; `btl_ms` normal after.
