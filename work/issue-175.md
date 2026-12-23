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
  Only the start of the show is held, not the next song.
- Exactly one clock leads. No word from the model for 2.5 s, no two agreeing beats in 5 s, or 20 s
  without a reading: the old trackers lead, as without the flag.
- Safety: at least 360 ms between flashes, a floor the config cannot lower and one for all kinds of
  screen light together (colour, wash, overlay, Flow's glow, brightness step); the torch has the
  same floor of its own. Every second beat above 166 BPM.
- Readings under the tracker's 0.35 confidence do not count, except for the first beats of the
  sound (0.10): waiting for 0.35 cost 1 s at the start.

## Tempo flaps 3:2, 4:3, 2:1 (Miha 2026-12-23, shows 15fa1819, 662ceed1, afea40ae, 88033e02)
Causes: after 3 s of doubt the tracker forgot the tempo and took the next single reading with no
wait; `btl_hold_dwell_ms` needed 30 s of steady tempo, which a flapping song never has; and the show
went from the clock to the old trackers and back. With the flag on: the 4 s wait is always on once a
tempo was heard for 8 s, the tempo is kept over 20 s of doubt, coming back to the longer tempo its
time counts on, a tempo named in two octaves in turn is one tempo, beats of a tempo still waited out
do not move the clock.

`tools/bench/phone_clock.dart` on the four show logs (tempo only; the replayed tracker matches the
phone in 97-99 % of the ticks). Jumps over 8 % / of those back within 20 s:

| | phone (188) | with the clock |
|---|---|---|
| 15fa1819 | 22 / 5 | 12 / 3 |
| 662ceed1 | 65 / 19 | 31 / 3 |
| 88033e02 | 30 / 12 | 18 / 4 |
| afea40ae | 123 / 44 | 101 / 28 |

Song changes are in these numbers. In afea40ae most of the rest is after 25:30, where the input is
near silence (-55 to -60 dBFS). All four: 240 / 80 -> 162 / 38 (code of 8e59774).

## Pulse stood still (afea40ae)
25:07-25:15: a song fades out, the show log says NO PULSE (`np` 1) for 6.4 s and Pulse makes rings
only on a clock beat, so none came. With the flag on the clock keeps leading, and where it does not a
slow ring comes every 4.8 s. The other 13 stops of that show are at -57 to -60 dBFS (100 % silent):
pauses, held on purpose.

## Measured (computer only, not on a phone)
`tools/bench/bench.dart`, 78 tracks with the recorded model output, first 10 s left out, own median
offset taken off. "Start": 44 tracks that begin with a beat.

| | Basic | Pulse | Flash | Flow |
|---|---|---|---|---|
| ±50 ms | 74 → 92 % | 70 → 91 % | 74 → 92 % | 70 → 91 % |
| ±70 ms | 81 → 95 % | 79 → 93 % | 81 → 94 % | 80 → 93 % |
| ±50 ms where the tempo is right | 80 → 94 % | 77 → 94 % | 80 → 94 % | 78 → 95 % |
| even 10 s windows | 96 → 96 % | 98 → 99 % | 96 → 96 % | 100 → 98 % |
| even from (median) | 3.5 → 2.1 s | 2.8 → 2.2 s | 3.5 → 1.8 s | 2.8 → 2.3 s |
| seconds with more than 3 changes | 0 → 0 | 0 → 0 | 0 → 0 | 399 → 0 |

First change on a beat: median 1.95-1.99 s; under 2 s in 50-55 % of the songs.

`make eval`'s scoring on the recorded traces (`tools/eval/run_eval.dart`, reproduces the PC's
66.37): flag on without the model 66.37; with the model 67.06 (off) → 74.55 (on).

## Open before the flag goes on
- `make eval` gate (no track more than 2 points down) is NOT met with the flag on. Three tracks lose more than 2 points: halftime_140 -7.3 (changes 14 ms before the
  beat instead of 34 ms, on-beat itself better) and ballad_never_easy -7.0 (brightness without a beat
  0.526 against 0.524 with one), jump_100_140 -2.8. Without the model the total is the same (66.37)
  but five lose more: x3_96_rolls -25.6, accel_90_120 -10.9, speech_new_may_day -4.8,
  guitar_strum -4.6, rit_128_100 -3.7 (11 gain more than 2).
- Half of the songs still need more than 2 s for the first change on a beat (median 1.95-1.99 s).
- Existing fault with the flag OFF (also on main): Flow and Pulse book their drop surges on the wall
  clock, the colour changes on the session clock, in one shared list. After such surges colour
  changes can be blocked. Fixed only under the flag; needs its own change.
- Lone wrong readings every 3 s in long doubt can still move the tracker (105 -> 143 after 51 s in a
  made-up test); the clock itself stayed at 105.
- Not on a phone: the 62 ms screen lead, the torch switch-on time (on iOS only the duration of the
  call is known, not when the light is there), the 46 ms model delay (recordings only).
- `updateScreenLatency` stays unused: onsets already sit within 8 ms of the clock's beat and do not
  explain the rest per song (correlation -0.05).
- The tuning used the same 78 tracks; new phone shows are the real test.
- Flow's glow today (flag off) can come more than 3 times a second above 180 BPM; it is small, but
  it is not limited.
- "On the beat" in the webapp measures against the wrong hit (issue-163): milestone 4.
