# issue-6 — the show keeps swapping when the beat is gone (SPEC R1 NO PULSE)

**Status:** FAILED ON REAL MUSIC 2026-10-01 — keep `calm_enabled` = 0, do not propose it. The
synthetic eval said +7 points; the owner's own session on clear-beat music was calm ~90 % of the
time ("it stands still and does not hit"), and the field traces confirm it (below).

## Symptom

Owner, 2026-09-30: "a steady beat works; the moment the beat ends and only singing,
guitar or piano is left, the show must calm down onto the tempo at once — that is where
the errors show". The eval confirms it: every track with a `no_pulse` part fails the
calm gate, with 20–131 violations per track.

## Evidence

Eval on 27 tracks, baseline 70.92 (26 FAIL). Almost every violation comes from path `bl`:
BarCadence keeps its stride on the coasting flywheel, and `bl_heard` swaps at once on
every sung or played note (both carried the same tag). `wd`, `fs`, `wk` and the textural
paths add to it.

Existing dark mechanisms tried as arms:

| arm | total | result |
|---|---|---|
| `bl_density_heard` | 68.59 | speech 131 → 33 violations, others unchanged |
| `bl_heard` = 0 | 65.09 | more violations |
| `evidence_gate` | 66.32 | steady beat on_beat 93 → 70 % |

Offline feature study (27 tracks, reference labels): periodicity of the count of bands
rising together separates pulse from no_pulse with AUC 0.993 (native OSF periodicity:
0.980).

## Root cause

Nothing in the swap path asks whether a pulse is heard right now. The measures that
exist (density clarity, evidence gate) are wired to a different decision, or with
thresholds that act too late.

## Change (one module)

`lib/audio/pulse_state.dart` (`calm_*`, dark):

- **Detection:** band-rise periodicity through `PulsePeriodicity`, over a 3 s window.
- **Into calm:** clarity < 0.35 for 0.5 s.
- **Back to pulse:** either clarity ≥ 0.50 on two measures in a row, or four evenly spaced
  broadband attacks — no tempo needed.
- **Start:** in calm (`calm_start`).

In calm:

- BarCadence goes to stride 4, aligned to the bar.
- Only `bl` swaps pass, and never closer than 3.75 beats to the previous swap.
- `wd`, `wk`, `fs`, `tx`/`txm` and `blh` (the `bl_heard` hit, now tagged separately) are
  blocked.
- Brightness ×0.8, smoothed by `brt_env`.

## Metric effect (eval, 27 tracks)

Total 70.92 → 77.94. Calm violations → 0 on 9 of 10 no_pulse tracks.

| track | before | after |
|---|---|---|
| speech | 43 | 100 |
| piano | 61 | 100 |
| beat stops, vocal | 68 | 91 |
| EDM drop | 73 | 94 |
| vocal bridge | 66 | 87 |
| drums enter | 65 | 87 |

Steady tracks: within ±1. `x3_96_rolls`: 67 → 42. The kick on every 8th makes the phase
a coin flip, and the calm exit lands on the "and"; the octave-tolerant tempo is 99 %.

**Revert:** `calm_enabled` = 0 (default).

## Real music (2026-10-01): the detector does not separate

Owner session 11:40, APK `abb3c0b`, real songs with clear beats: `calm_on` for ~210 of 240 s, clarity
0.21–0.32 (threshold 0.35). `tools/eval/field_eval.py` on three field native traces (phone mic,
real songs; 26–40 min each):

| arm | calm share of music time | swaps/min | holds > 5 s |
|---|---|---|---|
| calm off (live) | 0 | 109–113 | 0 |
| calm, lo/hi 0.35/0.50 | 0.92–0.94 | 33–38 | 9–13 |
| calm, 0.20/0.30 | 0.52–0.71 | 55–66 | 2–9 |
| calm, 0.15/0.25 | 0.24–0.34 | 85–89 | 1–4 |
| calm, 0.10/0.18 | 0.02–0.03 | 107–111 | 0–1 — but synthetic speech becomes PULSE (100 → 43) |

No threshold keeps real music in PULSE and speech in NO PULSE: band-rise periodicity (≥ 2 bands
rising > 0.15 together) is what synthetic drums do, not what real music through a phone mic does.
A replacement needs real recordings with labelled drum / no-drum parts to be designed against —
the synthetic corpus cannot tell.
