# Test day — protocol

One build, one fixed playlist, several runs that differ ONLY in the flags. No tuning from
a single session: every conclusion comes from the same material played the same way,
scored by `scripts/test_day.js`.

## Build and phone

- Build **1.6.7+97** (release). The field-trace **audio** recorder is not in release builds
  (`android/app/src/audioTrace/` is compiled into debug / profile only); a release build
  records the **feature trace only** (`trace_<n>.jsonl`, native features per frame — no
  sound).
- Arm the feature trace once: `adb shell touch /sdcard/Android/data/com.crowd.lightshow/files/trace_on`.
  Pull after EVERY run with `tools/run_field_trace.sh <run-name>` — it copies the trace to
  `tools/results/<run-name>.golden.jsonl` and deletes it from the phone, so the next run
  starts clean.
- Device: SM-G780G only. Effect **basic**, palette **Electric**, solo (no group).

## Room and position (identical for every run)

- Phone on a stand, screen up, microphone towards the speaker, **1.5 m** from it, same
  spot marked on the floor/table.
- Speaker volume fixed (note the value) — never touched between runs.
- Room quiet, nobody talking; Do Not Disturb on the phone.
- App restarted before every run: the config is read at app start only.

## Playlist (fixed order, 10 s of silence between tracks)

Each track ~90 s from a fixed start point; a 10 s silent gap between tracks (the tool
splits on silences ≥ 8 s). Keep the same file / same order for every run.

| # | type | what it is for | expect |
|---|---|---|---|
| 1 | `four_on_floor` | steady kick, house / techno | `every_beat` |
| 2 | `pop_rock` | clear drums (e.g. Imagine Dragons) | `every_beat` |
| 3 | `intro_sparse` | chord – silence – chord (Highway to Hell intro) | `on_hits` |
| 4 | `fast` | ≥ 160 BPM | `every_2nd` |
| 5 | `builddrop` | build-up then drop (`drums_at_s` = the drop) | `every_beat` after the drop |
| 6 | `halftime` | half-time feel / trap | `every_2nd` or `every_beat` — note which feels right |
| 7 | `breakdown` | drums out, vocal leads | `calm` |
| 8 | `ballad` | slow, no drums | `calm` |
| 9 | `speech` | spoken word / podcast | `none` |
| 10 | `silence` | 30 s of nothing | `none` |

The labels are in `tools/test_day_labels.json`: the actual playlist with its durations
(`dur_s`) — Lady, Believer, Highway to Hell, Losing It, Still D.R.E., Wake Me Up, Someone
Like You, a TEDx speech, a minute of silence — played back to back with 2–3 s gaps. The
report FITS the cuts to each run's feature trace (gaps of digital silence, the final
silence and the speech before it as anchors, dynamic programming over the durations),
detects the drum entries itself (`drums`: `first` / `largest`), scores the middle of each
track (10 s trimmed at both ends) and marks a track UNCERTAIN when a boundary had no gap,
it played > 8 % shorter than listed, or its drum entry is weak. `node scripts/test_day.js
fit <trace>` prints the cuts only.

## Runs (same playlist, one flag set each)

Flags go into `dsp_config` row 8 `params` (the owner writes them). Base params:
`{"bpm_range_min": 80, "evidence_gate": 0}`.

| run | adds to the base params | what it tests |
|---|---|---|
| R0 `off` | — | baseline on +97 |
| R1 `a` | `"bl_phase_live": 1` | live phase source (step 1) |
| R2 `ah` | `"bl_phase_live": 1, "bl_heard": 1` | + no heard onset, no swap (step 2) |
| R3 `ahr` (optional) | `+ "bl_pr": 1` | + PhaseResolver side check on nb / osf (issue-17; `bl_pl_antiphase` is retired) |

Before each run: set params → restart the app → check `remote_cfg` in the first session
event shows the flags (`bpl`, `bhd`, `bpr`) → play the whole playlist → stop the show →
`tools/run_field_trace.sh <date>_<run>`.

## Scoring

Live runs, side by side (session ids from the webapp):

```bash
node scripts/test_day.js sessions <R0>,<R1>,<R2> --traces <T0>,<T1>,<T2>
```

Offline, on ONE recording, every flag arm — later changes are tested on the same material
without playing it again:

```bash
N=<date>_R0
for arm in "off:x=0" "a:bl_phase_live=1" "ah:bl_phase_live=1,bl_heard=1"; do
  TAG=.${arm%%:*} EXTRA=${arm#*:} SIGNALS=$N ARMS=0.25 flutter test tools/replay_show.dart
done
node scripts/test_day.js replay $N --tags .off,.a,.ah
```

Per track the report gives: swaps per tempo beat, share of 10 s windows at every beat /
every 2nd / calm, swaps without a heard onset, swaps in the silence gap after the track,
time to the first swap after `drums_at_s`, the flags, and PASS/FAIL against `expect`.
Session scores use 10 s windows (a part shorter than 10 s has none); replay scores use 2 s
windows and exact swap times.

## Pass criteria (step 2)

- `four_on_floor`, `pop_rock`: ≥ 0.85 swaps per tempo beat, R2 not below R0.
- `intro_sparse`: a swap on each chord; 0 swaps more than 2 beats into a silence.
- Silence gaps between tracks: 0 swaps from 1.5 s into the gap.
- `builddrop`: first swap ≤ 2 s after the drop.
- `speech`, `silence`: R2 no more swaps than R0.
