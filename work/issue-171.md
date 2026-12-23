# issue-171: the first seconds of a show (188)

Three 188 shows: the model answers within about 1 s (preload works), but until the model and
the published tempo agree the old trackers say "locked" at 175-194 BPM and the lights change
on it.

| show | first sure reading | changes before it |
|---|---|---|
| Flash e8f1d06d | 1.5 s | 0.0 s, 0.9 s (194 BPM) |
| Basic b25da21a | 2.8 s | 1.2 s, 1.8 s (174 BPM) |
| Pulse 6e466678 | 3.8 s | 6 rings (106-188 BPM) |

`fe_start_calm_s` (default 0, not in the live row): the first colour stands (Flash: the light
stays on) until model readings with confidence >= 0.5 and the published tempo (or its half or
double) have agreed for 1 s, with the current frame among them; at most this many seconds
from the first frame. Then the grid starts afresh. The fast start, textural and watchdog
changes are held too. Pulse rings every second beat while held. A group follower is not held.

Replayed on the 10 Hz logs of the three 188 shows, cap 5 s (the figure the owner was given)
against 8 s:

| show | cap 5 s | cap 8 s |
|---|---|---|
| Basic b25da21a | released 3.9 s on 125 BPM | the same |
| Flash e8f1d06d | released 2.6 s on 133 BPM | the same |
| Pulse 6e466678 | cap at 5.0 s on a wrong 111 BPM, right about 1 s later | released 7.3 s on 132 BPM |

Read from logs without audio features, so the fresh grid after release is not replayed. Not
proven on a phone. Offline there is no model and every track waits for the cap: do not judge
the flag with `make eval`.
