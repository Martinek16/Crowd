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

## Change

Apple (WWDC23 10049): the first load of a model specialises it for the device
and caches the result. The cache is tied to the model's path and is dropped on
low disk space, a system update or a changed model. An install or reinstall
gives a new path. ac5ded71 was not the first show of 186: a reinstall (the free
signature expires, or a second install) or a dropped cache would explain it,
neither is recorded. `btl_ms` is absent in the late shows until the first
reading, so no inference ran before that: not a low-confidence start.

- `native_btl_preload` (off, iOS): load the model once Home is up and the
  config has arrived. Covers only the time spent on Home.
- `fe_start_wait_s` (off, 45 proposed): until the model has answered once, and
  at most this long, change every 4 beats instead of 2, starting 6 s into the
  show so that a normal start is untouched. Basic and Flash only: Pulse keeps
  one ring per beat, and the first seconds before the grid takes over (fast
  start) are not changed. A failed load logs no `model_load`, so it looks like
  a load that never finished. It does not fix the
  wrong tempo. Needs `fe_steady_pace`, `btl_tempo_src`.
- Log (always): `model_load` once per show screen: `loadMs`, `readyAgoMs`,
  `units` (2 = all).

Not chosen: a CPU-only first load. It would cover the whole gap but runs the
model on the CPU at a cost nobody has measured.

## To check on the next build

First show right after installing: `model_load.loadMs` and `readyAgoMs`, and
`br` within 5 s. Memory and heat with the model loaded on Home.

Also: Flash now logs why its Basic held a change (`held:` rows, `bl_heard`
included), which a Flash show could not say before (bdc22e3b 10:20-10:25).
