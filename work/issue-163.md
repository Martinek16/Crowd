# issue-163: tempo jumps and the climb to 170 (show ac5ded71, build 186)

## What moved the tempo (measured)
The shown tempo is the Beat This model's (`beat_sample` `avg` equals `btl_bpm`
from 33 s on). The native and Dart listeners did not move with it (native 152,
then 86-114; Dart 164 for most of the song). The one jump before the model
starts (0:10, 152 -> 76) came from the older listeners.

At 2:54-3:12 the loudness of the phone log repeats at 127-128 BPM (strength
0.58-0.82) while the show ran at 167-170: a 4:3 misreading, held for 30 s and
more. Before that (2:00-2:50) the loudness supports neither, so whether the
whole climb was wrong is open. At 13:14-13:29 the same: loudness 130 (0.60)
against 164 shown. The other jumps in the show cannot be judged.

## Why the engine followed
`BeatThisLiveTracker` takes a change over 6 % after 0.7 s of agreement and
follows smaller steps at once, so a slow drift passes with no check and a
tempo held for minutes counts no more than one heard for a second.
`parseSclm` takes the median gap between beat peaks in a 5 s window.

## How often (phone logs, about 53 hours)
A tempo steady for 45 s, left by 8 % or more and back within 2 minutes: 8.1 per
hour on builds 160-167 (no model then), 6.2 on 171-184, 7.8 on 185-186. Ratios
are scattered; 4:3 and 3/4 are a small part. The loudness can judge few of them
(186 group: 1 for the old tempo, 1 for the new, 10 unclear).

Where the loudness is clear over 12 s, the shown tempo matches it in 96 % of
windows on 186 and 90 % on 185.

## No fix yet
A longer wait before leaving a steady tempo would not have stopped this climb
(small steps) nor the 30 s of 170 (longer than any wait that lets a new song
in). The log holds only the tracker's output, so no rule can be replayed on the
phone's data. Added: tick fields `br` / `bc`, the model's raw reading. With one
show of them, tracker rules can be replayed exactly and judged.
