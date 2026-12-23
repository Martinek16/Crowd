# Issue 166: faster pace in loud, fast music; light on the strong hit

Owner, 2026-12-23: in faster music with loud drums a change every 2 beats is
too slow; light on with the strong hit.

## Measured (phone logs)

- In loud 126-170 BPM stretches Flash changed every 2 beats in 99-100 %.
- `tools/bench/pace.dart` replays `fe_fast_pace` + `fe_steady_pace` on the tick
  rows. Defaults: bdc22e3b 640 of 960 s on every beat (5 spans), ac5ded71 347 of
  1100 s (9), d745b2c0 1006 of 2761 s (16). His music here is mostly 130 BPM, so
  126-170 means "most of the show", not only peaks.
- ac5ded71 2:59-3:30: switched on at 168 BPM, which was the 4:3 misread.
- `fe_fast_out_s=30`: 3, 4 and 5 spans, so the pace still goes up and down 6-10
  times a show; every beat 75 % of the time in those three (722 of 960, 826 of
  1100, 2083 of 2761 s); 134b5883 has one span of 50 s. The misread span still
  starts at 2:59. `fe_fast_in_s=30`: almost never on.
- Loudness at light-on and light-off changes is the same (0.080/0.079,
  0.242/0.244, 0.356/0.332, 0.315/0.323). Beats between changes are a little
  weaker. So there is no stronger one of the two to move "on" to. In bdc22e3b
  (the only one with `lo`) changes sat on the stronger low hit in 10 windows of
  30 s, the weaker in 6, neither in 16: weak evidence, 9 Hz sampling.

## Late or early light

Not measurable from the logs. Needed per change: signed ms from the torch call
to the nearest kick attack in the mic signal, plus the input latency; the LED's
own delay needs one high-speed video.

## Recommendation (corrected)

The first proposal (`fe_fast_out_s=30` only) changed pace 6-10 times a show.
Replayed 288 combinations of the existing keys on the five 186/187 shows, then
the pick on 76 other phone shows (57 h, older builds):

`fe_fast_pace=1`, `fe_fast_in_s=30`, `fe_fast_out_s=30`, `fe_fast_level=0.7`,
`fe_steady_hold_bars=32`.

| | five 186/187 shows | 76 other shows |
|---|---|---|
| pace changes per show | 0, 0, 0, 2, 3 | median 2, p90 11, max 19 |
| shortest time between two | 427 s | 43 s |
| every beat | 0-45 % | 15 % (never in 25 shows) |

`fe_steady_hold_bars=32` is what guarantees the gap (128 beats: 59 s at 130
BPM, 45 s at 170). About 5.5 changes an hour, fewer than one a song. In
ac5ded71 it never speeds up, so nothing would change there. Picked on five
shows; a replay, not a phone test. All keys are in 187: no build, one row back. LIVE since 2026-12-23 as
dsp_config row 51 (way back: active=false on 51).
No phase rule for the strong hit.
