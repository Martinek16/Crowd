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
Script: `tools/bench/phone_measures.py`. Every show up to 186 has been looked at, so none is held out: judge from 187
on, on whole new shows.

## How far a replay can be trusted
`tools/bench/replay.dart` runs the engine with an ideal effect that asks for every
second beat. On 186 it read stuck seconds 3x high and quiet gaps 1.4x high, and
185 matched only with "tempo sure" picked on those same shows. Its quiet-gap
number for 187 follows from the 2 s cap itself, so it is not evidence. Use the
phone's numbers, and the corpus bench (real effects) for changes not yet on a
phone. Builds up to 184 cannot be replayed from logs.

The corpus bench reads 2-3x low on gaps: the phone's shows have 15 % quiet time
and 5.2 quiet parts of 4 s and more per 10 min, the corpus 7.9 % and 2.6.

## Where 186 and 187 stand (worst first)
Target = best quarter of shows of 20 min and more (Basic 11, Flash 27, Pulse 22).

1. Talk and music without drums, changes/min (corpus only): 47 / 48 / 91.
2. Quiet gaps >4 s per 10 min: phone 186 41 / 45; corpus bench 3.4 (186), 1.6
   (187). "Quiet" on the phone also holds talk and room noise, so no 0 target.
3. 90 or 180: no truth on the phone until `lo` (187).
4. Brightness changes /10 min, Basic: 30 on 186 (1 show), target 13.
5. No light within 0.7 s after a break: 186 12 % / 10 %, target 4 % / 10 %.
   The 29 % reported earlier counted changes, not light.

Not measured yet: riser holds kept or lost, drop light, resting in talk or room
noise, on the true beat (the phone log has only the app's own grid).

## Cause of 1 (measured 2026-12-23, nothing changed)
- `TempoSureness` takes the better of onset strength and band rises (lags up to
  1.5 s). The band-rise path keeps piano sure: Chopin 91 % and 80 BPM chords 99 %
  of the time; onset only would give 19 % and 14 %. But many corpus "no pulse"
  parts mean "no drums" and do have a steady pattern.
- Unsure alone buys little. Forced unsure: Basic 46.9 -> 40.7, Pulse 90.6 ->
  75.3 changes/min. Speech reacts most (real 60 -> 49, synthetic 54 -> 25).
- After a song `sst_sure_memory_ms` (30 s) keeps the bar off while it is loud.
  At 5 s, together with forced unsure, real speech goes 49 -> 33; at 5 s alone
  only 60 -> 56.
- `tempo_sure_hi` 0.65 (settings only): corpus no-pulse 46.9 -> 41.3 (dev),
  54.0 -> 51.8 (held), Pulse 90.6 -> 76.7, on-beat unchanged. On ten iPhone
  feature traces the sure share falls from 58 % to 34 %, so not applied.
- On the three 186 shows that log it, the phone reads sure ~100 % of loud and
  quiet time. Without a talk recording from the phone it cannot be told whether
  that is right.

## 90 or 180 in older sessions (measured 2026-12-23)
`beat_sample` events (10 s), iPhone, builds 168-186. When the shown tempo is 160
or more (898 samples), the native listener reads half of it in 31-69 % and the
Dart one in 46-81 % (per build group); native agrees with the fast value in at
most 3 %. Both can report 160+ (max 200 / 187) but do so in 1-2 % of all
samples. Shown fast: 12 % (168-173), 21 % (174-184), 20 % (185), 5 % (186,
3 shows). So the pattern is old and the fast value rests mainly on one detector
(BTL). There is no truth for the music, so nothing changed; `lo` from 187 gives
the beat strength to check it with.

2026-12-23: `phone_measures.py` took ticks as 10 a second; they come at about
9.3, so minutes were too short and rates 8-27 % too high. It now uses the tick
timestamps. Rates above this note are on the old basis.
