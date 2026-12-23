# Issue 167: three 10-13 s stops in the first 187 Basic show (412a0ee2)

9:04.7-9:14.9, 22:49.2-23:00.5, 23:02.5-23:15.1. No change: by the log they
are likely between songs (talk or an intro without bass is not ruled out; in
22:49-23:18 the sound is 5-10x above the silent floor).

- Music ends at 8:50 and 22:40; 22:45-22:50 is silent (rms 0.002).
- Then rms 0.02-0.03 (7-12 % of the music's level), `lo` 0.01-0.04 (music here
  0.7-1.0), no repeating beat in the loudness (peaks 0.33-0.5 at random
  tempos), sureness dropping to 0. The next song comes up at about 9:28 and
  23:40. No sound is recorded, so talk or crowd noise cannot be told apart.
- The engine was in calm (`sm` 3). Calm is chosen under 15 % of the music's
  level (`_overRel`), which is why the 187 quiet fix (softer music, above that)
  does not apply. Calm's 8 s spacing does not explain 10-13 s: held changes go on
  after it. Most likely the show-over state (`ShowState.over`, light at rest),
  which was not logged; show-log ticks now carry `ov` when it is on.

No `br`/`bc` in these shows (568fb77), so nothing new on the tempo guard.

Faster pace with the five corrected keys (issue-166), shows not used to pick
them: 412a0ee2 4 changes, at least 222 s apart, every beat in 56 % of its loud
126-170 music; 23dca4a7 (Pulse, full log of 23 min; the first figure here came
from a 10-min part) 1 change: every beat from 10:15 to 20:05, 590 of 1370 s.
Full log, phone measures: no stop over 4 s, no second stuck. Pulse rings keep their
own stride anyway.
