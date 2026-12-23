# issue-175: one clock for all effects, start under 2 s (milestone 1)

Everything is behind `smc_enabled` (default and live 0). Off = byte-identical (bench: 234 of 234
event lists; eval 66.37 = 66.37).

## What was wrong
- Two clocks: Pulse and Flow followed `SingleMasterClock`, Basic (and Flash behind it) `BarCadence`.
- The lead was taken twice; the model's raw tempo went past every guard; one model reading was
  fused again on every frame.
- At the start the old trackers' tempo is wrong in 86 % of the songs, so the clock could not be
  seeded from them (the plan's resonator bank seed was tried on the recordings and dropped).
- Basic's watchdog and wake swap fired on the frame the beat was found, beside it.

## What it does now
- `MasterClockFeed` decides what the clock may believe: each reading once, 46 ms model delay taken
  off, tempo from the tracker, a jump of place has to repeat 3 times, 6 s of a plain other octave
  switches, kicks halfway for 3 s move it half a beat.
- `ShowClock` / `BarCadence.onMaster` only count the clock's beats: same beat, same pace, all four
  effects. The torch counts its own beat number (switch-on time earlier).
- Start: saved settings first (`savedDspConfig`), colour A held and breathing (`StartBreath`,
  -30 %, 3.2 s) until two beats agree within 15 %, first change on the next beat.
- Exactly one clock leads. No word from the model for 2.5 s, no two agreeing beats in 5 s, or 8 s
  without a reading: the old trackers lead, as without the flag.
- Safety: at least 360 ms between flashes (screen, torch, Flow's glow), a floor the config cannot
  lower; every second beat above 166 BPM.

## Measured (computer only, not on a phone)
`tools/bench/bench.dart`, 78 tracks with the recorded model output, first 10 s left out, own median
offset taken off. "Start": 44 tracks that begin with a beat.

| | Basic | Pulse | Flash | Flow |
|---|---|---|---|---|
| ±50 ms | 74 → 92 % | 70 → 91 % | 74 → 92 % | 70 → 91 % |
| ±70 ms | 81 → 95 % | 79 → 93 % | 81 → 95 % | 80 → 94 % |
| ±50 ms where the tempo is right | 80 → 95 % | 77 → 95 % | 80 → 95 % | 78 → 95 % |
| even 10 s windows | 96 → 96 % | 98 → 99 % | 96 → 96 % | 100 → 97 % |
| even from (median) | 3.5 → 2.1 s | 2.8 → 2.1 s | 3.5 → 1.8 s | 2.8 → 2.2 s |
| seconds with more than 3 changes | 0 → 0 | 0 → 0 | 0 → 0 | 399 → 0 |

Clock found: median 1.76 s, under 2 s in 57 % of the songs; first change on a beat: median 2.0 s.

`make eval`'s scoring on the recorded traces (`tools/eval/run_eval.dart`, reproduces the PC's
66.37): flag on without the model 66.43; with the model 67.06 (off) → 74.80 (on).

## Open before the flag goes on
- With the flag on three tracks lose more than 2 points: halftime_140 -7.3, ballad_never_easy -7.0,
  accel_break_decel -6.4 (without the model five: x3_96_rolls -25.6, accel_90_120 -10.9, …).
- Not on a phone: the 62 ms screen lead, the torch switch-on time (on iOS only the duration of the
  call is known, not when the light is there), the 46 ms model delay (recordings only).
- `updateScreenLatency` stays unused: onsets already sit within 8 ms of the clock's beat and do not
  explain the rest per song (correlation -0.05).
- The tuning used the same 78 tracks; new phone shows are the real test.
- Flow's glow today (flag off) can come more than 3 times a second above 180 BPM; it is small, but
  it is not limited.
- "On the beat" in the webapp measures against the wrong hit (issue-163): milestone 4.
