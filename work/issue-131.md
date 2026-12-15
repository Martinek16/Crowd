# issue-131 — Flash ON on the kick, not the clap (dark `fe_kick_anchor`)

## Symptom (owner 2026-12-15)
Flash "switches on the wrong thing", most visible on fast EDM/DJ music. It must light on the
dominant hit (kick), exactly on it, then go dark; everything follows the music's tempo.

## Cause
Live Flash = `fe_tempo_stride`: 2 beats ON / 2 OFF at 75–150 BPM, phase from the guessed bar
downbeat (`downbeatEdge`). Nothing checks which beat carries the kick; when the downbeat guess
sits one beat off, every ON lands on the clap (2 & 4).

## Change
- `AccentSelector` (shared, `MusicalConductor`) learns a kick anchor from its existing per-position
  EMAs: score = bass/bar-mean − clap/bar-mean. Parity (0&2 vs 1&3) for 1/2-beat holds, single
  position for 4-beat holds. Margin `fe_kick_margin` (0.12), 2 bars in a row to adopt, reset with
  the selector (ShowClock re-anchor).
- `MusicalFrame.kickParity` / `kickPos`; host-driven frames carry -1 (clients follow host torch).
- `FlashStride` under `fe_kick_anchor`: state = `floor((beatIdx − anchor) / stride)` even. Unknown
  anchor, no beatIdx, or `fe_stride_bar_lock` → legacy path, bit-identical.
- A drop forces ON in the anchor path (legacy restarts ON on drop+downbeat).
- Known limit: positions are `beatIdx % 4` (4/4), same as the accent mask.
- Hold lengths unchanged (tempo rule, ≥ 700 ms floor + safety seam).

## Evidence (offline, no phone yet)
Replay of 6 field traces (eval/field/traces) with live row 39 config, analyzer → conductor
(tickClock) → FlashEffect, off vs on from the same frames. Kick-ness at ON edges (bass-flux peak
minus clap-flux peak, each / mean over all beats, window −40..+120 ms):

| trace | off | on |
|---|---|---|
| 09-28_run1 | 0.030 | 0.012 |
| 09-28_run2 | −0.091 | 0.077 |
| 09-29_runA2 | 0.051 | 0.031 |
| field_2def | 0.001 | 0.069 |
| field_63f | 0.020 | −0.001 |
| field_c32 | −0.088 | 0.119 |
| mean | −0.013 | 0.051 |

Anchor known on 57–90 % of beats, 16–41 parity flips per trace. Margin 0.06 / 0.25 gave means
0.054 / 0.048 — 0.12 kept (fewer flips). Traces are Android (Sept); iPhone unverified.

Side finding: beat timing spread. Field (iPhone, builds 162–163, 4 shows): hoffr50 median −9..+14 ms
(no constant lag) but only 44–61 % of 10 s windows within ±70 ms; p10/p90 ≈ −100/+165 ms.
Shared ShowClock phase, not Flash — separate investigation.

## A/B
`fe_kick_anchor` 0 vs 1 on Flash shows: ON edges on bass onsets; webapp rating (0–10) and
swaps/beat should not drop. Revert: `fe_kick_anchor=0`.
