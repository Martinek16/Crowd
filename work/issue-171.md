# issue-171: the first seconds of a show (188)

Three 188 shows: the model answers within about 1 s (preload works), but until the model and
the published tempo agree the old trackers say "locked" at 175-194 BPM and the lights change
on it.

| show | first sure reading | changes before it |
|---|---|---|
| Flash e8f1d06d | 1.5 s | 0.0 s, 0.9 s (194 BPM) |
| Basic b25da21a | 2.8 s | 1.2 s, 1.8 s (174 BPM) |
| Pulse 6e466678 | 3.8 s | 6 rings (106-188 BPM) |

`fe_start_calm_s` (default 0, not in the live row): after the first change hold until the
first reading with model confidence >= 0.5 that is within 6 % of the published tempo, at most
this many seconds; then the grid starts afresh. Pulse rings every second beat while held.

Figures are read from the show logs; the logs have no audio features, so the fresh grid after
release is not replayed. Not proven on a phone. Not covered: Flash's uneven steps up to ~5 s
and Pulse's 111 BPM up to ~6 s (the model itself read 111).
