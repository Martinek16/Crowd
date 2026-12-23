# issue-162: a measuring base from all the phone's shows

## What can be read
| source | shows | builds | gives | cannot give |
|---|---|---|---|---|
| show logs (Supabase `show_logs`) | 29 | 171-186 | every visible change, loudness, published tempo and grid at 10 Hz | the music itself, low end and sureness (187 adds `lo`, `sr`) |
| show logs (`eval/showlogs` on the PC) | 50 | 160-167 | the same | the same |
| `app_sessions` events | 29+ | 171-186 | 10 s summaries: tempo candidates, offset to heard onsets | single changes on long shows (downsampled) |
| PC export `C:\Crowd\data` | many | up to 170 | events only | show logs |
| iPhone feature traces (2026-09-28/29) | 10 x 6 min | one old build | every engine input: exact replay | labels; 1 % quiet, so no test for quiet parts |

All shows are one iPhone 12. 79 shows of 5 min and more.
Script: `tools/bench/phone_measures.py`. A third of the shows are put aside by a
hash of the session id and are for judging only.

## How far a replay can be trusted
`tools/bench/replay.dart` (engine only, an ideal effect), against the phone:

| | gaps >4 s loud / quiet, per 10 min | stuck >=6 s, s/min | brightness changes /10 min | changes/min in silence |
|---|---|---|---|---|
| 185 phone (5) | 1.8 / 41 | 6.4 | 28 | 0.1 |
| 185 replay, tempo assumed sure | 1.8 / 43 | 7.7 | 24 | 7.0 |
| 185 replay, assumed unsure | 60 / 47 | 46 | 34 | 7.4 |
| 186 phone (3) | 2.6 / 44 | 1.4 | 30 | 0.0 |
| 186 replay | 1.8 / 61 | 3.7 | 25 | 1.7 |

So: assume "sure" for logs without `su`; gaps are good to about 1.5x, stuck
seconds read up to 2.6x high, silence cannot be judged from a replay. Builds
without the engine (up to 184) cannot be replayed from their logs at all; for
them the phone's own numbers above are the measure. Pulse rings are not
modelled.

Why the corpus bench read 2-3x low: the phone's shows have 15 % quiet time and
5.2 quiet parts of 4 s and more per 10 min; the corpus has 7.9 % and 2.6. The
ten iPhone traces have 1 % and 0.2.

## The measures and where they stand
Target = the best quarter of the phone's own shows. "187" is not yet on the
phone: gaps and brightness are replayed over all 49 Basic / Flash shows
(range: tempo assumed sure / unsure); code paths 187 did not touch carry 186's
phone number.

| measure (Basic / Flash / Pulse) | target | 186 phone (1 / 2 / 0 shows) | 187 |
|---|---|---|---|
| gaps >4 s, loud, /10 min | 0 / 0 / 0 | 4.7 / 1.0 / - | replay 0-0.15 |
| gaps >4 s, quiet, /10 min | 0 / 1.2 / 0 | 41 / 45 / - | replay 0-3.9 |
| stuck >=6 s, s/min | 0 / 0 / 0 | 1.2 / 1.6 / - | replay 0-0.9 |
| brightness changes /10 min | 17 / - / - | 30 / - / - | replay 16-28 |
| first change after a break >0.7 s, % | 8 / 12 / 0 | 29 / 11 / - | as 186 |
| uneven steps, loud, % | 5 / 8 / 3 | 5.4 / 5.7 / - | as 186 |
| change >100 ms after the app's own grid, % | 4 / 4 / 23 | 4.1 / 4.3 / - | as 186 |
| changes/min in silence | - / 0.2 / 1.4 | 0 / 0 / - | as 186 |
| tempo x2 or /2 jumps /10 min | 0.5 / 0.6 / 1.0 | 0 / 0 / - | as 186 |
| loud time shown at >=160 BPM, % | unknown truth | 12 / 1.7 / - | as 186 |
| on the beat of the music | no truth on the phone | - | corpus only: 81 / 80 / 76 % |
| talk, piano, no beat: changes/min | no labels on the phone | - | corpus only: 49 / 50 / 92 |

## Worst first
1. Music without a beat and talk: 49 / 50 / 92 changes a minute (corpus; the
   phone logs cannot label it).
2. First change after a break, Basic: 29 % late against a target of 8 %
   (one 186 show only; 12-29 % over the older builds, 41 shows with all effects).
3. Gaps in quiet music: predicted gone to nearly gone, not yet seen on a phone.
   Effects' own holds are not in the replay, so expect some.
4. Brightness changes: predicted at or above target, not yet seen.
5. 90 or 180: up to a third of loud time is shown at 160 BPM and more in some
   build groups; which of it is wrong has no truth on the phone until `lo`.
