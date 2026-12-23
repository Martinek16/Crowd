# issue-161: quiet parts keep going, fewer brightness changes

First build-186 shows (2026-12-23, sessions f4e19325 Basic 39 min, 134b5883
Flash). Stuck 6 s and more fell from 3.4-11.5 s/min (185) to 0.5-1.1, but gaps
over 4 s stayed as frequent as on 185: 11.7 per 10 min (173: 0.9 Basic, 0
Flash). Show log `sm`: a quieter passage read as "the beat is gone" against the
loud part before it, so a wait of up to 6 s, then calm (one change per 4.5 s,
dim) for as long as the passage lasted.

Change (dark): `sst_quiet_enabled`, `sst_steady_level_enabled`
(`ShowStateEngine`, see docs/CHANGELOG.md).

## Phone logs replayed (`tools/bench/replay.dart`)
The real engine on the logged loudness, tempo and `su`; the low end is not
logged and follows the loudness; an ideal effect asks every second beat. With
186's flags the replay gives the phone's engine mode on 86-91 % of ticks and
finds the same gaps.

| | 186 flags | quiet | quiet + steady |
|---|---|---|---|
| Basic gaps >4 s per 10 min | 14.0 | 0.0 | 0.0 |
| Flash gaps >4 s per 10 min | 19.3 | 0.0 | 0.0 |
| Basic level changes (39 min) | 88 | 96 | 56 |
| Flash level changes (12 min) | 54 | 59 | 37 |

Optimistic: the effects' own holds are not in the replay. Phone measured on 186:
11.7 (the real effect), so judge the new build against that and 173's 0.9 / 0.

## Bench (`tools/bench/bench.dart`, 78 corpus traces, real effects)
Configs: 173 = its code and row 42; 186 = row 49; new = row 49 + both flags.
Sound = rms over half the track's usual level.

| Basic / Flash / Pulse | 173 | 186 | new |
|---|---|---|---|
| gaps >4 s per 10 min | 1.0 / 0.5 / 0.3 | 3.4 / 3.5 / 0.5 | 1.6 / 1.6 / 0.5 |
| stuck >=6 s, s/min | 0.00 / 0.23 / 0.23 | 0.07 / 0.07 / 0.23 | 0.00 / 0.00 / 0.23 |
| on beat (+-70 ms) % | 75.6 / 76.3 / 76.2 | 79.9 / 79.8 / 75.7 | 80.6 / 79.7 / 75.8 |
| odd steps % | 0.7 / 0.3 / (1-beat) | 0.9 / 0.9 / (1-beat) | 0.8 / 0.8 / (1-beat) |
| changes/min in no-pulse parts | 52 / 54 / 99 | 46 / 47 / 86 | 49 / 50 / 92 |

Basic's gaps left over 4 s are builds with the beat cut (as on 173), a slow
piano track and a vocal part where the beat stops.

## Costs
- A quiet breakdown before a drop is no longer held still; only a loud riser is.
- Talk and applause after music change up to every 2-2.5 s (was 4-4.5 s).

## Tempo 180 or 90 (02:07-02:14, session f4e19325)
Likely 90, about 75 %. Only Beat This! reads 182. The filter bank and the
native tracker read 90 throughout, and the loudness repeats every 0.62-0.65 s in
two of the three stretches. Against: onsets come every 0.3-0.35 s (also true of
eighths at 90), and on corpus tracks at 170-174 the bank can read either. The
same split (model double, bank and native half) is in many of the owner's
sessions (a0e10cf8: 68 of 76 fast samples). Not changed: halving the shared
tempo also has to pick which half is the beat. The new `lo` field settles it on
the next show (a 90 kick repeats every 0.67 s, a 180 one every 0.33 s).

## Flash lead 90 or 60 ms
Kept at 90. Planned change before the heard onset (`hoff50` median): 173 (90 ms)
14 ms, 185 (60 ms) 21 and 40 ms, 186 (90 ms) 40 ms. The setting does not explain
the number: 60 gave 40 too. Torch command against the published beat: 173 -85,
185 -61 to -83, 186 -103 ms. When the LED really lights cannot be known without
a camera; no number the app could log gives it.

## Added to the show log
`tick` rows gain `lo` and `sr`, the shared engine's two inputs the log lacked
(numbers only, about 16 bytes a row before compression).

## Riser hold by rising loudness: tried, left out
Idea (from the review): a riser gets louder after the beat goes, a quiet
passage does not. Looked for it in the bench's 14 real recordings. None has a
build-up with that shape: the two EDM ones have a break at flat loudness
(running_breakdown 82-108 s, rms and bass 0.93-1.12 of before) and short flat
quiet dips (detection_mode 66-70 and 98-100 s, 0.43-0.49). A trigger "low end
down and loudness up by N times in 6 s" fires on real recordings (songwriter,
waltz, pianos, speech, orchestral crescendo), where it would be a stop in
music:

| loudness up, low share under | false starts, 14 real | synth builds caught |
|---|---|---|
| 1.3x, 0.8 | 23 | 2 of 3 |
| 1.5x, 0.7 | 3 | 2 of 3 |
| 1.8x, 0.6 | 0 | 1 of 3 (one the engine already holds) |

Nothing real supports it, so no flag. The `lo` log field gives real build-ups
from the next shows.

## Pulse on talk right after a song
On the one real recording of talk after music (real_speech_new_may_day) Pulse
rings are the same with 186's flags and the new ones (36-43 per 20 s both). The
synthetic case of the review does not show there, and the tempo sureness does
not mark that talk as unsure with either, so nothing was changed.
- 2026-12-23: the bundled config lacked the engine switches, so a fresh offline install ran the
  old behaviour (fetch fails -> no cached row -> bundled file; code defaults off). Added from row
  50; test `bundled_engine_switches_test.dart`, drift list in `tools/cfg_write.sh check`.
  Then the rest of row 50 too (all but logging and A/B keys), checked against the live row.
