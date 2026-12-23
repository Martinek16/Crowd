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

## "On the beat" on the first 187 show (bdc22e3b, Flash, 2026-12-23)
`hoffr50` comes in two groups: about +43 ms and about -125 to -185 ms. Where the
kick's repeat is clear (12 s windows, `tempo_from_loudness` method), the beat
comes after the light by the same amount in both: windows the webapp fails
median +99 ms (loudness, 10 windows) / +71 ms (`lo`), windows it passes +89 /
+66 (3 windows with clear loudness in the same 10 s). So the lights did not move;
the measure did: `BeatPresence`'s regular-onset train locks to another hit in
the bar (it accepts gaps of 1-2 periods, so a train anchored off the beat skips
the on-beat onsets). The groups are 0.3-0.5 beat apart, not always exactly half.
Not a lead: 90 -> 60 moves about 30 ms. Short real misses are likely right after
tempo jumps (11:30, 13:06).

The webapp should not fail a window on `hoffr50` until the app logs the offset
from kick (low band) attacks; until then "On the beat" is side data. `hoffr` on
the same phone: 90-98 % on in 173/184/185 shows, 5-74 % in tonight's 186/187
Flash shows with the same probe code.

Open: the light's absolute delay against the sound cannot be read from a log
(input delay and torch light-up are not measured). The loudest frame follows the
light call by about 70 ms in shows with lead 60 and 100-115 ms with lead 90.

## 187, all three shows (2026-12-23)

Webapp rule from the database: Flash bdc22e3b 27 % (33 of 125 windows judged), Basic 412a0ee2
47 % (91), Pulse 23dca4a7 52 % (88).

Independent check (change times against the loudness rhythm of the show log, clear 10 s
windows): the change is in the show's usual place (within 70 ms) in Flash 78 to 95 %, Basic 87
to 88 %, Pulse 81 to 87 %. Of the webapp's failed windows, in Flash 8 of 8, Basic 24 of 28 and
Pulse 17 of 21 had the lights in that usual place: the regular-onset train locked to another hit.
So "consistent with its usual place" is about 80 to 90 %; how late that place is against the
sound cannot be read from these logs (the `kick` rows of 188 can).

Why the effects differ: Flash windows need 5 pairs and only 33 were judged; which other hit
the onset train locks to depends on the music of the show; and Flash reported lead 0
(issue-169).
