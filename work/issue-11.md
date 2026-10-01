# issue-11 — the show does not breathe with the song (dynamics, owner 2026-10-01)

**Status:** change made, dark (`sl_dyn`), on `infra/eval-system`. Eval + field done; reviewer PASS
on `ea04931`. Device A/B NOT done (speaker was off, then release 1.6.7+103 was installed — see below).

**Release 1.6.7+103 contains `60679c1` but NOT the fix `ea04931`: do not enable `sl_dyn` on +103**
(QUIET held the watchdog there — a lost clock in a breakdown froze the colour, 32 s in the test).

## Symptom

Owner: "on-beat works very well now — work on the look and the weak points. When the beat is not
the main tempo carrier it must still work; in quiet parts it must follow the tempo, not whatever is
loudest; it must be dynamic — slower in calm parts, intense in drops — like a show prepared for a
concert." His 4-min EDM session swapped at a constant ~2/s from start to end.

## Evidence

- Generated songs (`gen_songs.py`, 24, section kinds in the reference): with the current
  proposal arm the colour rate is nearly the same in every kind — breakdown 0.54, verse 1.21, drop
  1.15 swaps/s (drop/breakdown 1.8).
- calm (`PulseState`) failed on real music (issue-6); `sl_stride` was retired for flapping
  (1.3–1.6 rate changes/min) and a ~30 s reaction (ab_flags).

## Design (software-architect, GO-WITH-CHANGES; no new detector)

`SectionLevel` gets a rate level QUIET / NORMAL / DROP that moves only on a STEP against the
session's own baseline (raw rms AND bass, baseline rising 0.5/bar and falling ~30 s, frozen while
QUIET): QUIET after 3 bars with level ≤ 0.5× and bass ≤ 0.4× of it; out after 2 bars above +0.2,
or after 32 bars (re-seed); DROP = SectionLevel's drop step coming out of a QUIET part of ≥ 4 bars,
for 8 bars. No onset density (chance through a phone mic). QUIET drives the existing calm path
(BarCadence stride 4 on the bar — 2 when 4 beats exceed 4.5 s —, forced paths held, `calm_dim`,
`bl_heard` no longer vetoes the calm grid edge). DROP sets the stride override (every beat, every
2nd above 170 BPM); the override path is now active when `sl_dyn` is on.

Signal check before code (field traces + songs): drop/verse QUIET ≤ 2 %, breakdowns ~50 %.

## Result (eval; arm P = bl_op_warm, bc_confirm_window_frac 0.25, ng_floor_rms 0.003, se_silent_adaptive, bl_slow/fast 100/110)

| | P | P + `sl_dyn` |
|---|---|---|
| songs: breakdown / verse / drop swaps/s | 0.54 / 1.21 / 1.15 | 0.47 / 1.21 / 1.20 |
| songs: drop/breakdown ratio (median) | 1.81 | 3.42 |
| songs total | 60.75 | 64.80 |
| old corpus total (27) | 71.68 | 71.84 (only change > 1: d3 +3.7) |
| field: rate changes/min | 0.58–1.26 | 1.00–1.33 |
| field: QUIET / DROP share of music | — | 0.6–5 % / 0–2 % |
| field: holds > 5 s | 0 | 0 |

Iterations that failed the field check: any loud step = DROP (drop 9–30 % of real sets, 1.7–2.5
changes/min); 2-bar QUIET entry (2–5 s dips = fills, flapping).

## Review (adversarial-reviewer)

Round 1 (60679c1): BLOCKER — QUIET held `wd`/`txm`, so with the clock lost and BarCadence's coast
over nothing changed the colour (reproduced: 32 017 ms hold in `dyn_quiet_wiring_test`); MAJOR — the
calm gap was a fixed 3.75 beats while the calm stride drops to 2 below ~53 BPM. Fixed in `ea04931`
(sl_dyn QUIET keeps the watchdog and txm; gap = stride in force − ¼ beat). Round 2: PASS.

Side finding while testing: a FLAT quiet pad (peak/trough < 2.2) closes the effect's adaptive rms
gate and everything except the watchdog stops — live behaviour with or without `sl_dyn`
(memory: rmsgate floorMax). One colour per ~4.5–5 s in such passages.

**Revert:** `sl_dyn` = 0 (default).
