# issue-171: the first seconds of a show (188)

Three 188 shows: the model answers within about 1 s (preload works), but until the model and
the published tempo agree the old trackers say "locked" at 175-194 BPM and the lights change
on it.

| show | first sure reading | changes before it |
|---|---|---|
| Flash e8f1d06d | 1.5 s | 0.0 s, 0.9 s (194 BPM) |
| Basic b25da21a | 2.8 s | 1.2 s, 1.8 s (174 BPM) |
| Pulse 6e466678 | 3.8 s | 6 rings (106-188 BPM) |

`fe_start_calm_s` (default 0, not in the live row) marks the start phase: it ends when model
readings with confidence >= 0.5 and the published tempo (or its half or double) have agreed for
1 s, or after that many seconds from the first frame (8 to switch on). A group follower is left
alone.

The owner does not want the light to wait, so inside the start phase the show steps evenly:
one change every `fe_start_step_ms` (default 1000; 0 = the earlier hold of the first colour),
on a clear hit if one comes up to 150 ms before it is due. The first step is on the first hit,
or 0.6 s after sound starts. Pulse draws a ring per step. After the phase the grid starts
afresh, never within 0.6 step of the last step; a step fills in if the grid is later than 1.5
steps, for at most 4 s.

Older builds, start of each show in the logs (median): builds 168-173 first change 0.75-1.5 s,
evenly spaced from 1.1-2.7 s. 188 Basic and Flash: even only from 3.4-3.7 s.

The four 188 starts, change times in seconds (from the 10 Hz logs):

| show | today | hold, cap 8 s | steps |
|---|---|---|---|
| Basic b25da21a | 1.2 1.8 2.8 4.0 4.8 | 4.0 4.8 | 0.7 1.7 2.7 3.7 4.8 |
| Flash e8f1d06d | 0.0 0.9 1.5 2.1 3.4 4.5 | 3.4 4.5 | 0.6 1.6 3.1 4.5 |
| Pulse 6e466678 | 0.8 then every ~0.6 | 7.6 then every ~0.45 | 0.6, every 1.0 to 6.6, 7.6, then every ~0.45 |
| Basic 97b865f4 | 1.1 1.7 2.3 2.9 4.2 5.1 | 4.2 5.1 | 0.6 1.6 2.6 4.1 5.1 |

The logs have no onsets or audio features: the alignment of steps to hits and the fresh grid
after the phase are not replayed (today's later changes stand in for it). Not proven on a
phone. Offline there is no model, so every track would step until the cap: do not judge the
flag with `make eval`.
