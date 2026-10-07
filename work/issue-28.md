# issue-28 — T1 "phase lottery": right tempo, swaps at a different phase every run (SPEC R1, goal T1/T1b)

**Status:** diagnosed 2026-10-06, **no lever** — the one candidate (existing knob `bl_pl_conf_min` = 2.0) failed its pre-registered
held-out test and the corpus gate. Offline only (no phone, speaker, adb, build); no code changed. Worktree `C:\Crowd\crowd_test`,
main a742aa7 (1.6.7+115). Follows issue-15 (Findings), 16, 17 (rejected), 22 (rejected), 27 (rejected).

## Symptom

Clear-beat tracks with the published tempo right swap at a random phase that differs per run of the same
track in the same room: base_n edm_detection tempo_strict 0.86–0.92 in all 6 rooms, on_beat 0.01–0.36;
straight near_a 0.82 but loud 0.06; ab_oct near repeats straight 0.02–0.15, edm_detection 0.02–0.88.

## Method

Baseline = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1 bank_veto_down=1` (L4).
Replays: `eval/phone/t27_base_{ab_oct,base,base_n,c1}` (L4, from issue-27), new `eval/phone/t28_base_abd`
(ab_dhr, L4), `t28_base_abdr` (ab_dhr_rooms, L4), `t28_live_bn` (base_n, live = the device's config).
Per stage, phase of each event vs the reference beat (circular mean in ms, R = vector strength, pulse only,
t ≥ 15 s): native PLL wrap and native isBeat (trace), published grid (`beat` rows), BarCadence flywheel
(`gbeat`), committed `swap:bl` (+38 ms seen), and the BarCadence phase source of each swap (`blsw.ps`).
Acoustic check: the circular mean of band rises (b0…b5, bassRaw, OSF) in the trace.

Alignment: besides the end marker (`score_device.marker_lag`, what `metrics` uses) two independent music
alignments — trace RMS-onset vs the played file (5 ms grid, xcorr) and trace-to-trace (10 onset features vs
an anchor run). Scripts were scratch (not committed); their per-cell outputs (music-aligned lag per set) are in `eval/t28_align/` (untracked); the numbers below are reproducible from the replays.

## Evidence

### 1. The end-marker alignment has a per-run error of 0 … −130 ms (measurement, not DSP)

edm_detection, 22 cells (ab_oct, ab_dhr, ab_dhr_rooms, base_n): music lag − marker lag = −126 … +18 ms, in two
clusters (≈ +10 and ≈ −90…−125). The two music alignments agree within ±6 ms on every cell; the first and second
half of each run agree within ±5 ms (a step between track and marker, not a drift). After music alignment the
acoustic picture is identical run to run (b0 rise +52…+63 ms, b1 −87…−107 ms, near/loud). Same on
straight (trace-to-trace, 22 cells: +33 … −115 ms). collect1 (synth, 2026-10-03/04): +0…+20 ms on every
cell with a clean xcorr; base (10-03) +10…+22 except the last two runs (−69, −80); ab_shf +20…+22; ab_pr 0 / −88 /
−122. Sign: the marker arrives LATER than the music predicts, so swaps read early by |d|. Probable source
(not testable offline): the playback chain (JBL / A2DP) adds latency during the 2 s of silence before the clicks.

Effect: per cell up to 0.28 beat at 128 BPM; e.g. base_n straight near_a "on_beat 0.82" sits at +89…+100 ms
against the music (in⅛ 0.03); ab_oct edm 007 0.25 → 0.0. In aggregate it does not explain T1 or the T1b −50 ms
(real tempo-correct base: median offset −36 → −24 ms, in⅛ 0.254 → 0.221; base_n −60 → −63, 0.284 → 0.253).
Paired replays share the alignment, so paired deltas stay readable; absolute per-cell device on_beat does not.

### 2. Native PLL = published grid: consistent run to run, but on the wrong phase

`beat` rows coincide with the native PLL wrap on every cell (`beatPhase` IS the native phase). Where it is
locked (R ≥ 0.85) it is the same every run: edm_detection −146…−187 ms (13 dry cells, ≈ −0.35 beat), straight
−218…−240 ms (≈ −0.45 beat, anti-phase). Not random — consistently wrong. BarCadence does not follow it while a
tracker leads (`bl_phase_live` = 1).

### 3. BarCadence phase source = the per-run randomness

`gbeat` (flywheel) phase per run, music-aligned, edm_detection near: −173, −66, −102, −56 (ab_oct), −210, −210,
−135, +76 (ab_dhr); straight quiet: +29, +99, +126, +162. Per source (PhaseSourceSelector leader of each swap):

| source | edm_detection (per cell) | tempo-correct cells: base / base_n / collect1 median, IQR | in⅛ |
|---|---|---|---|
| `bass` | −18…−91 ms (quiet rooms) | −24 / −46 / −22 ms, IQR ≤ 40 ms | 0.72 / 0.60 / 0.68 |
| `osf` | −47…−114 ms, R 0.7–0.99 | −100 / −86 / never leads | 0.09 / 0.35 / — |
| `nb` | +107…+218 or −225, R 0.2–0.9 | +104 (IQR −7…+197) / −111 (−157…+67) / never leads | 0.27 / 0.14 / — |
| `hit` (bl_heard snap) | ≈ 0 | +20 / +23 / +38 | ~1.0, few swaps |

Which source leads differs per run (edm ab_oct: osf+nb, osf, osf+nb, osf+nb; quiet rooms: bass). Straight: `nb`
leads ~all swaps in every run, at +92…+160 ms in 11 of 16 dry runs, −22…−78 in 3, ±215–248 in 3. So the
lottery is (a) which tracker crosses `bl_pl_conf_min` first, (b) `nb`'s side, which is not stable (isBeat
onsets through the phone on the beat or the "and"), (c) `osf` sitting a constant ~−90 ms early.

### 4. Replay reproduces the device

78 same-config cells (L4 on build 115; live on base_n): in⅛ device 0.240 vs replay 0.254, r = 0.85, median
|Δ| 0.033, 6 cells > 0.2 (e.g. ab_dhr_rooms edm quiet_3 0.70 vs 0.31, straight quiet_2 0.13 vs 0.61). Clear-beat
cells (35): 0.200 vs 0.202, r = 0.76. The randomness is in the captured trace (and the scoring alignment), and
Dart turns small trace differences into a different leader / side.

## Pre-registration (written before any held-out run)

Only existing knobs (no code): K1 `bl_pl_bias_osf_ms` = +80 (osf is a constant ~−90 ms on real tempo-correct
cells, never leads on collect1); K2 `bl_pl_conf_min` = 2.0 / 2.5 (bass, first in the order and the only
source on the beat, leads more often). Tuning sets: `--matrix base`, `--matrix collect1`, corpus.
Held-out: `base_n`, `ab_dhr`, `ab_dhr_rooms` (paired replay vs L4).

Killed if any of: held-out in⅛ mean (metrics, marker-aligned) not up by ≥ +0.02 on the union, or down on
any one of the three sets; music-aligned in⅛ (edm_detection + straight cells) not up; tempo_strict mean
down by > 0.005 on any set; collect1 in⅛ down by > 0.01; corpus total < base or any track −2.
No retuning after the held-out run: a fail is a reject.

## Results

### Tuning sets (paired replay vs L4; `eval/phone/t28_{k1,k2a,k2b}_{base,c1}` vs `t27_base_{base,c1}`)

| arm | base: score / in⅛ (clear) / tempo / cells < −2 | collect1: score / in⅛ / cells < −2 |
|---|---|---|
| K1 `bl_pl_bias_osf_ms=80` | 47.88 → 48.22 / 0.290 → 0.305 (0.173 → 0.214) / = / 1 | 65.55 → 65.55 / 0.555 → 0.554 / 0 |
| **K2a `bl_pl_conf_min=2.0`** | 47.88 → **49.58** / 0.290 → **0.383** (0.173 → **0.346**) / = / 4 | 65.55 → 65.41 / 0.555 → 0.551 / 2 |
| K2b `bl_pl_conf_min=2.5` | 47.88 → 48.58 / 0.290 → 0.331 (0.173 → 0.225) / = / 4 | 65.55 → 65.57 / 0.555 → 0.557 / 1 |

K2a mechanism, as predicted: `bass` leads instead of `nb` / `osf` (base: bass-led swaps 394 → 1838, nb 2602 → 1906,
free 1511 → 661); straight near_a / loud / quiet in⅛ 0.14 / 0.20 / 0.07 → 0.76 / 0.68 / 0.76, edm near_a / far /
crowd 0.23 / 0.05 / 0.48 → 0.57 / 0.51 / 0.86. Losers: edm_running quiet −10.3, entertainer loud −10.7,
songwriter far −3.5, edm near_b −3.1; collect1 song_24 −8.2, song_7 −2.5. K1 reaches 3 cells (osf rarely leads).
Chosen for the held-out run: **K2a only** (one lever); K1 / K2b not carried forward.

### Held-out (pre-registered criteria; `eval/phone/t28_k2a_{bn,abd,abdr,rep}` vs L4 `t27_base_base_n`, `t28_base_{abd,abdr,rep}`)

| set | score | in⅛ all cells (metrics, marker) | fotf tempo-correct cells: marker → music-aligned in⅛ | tempo | cells < −2 |
|---|---|---|---|---|---|
| base_n (66) | 46.84 → 46.08 | 0.249 → **0.245** | 0.223 → 0.119 / 0.189 → 0.413 | = | 9 |
| ab_dhr (24) | 46.67 → 46.70 | 0.214 → 0.231 | 0.171 → 0.211 / 0.193 → 0.387 | = | 4 |
| ab_dhr_rooms (48) | 48.64 → 49.29 | 0.252 → 0.327 | 0.277 → 0.398 / 0.251 → 0.533 | = | 5 |
| rep_phase (24, extra, recorded after the pre-registration) | 52.15 → 53.91 | 0.206 → 0.294 | 0.193 → 0.296 / 0.140 → 0.448 | = | 6 |
| corpus (78, `eval/t28_off_k2a` vs `t27_off_base`) | 64.28 → 64.38 | 0.598 → 0.607 | — | — | **4**: song_7 −11.6, song_15 −7.1, song_6 −6.8 (in⅛ 0.81 → 0.28), song_21 −2.1 |

**Verdict: K2a rejected** — in⅛ down on base_n (pre-registered kill) and 4 corpus tracks below −2 (eval gate).
Not retuned. Note for whoever picks this up: on the clear-beat cells the music-aligned in⅛ rises on every set
(+0.19 … +0.31) while the marker-aligned metric falls on base_n, because base_n's end markers are 88–123 ms
late on 5 of its 9 fotf cells (§1). A re-test is only fair after the scorer's alignment is fixed, as a new
pre-registration — and the corpus losses (bass leading at low confidence on synth songs) stand regardless.

### rep_phase (identical config, 24 runs, 2026-10-06 20:14–20:57)

Confirms §1–3 with nothing else changed: end-marker error −112 … +8 ms on edm_detection (3 of 8 runs ≈ −35 …
−112), acoustics identical run to run after music alignment (edm b0 +49…+59 ms); native grid edm −144…−203 ms,
straight ±231…247 (anti-phase); BarCadence leaders: edm `osf` −95…−107 ms in 6 of 8 runs, `nb` +55…+183 / −185;
straight `nb` in 8 of 8 runs at +90…+227 ms (late by ~⅓ beat). Device `gbeat` = replay within ~45 ms on 13 of 16
fotf cells.

## Next (not done here)

1. Scorer: align device logs by the music (trace-onset vs file / trace-to-trace xcorr, both agree ±6 ms), keep
   the marker as a coarse check. Changes every historical device on_beat, so it is the lead's / owner's call.
   Check the bench for the marker step (silence before the clicks; PC load during playback).
2. DSP: the phase of `nb` and `osf` leaders on phone audio is the T1 defect (osf a constant ~−90 ms; nb late or on
   the "and" per run). issue-17 (side resolver) and this issue (let bass lead) both failed the gates; the next
   attempt should start from why `bass` confidence stays < 3 on real phone traces while its phase is right.

**Revert:** nothing to revert (no code, no config).

## Follow-up 2026-10-07: the phase-source leader (branch `feat/issue-28-phase-leader`, worktree `C:\Crowd\crowd_phase`)

Offline only. New diagnostic: `EVAL_PHASE_LOG=1` makes `tools/eval/run_eval.dart` write a `pst` row at 10 Hz
with every tracker's confidence, phase and side ratio (`SwapEffect.phaseTrackerSnapshot`) and the selector's
leader (rows the metrics ignore; off = byte-identical events: base 47.88, collect1 65.55, corpus 64.28 as
`t27_base_*` / `t27_off_base`). Per row, each tracker's implied swap time (phase 0 + bias − lead + 38 ms) is
folded onto the reference beat. Tuning sets only (`eval/phone/t28l_pst_base`, `t28l_pst_c1`, `eval/t28l_pst_corpus`).

### Q1 — why `nb` leads although it sits +90…+227 ms off

`PhaseSourceSelector.select` (`lib/audio/phase_source_selector.dart:129`) takes the first tracker in the order
bass > b01 > osf > nb whose confidence ≥ `bl_pl_conf_min` (3). Confidence is `OnsetPhaseTracker` peak / mean bin
(`onset_phase_tracker.dart`, `_conf = y1 / (sum / bins)`): how CONCENTRATED the onsets are, with no reference
to where the beat is. `nb` is fed native isBeat as a one-frame impulse, so its histogram is a few spikes and its
peak/mean is high by construction (base matrix tempo-correct frames: nb p50 3.4–10.9, bass 1.6–2.6); `bass`
(rise of a continuous magnitude) spreads over the attack and stays under 3 on phone audio. So `bass` falls
through and `nb` leads, and the selector cannot see where `nb` sits — an impulse train on the "and" is exactly
as concentrated as one on the beat. Measured accuracy, base matrix, tempo-correct cells, frames with conf ≥ 2:
`bass` in⅛ 0.65–0.82 at every confidence; `nb` 0.05–0.39 at every confidence. Relative to `bass` the `nb`
peak sits +198…+216 ms (straight, 4 cells), +305 (entertainer), −16…−24 or ±0.47 beat (edm_detection).
b01 always agrees with bass (|Δ| ≈ 0.02 beat — it is the same kick/bass energy); osf sits −20…−40 ms of bass.

### Q2 — why preferring `bass` breaks song_7 / 15 / 6 / 21

`tools/corpus/gen_songs.py:94` writes the bass as sidechained 8ths: the off-beat note is louder (0.45 vs 0.25) with
a 5 ms attack (on-beat 30 ms). song_7 / song_15 have `kick-broken` / `kick-half` (one kick per bar) and off-beat
hats, so the bass rise peaks on the "and": song_7 bass +166 / b01 +155 ms at 174 BPM (½ beat = 172) while osf −7
and nb +8 sit on the beat. With `bl_pl_conf_min` 2 the bass leads in that low-confidence state (song_7 bass-led
swaps 15 → 38). The bass side ratio (mass at peak / mass at peak + ½) predicts it on WAV and collect1 (s < 1.5:
"and" 0.29–0.41) but not on phone audio (base: bass s < 1.5 and still in⅛ 0.79) — no single-tracker statistic
separates them. song_6 / song_21 lose under K2a only through the dynamics (instantaneous counterfactual: no loss).

### Q3 — candidate: `nb` may not lead against `bass` unless `osf` backs it

Counterfactual on the logged rows (instantaneous, no hysteresis; mean per-cell leader in⅛, tempo ≥ 0.8 / all cells):

| rule | base | collect1 | corpus |
|---|---|---|---|
| R0 (live) | 0.391 / 0.349 | 0.735 / 0.696 | 0.891 / 0.842 |
| K2a `bl_pl_conf_min` 2 | +0.211 / +0.100 | −0.009 / −0.020 (4 cells < −0.1) | +0.014 / +0.015 (4) |
| nb vetoed whenever it disagrees with bass | +0.283 / +0.135 (3) | −0.003 / −0.014 (3: song_15 −0.21, 22, 7) | +0.030 / +0.023 (1: guitar −0.22) |
| **H: … unless osf (conf ≥ 1.5) agrees with nb and not with bass** | **+0.143 / +0.071 (1)** | **+0.001 / −0.004 (0)** | **+0.022 / +0.021 (0)** |
| symmetric 2-of-3 vote | +0.041 / +0.041 | +0.078 / +0.078 (5: house −0.77) | −0.025 (8: song_1 −0.89) |

The osf exception is what keeps song_7 / 15 / 22 (there osf sides with nb) — and it gives up straight 000 / 001 /
005 on the phone (there osf sides with nb too, on the "and"). Data cannot separate those two by any logged
statistic (conf, side ratio of bass / osf / nb); H takes the safe half.

### Pre-registration (written before any code for the lever and before any held-out replay)

**Lever** `bl_pl_agree` (PhaseSourceSelector, default 0): while `nb` would lead (or leads), it is vetoed when
`bass` confidence ≥ `bl_pl_agree_conf` (1.5) AND their bias-corrected phases differ by > `bl_pl_agree_tol`
(0.125 beat) AND NOT (osf confidence ≥ `bl_pl_agree_conf` and osf within tol of nb and outside tol of bass). A
vetoed nb counts as confidence 0 and `bass` counts as confident (it leads through the existing 2-beat
challenger / hand-back hysteresis). Nothing else changes; flag 0 = byte-identical.

**Tuning** (only these): `bl_pl_agree_conf` ∈ {1.5, 2.0}, tol fixed 0.125. Sets: corpus (eval.py, 78), `--matrix
base`, `--matrix collect1`, paired against the flag-off replay on the same code. Pick the value with the larger
base clear-beat in⅛ that passes the corpus gate and does not drop collect1 in⅛ by > 0.01. No other retuning.

**Held out** (run once, after the pick): `base_n`, `rep_phase`, `ab_dhr`, `ab_dhr_rooms`, `collect_bd`, paired
replay off vs on. Clear-beat cells = every cell of `real_fotf_edm_detection_mode` and
`real_fotf_straight_to_the_light` (54 cells: base_n 12, rep_phase 16, ab_dhr 8, ab_dhr_rooms 16, collect_bd 2).

**Kill if any:** held-out clear-beat `swap_in_eighth_share` (paired mean of per-cell deltas, marker-aligned
`metrics`) rises < 0.05; any corpus track −2 or corpus total < base (eval/t28l_<arm> vs eval/t28l_pst_corpus, the
flag-off run of the same code); `tempo_strict` mean falls on any set; `field_eval.py` shows a hold > 5 s.
A fail is a reject, not a retune.

### Results (pre-registered criteria; paired replay, same code, flag off vs on, L4 baseline)

Code: `PhaseSourceSelector._nbVetoed` + `bl_pl_agree` / `_conf` / `_tol`, 15 tests in
`test/audio/phase_source_selector_test.dart` (commit 3034bb1, all green). Flag off reproduces every baseline exactly
(base 47.88, base_n 46.84, ab_dhr 46.67, ab_dhr_rooms 48.64, rep_phase 52.15, collect1 65.55, corpus 64.28).

**Tuning** (`eval/phone/t28l_off_base`, `t28l_pst_c1`, `eval/t28l_pst_corpus` vs `t28l_ag15_*` / `t28l_ag20_*`):

| `bl_pl_agree_conf` | base score / in⅛ all / in⅛ clear (12) / cells < −2 | collect1 score / in⅛ | corpus score / in⅛ / tracks < −2 |
|---|---|---|---|
| 1.5 | 47.88 → 49.12 / +0.071 / **+0.184** / 7 (entertainer crowd −13.6, songwriter −12.9) | 65.55 → 65.46 / −0.002 | 64.28 → 64.51 / +0.002 / **1: song_6 −6.6** (in⅛ −0.54) |
| **2.0** | 47.88 → 49.30 / +0.063 / **+0.153** / 2 (orch −2.9, −2.6) | 65.55 → 65.56 / +0.000 | 64.28 → 64.37 / +0.010 / **0** (worst song_7 −1.7) |

1.5 fails the corpus gate (song_6 — the dynamics again, the instantaneous counterfactual showed no loss), so
by the pre-registered rule **2.0** goes to the held-out run. tempo_strict unchanged everywhere.

**Held out** (`eval/phone/t28l_off_<set>` vs `t28l_ag20_<set>`):

| set | score | in⅛ all | in⅛ clear-beat (cells) | tempo | cells < −2 |
|---|---|---|---|---|---|
| base_n | 46.84 → 46.98 | −0.003 | +0.021 (11) | = | 1 |
| rep_phase | 52.15 → 52.17 | +0.018 | +0.022 (16) | = | 5 (edm_detection loud_1 −10.2) |
| ab_dhr | 46.67 → 46.72 | −0.013 | +0.011 (8) | = | 2 |
| ab_dhr_rooms | 48.64 → 49.01 | +0.052 | +0.049 (16) | = | 4 |
| collect_bd | 47.89 → 46.99 | −0.016 | −0.053 (2) | = | 2 |
| **union clear-beat** | | | **0.205 → +0.025** (53 cells: 24 up, 16 down) | | |

**Verdict: `bl_pl_agree` REJECTED** — held-out clear-beat in⅛ +0.025 < the pre-registered +0.05. Not retuned;
field_eval not run (already killed). The veto works as built but reaches too little: on the held-out clear-beat
cells nb-led swaps fall only 668 → 517 (rep_phase), 511 → 453 (base_n), 755 → 542 (ab_dhr_rooms); the rest stay
with nb because bass is under 2.0 or osf sits on the "and" with nb (the exception that keeps song_7 / 15 / 22
also keeps phone straight on the "and" — §Q3). The tuning-set gain (+0.153 clear on `base`) did not transfer to
the same tracks recorded on other days. Lever code removed again from the branch (revert commit); the `pst`
diagnostic stays.

**For whoever picks this up:** (1) no logged per-frame statistic separates "bass on the 'and'" (synthetic
sidechain bass) from "nb / osf on the 'and'" (phone hats) — conf, side ratio, and the 2-of-3 vote all fail one
of the two (§Q3); the next lever needs a new signal (e.g. where the bass sits relative to the KICK band b0 only,
or a beat-position prior from bar structure), not another rule over these four trackers. (2) The marker
alignment (§1) still makes absolute per-cell in⅛ on base_n noisy; the paired delta is fair, but a scorer fix
could change which cells read as wins.

**Revert:** nothing live; the lever never left the branch.

## Follow-up 2026-10-07 (b): the kick band as a position reference — precondition FAILS, no lever (branch `feat/issue-28-kick-anchor`)

**Hypothesis (from the lead):** the kick band (bands[0] alone) is on the beat on phone audio AND on the sidechain
synth songs, so "prefer the tracker within ⅛ beat of the b0 phase, else today's rule" picks the right leader.
**Precondition checked first, falsifier written before the run:** b0's onset peak within ±⅛ beat of the reference
on straight / edm_detection (phone base matrix) AND on song_7 / 15 / 22 / 6 / 21 (corpus WAV); otherwise stop.

**Method.** A diagnostic `OnsetPhaseTracker(bandMode = 1)` (rise of bands[0] only) fed and reset with the other four
and added to the `pst` snapshot as `kick` (4 lines in `visualizer_effects.dart`, NOT committed — reverted after the
run; re-add to reproduce). Replays with `EVAL_PHASE_LOG=1`, L4 baseline: `eval/phone/t28k_pst_base` (47.88 = baseline),
`eval/phone/t28k_pst_c1` (65.55 =), `eval/t28k_pst_corpus` (64.28 =). Script `eval/t28k_kickpos.py` (untracked):
per pst row in a pulse segment, t ≥ 15 s, published tempo within 4 % of the reference, conf ≥ 1.5, each tracker's
onset peak (t − phase·beat) folded onto the nearest reference beat; phone cells music-aligned where
`eval/t28_align/envlag_*.json` is ok. `kick − bass` is same-frame and alignment-free.

**Result — b0 is late everywhere, and by a different amount on straight:**

| group | b0 onset peak vs reference beat | b0 − bass (cells where bass is on the beat) |
|---|---|---|
| corpus WAV, all tracks (58) | +98 ms median (p10 +69, p90 +114); in⅛ > 0.5 on 10 % of tracks | +64 ms (43…76) |
| corpus song_7 / 15 / 22 / 6 / 21 | +105 / +98 / +124 / +112 / +103 ms (in⅛ 0.00–0.11) | — / — / — / +73 / +63 |
| collect1 (phone, synth, 34) | +107 ms (73…136) | +69 ms (52…77) |
| phone real edm_detection (6) | +51…+62 ms, far +96 (in⅛ frames 0.00–0.86) | +43…+54 ms |
| phone real straight (6) | +129…+230 ms, median +164 (in⅛ 0.00 on all 6) | +124…+194 ms |

So b0 is not on the beat in either group (falsifier hit). Most of it is a structural lag (bands[0] is 20–60 Hz from
the separate 2048-pt ring FFT, refreshed every second frame — `AudioReactivePlugin.kt:413, 1050, 1104`), which a
constant bias of ~65–100 ms would absorb on the corpus and edm_detection. It does not rescue the idea: on phone
straight — the main T1 target — b0 sits a further ~70–130 ms later than on its own WAV (+164 vs +89 ms; b0 − bass
+124…+194 vs +43), i.e. what the phone hears in 20–60 Hz there is the late sub-bass tail, not the kick attack (the
JBL reproduces little below 60 Hz). With the corpus-calibrated bias (≈ 64 ms vs bass) neither `bass` (+60…+130 ms
off) nor `nb` (+150…+175) falls within ⅛ beat (62 ms) of the kick reference on straight, so the rule would fall
back to today's leader there and gain nothing; widening the tolerance enough to take bass on straight also admits
`osf` / `nb` on the "and" at 174 BPM (½ beat = 172 ms). Also on the WAV of song_7 every tracker except b0 sits at
−0.38…−0.41 beat in tempo-correct frames, so "agree with b0" would select nobody there either.

**Verdict:** no lever, no code, no config. A b0 reference would need the bands[0] path changed natively (shorter
window / every frame) and a check that the phone's 20–60 Hz carries the kick at all on straight — that is native work
and a new trace collection, not a Dart lever. The `pst` diagnostic on this branch is unchanged.

**Revert:** nothing (documentation only).
