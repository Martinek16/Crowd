# issue-5 — the first stable swap comes ~8 s after the music starts (SPEC R5)

**Status:** open. Owner (2026-09-30): wait for the real corpus.

## Symptom

The colour starts changing within ~1 s. The swaps are late, though, and only line up with
the beat after ~8 s. SPEC R5 wants ~2 s, 5 s at most.

## Evidence

`make eval`, 2026-09-30. `latency` is the time to the first swap of four consecutive on-beat
swaps with a legal stride:

| track | first pulse segment | latency |
|---|---|---|
| synth_fotf_b3_124_house | 0 s | 8.3 s |
| synth_tempo_t2_124_jump128 | 0 s | 8.3 s |
| synth_break_t4_128_break | 0 s | 8.4 s; after the break: never |
| synth_break_s2_drums_enter | 29.25 s | 8.2 s |

`synth_fotf_b3_124_house`, the first swaps, error when seen (decision + 85 ms) against the
nearest beat: `fs` +86 ms, then `bl` −127, +139, +129, +119, +150, +141, +151, +98, +87,
+78, +67, +78, +89 ms. They come into ±70 ms from ~6.8 s on. The tempo is right from
~1.7 s on (bpm 124–127).

All four startup gates FAIL.

## Root cause (to confirm)

The phase is late (issue-4) and the adaptive fire lead closes the gap slowly (EMA of goff).
Tempo is not the problem. The earlier field finding "cold-start dead window 6–10 s" (the
`bpmConfidence` gate) may add to it on real music.

## Proposed change

After issue-4. If the grid lag is fixed at the source, the lead has little left to learn.
Measure before adding anything.

## Expected metric effect

`latency` ≤ 2 s on the pulse tracks. The startup gate PASSes.

## Update 2026-09-30 — the late phase at startup is the trackers' warm-up

Traced on `b1`/`t2`: BarCadence comes into scope at ~3.5 s, and only then are the onset
phase trackers fed. They need 4 beats of history, so until ~5.8 s the phase is the
native PLL's, 190–230 ms off. The adaptive lead is not the cause.

Change (dark): `bl_op_warm` feeds the trackers from the first frame with a tempo, and does
not reset them on `searching` (they reset themselves on a > 3 % tempo change).

| arm (with `calm_enabled`, `calm_fast_min_ms` 200) | total | FAIL |
|---|---|---|
| without | 78.19 | 23/27 |
| `bl_op_warm` = 1 | 78.31 | 19/27 |

The first stable swap moves from ~6.6 to ~4.7 s on most pulse tracks. `x2_104_eighths`
drops from 67 to 60. The pattern there is a kick on the beat plus a louder kick and bass on
the "and", so the phase is genuinely ambiguous, and an early tracker locks the "and" as
readily as the beat. Real music with a four-on-the-floor kick does not look like this.
Stays dark until a device run.

**Revert:** `bl_op_warm` = 0 (default).
