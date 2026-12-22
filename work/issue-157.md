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
