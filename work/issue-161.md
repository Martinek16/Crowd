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
