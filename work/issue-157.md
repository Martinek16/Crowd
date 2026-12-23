# issue-157: the shared engine waits while music plays

Owner, 2026-12-22: every effect, Basic too, sometimes sticks, then goes on late.

## Measured on 12 show logs (173 / 184 / 185)
- 185: Basic sticking is 80-85 % `held:calm` (95-97 % of the extra time): the
  engine's 8 s bar on an unsure tempo and its wait (up to 16 s) for the bass.
  Flash/Pulse show the same 8 s / 16 s pattern (inferred, no `held` rows).
- Sticking while the sound is on, s/min: 173 0.0-0.6, 185 Basic 3.7-5.9,
  Flash 2.4-6.0, Pulse 0.7.
- Phone: no frame drops, no log stall over 150 ms.

## Change (`sst_flow_enabled`, dark)
See `ShowStateEngine`. Basic, Flash and Pulse read the same `ShowState`.
`tempo_sure_enabled=0` alone also removes the bar (then speech changes as music).

## Bench (`tools/bench/wait.dart`, 78 corpus feature traces, one request a second)
| | off | on |
|---|---|---|
| music, waiting s per min of sound | 4.18 | 2.61 |
| of it: unsure tempo (s) | 59 | 7 |
| of it: waiting for the beat (s) | 295 | 183 |
| music changes/min | 55.5 | 56.1 |
| speech (2 tracks) waiting s/min | 5.67 | 2.28 |
| speech changes/min | 55.5 | 57.8 |

`sst_wait_ms` 4000 / 6000 give 2.28 / 2.38. No applause track exists. The bench
asks for changes on a fixed clock, so it does not compare with the show-log
numbers above. His shows cannot be replayed: the logs hold no bass or sureness.
Not on a phone.

## Review
- The early release now needs some low end back, so a riser with a snare roll
  is held to `sst_wait_ms`. A 15 s riser is still released at 8 s.
- Applause or talk with strong low end right after music keeps the pace for up
  to `sst_sure_memory_ms` (30 s). At 10 s the bench waits 2.96 s/min, not 2.61.

## Against 173 (2026-12-22, later)
173's code with its live row (42), 185 and the head on the same recordings:
78 clean traces plus 96 with a simulated hall, crowd noise and a far phone.
`tools/bench/bench.dart` now runs `TempoSureness` + `ShowStateEngine` as the
screen does. Held-aside recordings are `score.py`'s hold set, not tuned on.

Cause of the odd steps: the engine took short dips for a wait and forced its two
off-grid changes. New: `sst_wait_min_ms` (2000, under `sst_flow_enabled`), and a
clear beat in very quiet music is not silence.

Config taken back towards 173: `btl_bridge=0` (brought nothing),
`se_lead_target_early_ms=90`, `pe_cr_stride_2=0` (Pulse: a ring every beat).

Held-aside (38 runs), Basic / Flash / Pulse:
| | 173 | 185 | head |
|---|---|---|---|
| waiting s/min | 0.65 / 0.76 / 0.33 | 1.06 / 1.06 / 0.68 | 0.90 / 0.88 / 0.45 |
| odd steps % | 2.1 / 1.7 / (1-beat) | 4.1 / 4.1 / 3.0 | 1.7 / 1.7 / (1-beat) |
| late % | 13.3 / 13.3 / 12.8 | 15.1 / 15.1 / 19.0 | 12.9 / 12.8 / 13.1 |
| on beat % | 73.9 / 73.1 / 74.2 | 69.1 / 69.1 / 53.5 | 76.0 / 75.9 / 69.8 |
| changes/min in no-pulse parts | 55 / 57 / 96 | 46 / 48 / 51 | 49 / 50 / 85 |

Still behind 173, all 174 runs: waiting 0.71 / 0.72 / 0.28 against 0.52 / 0.37 /
0.14 s/min (part is the asked riser hold: without the engine Basic is 0.55),
Flash odd steps 1.9 against 0.7 % (Flash now follows Basic), Pulse on beat on
the held-aside set. Not on a phone.

Second review: a song gap still read as sure music, so the next song fired a
drop (and with `tempo_sure_enabled=0` silence was never seen). "Very quiet but
playing" now also needs the level (half the music's). The tables above were
measured before this fix.

## Third round: song end, short cuts, the phone's long stretches
- A song ending could leave Basic on the first colour and Flash lit (the wait
  started after calm had taken over). `ShowState.over` puts both on the low side.
- A short gap gets its first hit again when the low end all but vanished.
- With any sound a calm or barred state spaces changes by 4 s at most.

Stretches of 6 s and more in his 185 show logs, through the real engine
(`tools/bench/stuck.dart`; bass and sureness are not logged, so the worst of four
made-up values): loud 32 -> 8 left (6.0-8.4 s, the wait for the beat), quieter
10 -> 3, silent 42 -> 36 (correct). With the flag off the same run keeps 24 of
the 32, so it reproduces the phone well.
Bench, seconds in such stretches per minute with loud sound, Basic: 173 0.00,
185 1.41, new 0.27. The phone's 185 figure is 2.8-4.0: the bench understates
the sticking two to three times.
The whole-show test of `claude/prebuild-check` passes with the live fixture and
with the four new settings.
