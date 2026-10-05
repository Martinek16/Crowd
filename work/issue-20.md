# issue-20 — start-up: first stable swap ≤ 5 s (goal T5, campaign lever L5)

**Status:** diagnosed 2026-10-05, **no lever built — no single cause; the two existing stage levers
(`tc_period_min_clar` 0.3, `bl_op_warm`) and their combination leave the first stable swap where it is.**
Branch `feat/issue-17-pr` (worktree `C:\Crowd\crowd_test`, 1.6.7+113). Goal T5 (issue-15): first stable
swap ≤ 5 s on every track, median ≤ 2.5 s.

## Method

Paired replays of recorded phone traces, no device. Base for every arm = live 1.6.7 + `bl_slow_bpm=100
bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1` (= L4 arm, `eval/phone/i24_oct*`). Sets: `--matrix base`
(48 first pulse segments), `collect_real_l` (10), `collect1` (47 synth, exact truth), `ab_rate` (16),
`devreal_P --marker-at start` (10) — 131 first pulse segments, 78 real + 53 synth. Runner
`eval/run_l5.sh <arm> "<--set …>"` (local, eval/ is ignored), raw `eval/phone/l5_*`.

New read-only tool `tools/eval/startup.py` (self-test `tools/eval/test_startup.py`): per pulse segment
the time from its first reference beat to the published tempo right (±4 %, held 2 s), clock `locked`
(2 s), and the metrics.py first stable swap (4 on-beat swaps at legal strides); then it replays the
stable-run rule and counts why each run reset — `off_tempo` (off-beat swap, published tempo wrong),
`off_phase` (off-beat, tempo right), `stride`, `no_swaps`. `--first` = the T5 gate segment.

## Evidence (base arm, 131 first segments)

**Baseline:** stable ≤ 5 s in 15 / 131 (real 5 / 78, synth 10 / 53), never stable 51; offline corpus
(`eval/t19o_off_oct`) 12 / 67, median 7.3 s.

**Why the run resets, slow segments (116):** most frequent break `off_tempo` 74, `off_phase` 34, `stride`
7, `no_swaps` 1. The LAST break before the stable run is `off_phase` 67, `off_tempo` 41, `stride` 7.
Path of that swap: `bl` 101, `blh` 8, `wd` 4, `fs` 1, `tx` 1. Two stages in series: the tempo is wrong
first, then the phase.

**Stage 1 — tempo.** Published right in the first seconds (share of segments, s 2 / 4 / 6): real
8 / 19 / 33 %, synth 35 / 68 / 78 %; the OSF periodicity alone real 45 / 49 / 40 %, synth 75 / 94 / 90 %,
the v2 bank synth 81 / 90 / 86 %. Wrong published seconds in the first 6 s of `off_tempo` segments
(398): source native arbiter 41 %, Dart IOI 30 % (99.6 / 200 cold-start values), BEX 28 %;
`bp_tempo_hold` on 8 of 615 wrong seconds in the first 10 s — not a hold stage, a cold arbiter that
publishes before BEX is stable (first BEX stable after the segment start: real median 10.7 s, 26 / 114
never; synth 5.9 s).

**Stage 2 — phase.** Of the 29 segments with the tempo right by 3 s only 11 are stable by 5 s; stable −
tempo-right median real 15.6 s, synth 6.6 s. In the first 5 s 51 % of real BarCadence swaps run on the
`free` flywheel (on-beat 0.25, chance ≈ 0.28) and 35 % on `nb` (0.18); after 10 s `nb` leads at 0.31.
Steady on-beat share after 10 s: < 0.4 on 43 of 60 real clips, ≥ 0.6 on 4 — a 4-swap on-beat run is
luck there. On the 29 clips whose later phase is good (≥ 0.6): stable median 9.0 s = last > 3 % tempo
change 4.2 s + 3.3 s to the run (`OnsetPhaseTracker` clears its histogram on every > 3 % tempo change
and needs ≥ 4 beats + peak/mean ≥ `bl_pl_conf_min` 3 before a tracker leads).

**Searching gate:** 32 / 131 segments are `locked` later than 5 s with the tempo right, but BarCadence
swaps through `searching` / `drifting` (only 1 last break on `fs`, 1 `no_swaps`) — the lock state does
not hold the first stable swap.

## Hypotheses tested (falsifier in brackets)

1. **A wrong first tempo held by a stage dominates** [< half of the slow segments break on `off_tempo`]:
   not falsified as the FIRST break (74 / 116), but the held stage is not tfg / dwell / bph — it is the
   cold arbiter before BEX; and the last break is phase (67 / 116).
2. **Getting the tempo earlier moves T5** [≤ 5 s count up < +5 of 131 with `tc_period_min_clar=0.3
   tc_fast_clar=0.3`; 1 Hz counterfactual of a cold-window pair at clarity 0.3: real right 602 → 682 of
   1544 s, 80 overrides, 3 wrong]: **falsified** — 15 → 14; `off_tempo` breaks turn into `off_phase`
   (base matrix 37 / 5 → 33 / 9).
3. **The searching gate holds it** [slow segments without `bl` swaps]: **falsified** (above).
4. **Phase trackers warm up too late** (`bl_op_warm`, issue-5 offline 6.6 → 4.7 s) [≤ 5 s up < +5]:
   **falsified on the phone** — 15 → 15. Both together 15 → 16.

## Root cause

T5 on phone audio is two stages in series and neither is a start-up lever: (1) the cold arbiter
(native / IOI) publishes a wrong tempo until BEX or a consensus takes over (~4 s synth, ~10 s real), and
every > 3 % change restarts the phase trackers; (2) once the tempo is right the swap phase is at chance
on most real clips — the phone phase source (goal T1: `free` / `nb`, L2 PhaseResolver and L3 fire lead
both rejected). A four-on-beat run cannot start before (1) settles plus ≥ 4 beats of (2), so ≤ 5 s is
out of reach while (2) is at chance; making (1) faster only moves the break to (2). T5 follows T1.

## Implementation

None in the DSP. `tools/eval/startup.py` + `tools/eval/test_startup.py` (diagnostic only).

## Results (paired replay; ≤ 5 s count / never / score per set: base · crl · c1 · ab · dP)

| arm (L4 base +) | ≤ 5 s of 131 | never | base | crl | c1 | ab | dP |
|---|---|---|---|---|---|---|---|
| — | 15 (3·1·8·1·2) | 51 | 47.88 | 47.91 | 65.60 | 50.28 | 48.36 |
| `tc_period_min_clar=0.3 tc_fast_clar=0.3` | 14 (3·1·8·1·1) | 51 | 48.90 | 48.24 | 65.23 | 50.25 | 47.27 |
| `bl_op_warm=1` | 15 (2·2·9·2·0) | 54 | 47.90 | 48.20 | 64.94 | 49.66 | 48.43 |
| both | 16 (2·2·9·3·0) | 47 | 48.78 | 48.90 | 64.78 | 51.05 | 49.75 |

Offline `eval.py` / `cmp.py` and `field_eval.py` were not run: no lever to gate (pclar03 already fails
the offline gate by phase lottery, issue-19: 63.24 → 63.08).

**Verdict:** stop, no flag. A start-up lever is worth building only after the phone phase source is
fixed (T1): re-run `startup.py` on that arm's replays — the falsifier for "now it is start-up" is
steady on-beat ≥ 0.6 on most real clips while ≤ 5 s stays below half. Untested: the device itself
(replays only), resume segments after `no_pulse` (only the first segment was ranked), iOS.
**Revert:** nothing in behaviour.
