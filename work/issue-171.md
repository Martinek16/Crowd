# issue-171: the first seconds of a show (188)

Three 188 shows: the model answers within about 1 s (preload works), but until the model and
the published tempo agree the old trackers say "locked" at 175-194 BPM and the lights change
on it.

| show | first sure reading | changes before it |
|---|---|---|
| Flash e8f1d06d | 1.5 s | 0.0 s, 0.9 s (194 BPM) |
| Basic b25da21a | 2.8 s | 1.2 s, 1.8 s (174 BPM) |
| Pulse 6e466678 | 3.8 s | 6 rings (106-188 BPM) |

`fe_start_calm_s` (default 0, not in the live row): after the first change hold until model
readings with confidence >= 0.5 and the published tempo have agreed (6 %) for 1 s, at most
this many seconds (8 proposed); then the grid starts afresh. Pulse rings every second beat
while held.

On the three 188 logs that releases at 3.9 s (Basic, 125 BPM), 2.6 s (Flash, 133) and 7.3 s
(Pulse, 132). Without the 1 s Pulse was released at 3.8 s on a wrong 111 BPM.

Figures are read from the 10 Hz show logs, which have no audio features, so the fresh grid
after release is not replayed. Not proven on a phone. The flag is inert offline (no model)
except that every track then waits for the cap: do not judge it with `make eval`.
