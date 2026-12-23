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
- `fe_fast_out_s=30`: 3, 4 and 5 spans; more time on every beat; the misread
  span still starts at 2:59. `fe_fast_in_s=30`: almost never on.
- Loudness at light-on and light-off changes is the same (0.080/0.079,
  0.242/0.244, 0.356/0.332, 0.315/0.323). Beats between changes are a little
  weaker. So there is no stronger one of the two to move "on" to. In bdc22e3b
  (the only one with `lo`) changes sat on the stronger low hit in 10 windows of
  30 s, the weaker in 6, neither in 16: weak evidence, 9 Hz sampling.

## Late or early light

Not measurable from the logs. Needed per change: signed ms from the torch call
to the nearest kick attack in the mic signal, plus the input latency; the LED's
own delay needs one high-speed video.

## Recommendation

One setting, on the phone, after 187 Basic and Pulse are measured:
`fe_fast_pace=1`, `fe_fast_out_s=30`. It is in 187, needs no build, goes back
by one row. It will be every beat for most of a 130 BPM show, and the tempo
misread can still switch it on. No phase rule for the strong hit.
