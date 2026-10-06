# issue-21 — NO PULSE on the phone (T4), part of issue-15, runbook L6

**Status:** DIAGNOSIS DONE 2026-10-06. Cold-start lever (DensityHeard first window, branch feat/issue-21-dh-cold) FALSIFIED by its pre-registered criteria, narrowly (base_n np_viol 435 → 177 > 150; clear swaps 0.896×; on_beat −0.011…−0.013; T5) — stays dark, not for config. Result: **no lever meets
T4 and T8 together on phone data.** The best existing knob is `bl_dh_rate` (dark), a graded rate,
not a NO PULSE state. Main HEAD a742aa7 (1.6.7+115), live config `tools/eval/config/1.6.7.json`.
Scripts and raw numbers: `eval/t21_signals/` (signals.py, field_signals.py, analyze.py, sim.py,
summ.py, arms.sh; analyze.txt, sim.txt, combo.txt, summary.json). Replays: `eval/phone/t21_*`,
`eval/field/t21_*`, corpus `eval/t21_corpus_{base,dhr,dhrr}`.

## Symptom

1. Live: on ambient (ossuary), rubato Chopin, speech and fingerpick drift the show never calms.
   Phone replay of base_n (66 fresh cells): 2035 calm violations, 40 of 48 cells with a no_pulse
   section FAIL the calm gate. 1900 of 2035 (93 %) are `under_4_beats:bl`.
2. `calm_enabled` (killed 2026-10-01) put clear-beat music into NO PULSE ~90 % of the time.

## Mechanism

**1. Live: nothing asks whether a pulse is heard.** `calm_enabled` is not in the live row, so
`PulseState.enabled` stays false (`lib/audio/pulse_state.dart:30`) and `calm` is always false.
`bl_dh_rate` is absent too, so `DensityHeard.strideFor()` returns null and the colour runs on
BarCadence's tempo rule (`visualizer_effects.dart:525-533`). The clock locks on anything. Ossuary
cell 054_near_a, `dh` row t=8575: `bpm 200.0, conf 0.85, st locked, c8 0.031`. The same clip
then has 85 `swap:bl` in 60 s of an ambient pad.

**2. Why calm went to ~90 % on clear beats: its detector does not separate on real music
through the phone.** PulseState counts the bands that rose > 0.15 in one frame, ≥ 2 bands
(`pulse_state.dart:99,105`). It measures the periodicity of that count over 3 s. It goes calm
when the result is < 0.35 for 0.5 s (`:126`). It leaves only at ≥ 0.50 twice, or through the
"fast" return, and it starts calm (`:53`).
- On the phone, that signal (`br_3`) has a p50 of 0.25–0.30 on clear EDM
  (straight_to_the_light 0.30, edm_detection 0.25). On no_pulse it is 0.18–0.22. Both sit below
  `calm_lo` 0.35.
- Trace, base_n straight_to_the_light 000_near_a with calm on: `calm_on clar 0.21` at 17.3 s,
  locked 120 BPM conf 0.85. It flips `calm_off src fast` / `calm_on clar 0.26` within 0.4 s
  (45.5 s → 45.9 s). Over the same frames DensityHeard's `c8` = 0.68–0.77. The clip drops from
  124 to 35 swaps.
- Synthetic tracks played through the same phone (collect1) work: clear-beat swaps 86.7 → 82.1
  with calm on. **The gap is real mixes, not the mic path.**

## Signals: pulse vs no_pulse on phone traces

Sample: 24 675 half-second samples, labelled by the reference sections (2 s guard, silence out).
Sets: base 6898, base_n 6584, collect1 7530, devreal_P 3663; plus 3012 field samples (2 s step,
music time). "Real" = base + base_n + devP. AUC = P(pulse sample > no_pulse sample).

| signal | AUC base / base_n / collect1 / devP | real AUC | real pulse p10/50/90 | real no_pulse p10/50/90 | clear-beat pulse p10/50/90 | field p10/50/90 |
|---|---|---|---|---|---|---|
| `dh_c8` (DensityHeard, OSF autocorr, 8 s) | 0.86 / 0.90 / 0.88 / 0.87 | **0.877** | 0.11/0.40/0.73 | 0.05/0.11/0.22 | 0.17/0.51/0.73 | 0.08/0.29/0.62 |
| native OSF autocorr, 6 s | 0.87 / 0.90 / 0.85 / 0.84 | 0.874 | 0.12/0.40/0.73 | 0.06/0.12/0.23 | 0.19/0.51/0.72 | 0.08/0.30/0.62 |
| `dh_c3` / `dh_c2` | — | 0.834 / 0.803 | | 0.08/0.17/0.31 (c3) | | |
| hi-band rise (b4+b5) autocorr, 6 s | 0.83 / 0.87 / 0.80 / 0.82 | 0.842 | 0.15/0.35/0.62 | 0.10/0.16/0.26 | | |
| whitened rise b1–b4, 6 s | 0.79 / 0.76 / 0.91 / 0.85 | 0.786 | | | | |
| **calm's band-rise `br_3`** | 0.72 / 0.69 / 0.88 / 0.73 | **0.707** | 0.16/0.25/0.47 | 0.13/0.19/0.28 | 0.16/0.26/0.41 | 0.15/0.22/0.38 |
| `br_6` | | 0.764 | | | | |
| native tempo conf / salience / bank conf | 0.73 / 0.67 / 0.96 / 0.70 | 0.70 | 0.09/0.10/0.13 | 0.09/0.10/0.11 | | |
| spectral flux / bass rise / low rise | | 0.58–0.69 | | | | |
| native tempo stability, isBeat IBI regularity | | 0.54 (chance) | | | | |

- Leave-one-track-out logistic regression adds almost nothing (`combo.txt`): c8 alone 0.835,
  c8 + hi-band 0.842, all 12 signals 0.836. **No combination of the captured features beats
  c8.**
- Per track, c8 median: ossuary 0.10, speech 0.10, fingerpick 0.12, Chopin 0.14 (no_pulse)
  against straight 0.66, edm_detection 0.50 (clear). Drumless pulse sections read as no_pulse:
  strum 0.14, waltz 0.12, songwriter 0.28, ballad 0.27. That is the overlap.
- `confidenceTier`/gridTrust gates none of these signals: DensityHeard is fed raw native OSF
  (`visualizer_effects.dart:2661`).

### A binary switch on c8 (simulated, `sim.py`)

Rule: NO PULSE after c8 < lo for `hold` s; back at once on c8 ≥ hi or c3 & c2 ≥ 0.45.
Simulated on the app's own `dh` rows.

| lo / hi / hold | no_pulse caught (real) | pulse (real) | clear-beat pulse | field music (3 traces) |
|---|---|---|---|---|
| .10 / .18 / 8 s | 0.26 | 0.03 | 0.01 | 0.07 0.08 0.08 |
| .13 / .21 / 12 s | 0.29 | 0.05 | 0.02 | 0.07 0.07 0.10 |
| .13 / .21 / 8 s | 0.48 | 0.08 | 0.04 | 0.11 0.13 0.16 |
| .16 / .24 / 8 s | 0.60 | 0.12 | 0.06 | 0.21 0.20 0.21 |
| .20 / .28 / 8 s | 0.69 | 0.17 | 0.07 | 0.30 0.26 0.28 |

- With the field held at ≤ 10 %, a c8 switch catches only 26–35 % of no_pulse time.
- Caveat: the field traces carry no labels. Their low-c8 minutes include real drumless music:
  field_2def minutes 9–15, c8 0.12–0.16, are the drumless One More Time vocal noted in memory.
  So the field share is an upper bound on "NO PULSE on clear beat", not the T8 number itself.
  **T8 cannot be measured exactly until the field traces get pulse/no_pulse labels.**

## Existing knobs, paired replay (same traces, live vs live + arm)

Column definitions:
- `np_viol`: calm violations summed over the cells that have a no_pulse section.
- `FAIL`: cells failing the calm gate, out of the cells with a no_pulse section.
- `clear sw/min`: swaps per minute in the pulse sections of clear-beat tracks (fotf/edm).

| arm | base_n np_viol / FAIL / clear sw/min | base | devreal_P | collect1 | field |
|---|---|---|---|---|---|
| live | 2035 / 40 of 48 / 106.8 | 2025 / 42 / 115.0 | 1243 / 11 of 11 / 98.0 | 947 / 25 of 33 / 86.7 | calm 0, 109–113 sw/min, 0 holds |
| `calm_enabled` 1 (defaults) | 23 / 7 / **28.1** | 26 / 12 / 35.5 | 27 / 5 / 44.9 | 292 / 18 / 82.1 | **calm 0.92–0.94**, 38–44 sw/min, 1–6 holds > 5 s |
| calm lo .15 / hi .22 | 1359 / 40 / 98.3 | 1250 / 42 / 102.3 | 915 / 11 / 98.9 | 789 / 26 / 87.2 | calm 0.18–0.26, 95–99 sw/min |
| calm lo .10 / hi .18 | 1971 / 40 / 106.3 | 1948 / 42 / 113.8 | 1221 / 11 / 98.3 | 881 / 26 / 86.5 | — |
| calm 6 s window, lo .13 / hi .20, hold 6 s, start 0 | 1887 / 40 / 106.8 | 1942 / 42 / 115.0 | 1226 / 11 / 98.0 | 939 / 25 / 86.7 | — |
| **`bl_dh_rate` 1** | **474 / 35 / 93.9** | 598 / 36 / 97.9 | 279 / 10 / 92.6 | 577 / 25 / 85.0 | 76–83 sw/min; 1 hold 5.1 s (c32) |
| + `bl_dh_ev2` .8 | 449 / 35 / 93.9 | 598 / 36 / 97.9 | 279 / 10 / 92.6 | 577 / 25 / 85.0 | — |
| + ev2 .8, `bl_dh_release_ms` 4000 | 283 / 36 / 84.3 | 384 / 36 / 91.3 | 250 / 10 / 90.6 | 567 / 28 / 83.2 | 72–79 sw/min; 1 hold 5.1 s |
| + `bl_dh_release_ms` 1000 | 181 / 35 / 80.1 | 225 / 34 / 87.7 | 186 / 10 / 88.2 | 494 / 27 / 82.4 | 71–77 sw/min; 1 hold 5.1 s |

Notes on the table:
- The `calm_share` from calm_on / calm_off rows undercounts. calm_start and `PulseState.reset()`
  (via the effect's `reset()`) re-enter calm without a `calm_on` row. On 60 s clips the
  clear-beat swap rate is the truthful readout: default calm cuts it 74 %, which means
  ~95–100 % NO PULSE.
- `bl_dh_rate` has no NO PULSE state. On the field it spends 30–33 % of music at bar / two-bar
  rate (every bar), 18–30 % at half and 37–50 % at tempo. Read against T8 that is the same
  frontier as the c8 switch above.
- The 5.1 s field hold (c32 t=1687 s, bl → bl, locked 87.6 BPM, level twoBars, c8 0.14) is a
  skipped bar swap. It exists only with `bl_dh_rate` on (live: 0). Look at it before any field
  run.

**Where the `bl_dh_rate` residual sits.** Count short-gap no_pulse swaps (< 3.75 app beats), live
→ `bl_dh_rate`:

| set | in the first 18 s of a clip | after 18 s |
|---|---|---|
| base_n | 665 → 403 | 1363 → 60 |
| base | 715 → 471 | 1301 → 116 |
| devP (full tracks) | 103 → 81 | 1131 → 191 |

- In steady state the rate cut removes 85–96 % of the violations.
- On 60 s clips, 85–87 % of what is left is the cold start (devP: 30 %). DensityHeard has no
  level until its 8 s window fills. Its first full window counts as strong
  (`density_heard.dart` `if (_lastStrongMs < 0 || strongNow)`), so the tempo rate holds a
  further `releaseMs`. Meanwhile the clock is already locked on a wrong tempo: ossuary runs at
  200 BPM by t=9 s, and stride 1–2 beats there is a violation.

**Corpus gate** (`eval.py --runs 1`, current HEAD, live config): base 63.28.
- `bl_dh_rate` → 63.57. Three tracks below −2: songwriter −11.2, waltz −10.2, song_14 −5.0
  (the known issue-18/19 tempo/octave/phase defects). **The gate fails.**
- `bl_dh_rate` + ev2 0.8 + release 4000 → 63.68, with a fourth track below −2 (song_23 −4.8).
- Corpus calm violations 2683 → 1262 / 1132, but calm FAIL only 50 → 49. A 150 s no_pulse
  track keeps 0 calm points until it is under 8 violations/min, so the score hides a 7× cut
  (ossuary 215 → 31, Chopin 264 → 27, speech 214 → 14).

## Hypotheses tested

| hypothesis | falsified if | result |
|---|---|---|
| H1: calm's band-rise signal separates on the phone | real AUC < 0.8 or clear-beat p50 < `calm_lo` | **falsified**: AUC 0.707; clear p50 0.26 < 0.35 |
| H2: some calm threshold gives clear-beat NO PULSE ≤ 10 % with violations clearly down | at ≤ 10 % clear-beat, violations fall < 50 % | **falsified**: calm .15/.22 gives clear-beat swaps −8 %, but np_viol only −33 % and all FAIL cells stay; field calm 0.18–0.26 |
| H3: a better captured signal exists | best real AUC < 0.9 | c8 0.877; LOTO combos ≤ 0.842 → no signal good enough for a binary switch |
| H4: a c8 switch would meet T8 | field share > 10 % at ≥ 50 % no_pulse caught | **falsified** (with the label caveat): 50 % caught ↔ field 0.11–0.21 |
| H5: `bl_dh_rate` residual is the steady-state detector | most residual after the first 18 s | **falsified on clips**: 85–87 % is the first 18 s (cold start); devP 70 % is steady state |

## Proposed next step (not built)

No config-only lever reaches T4. Promoting `bl_dh_rate` is blocked by the corpus gate (issue-19
tempo/octave) and the 5.1 s field hold.

The one code lever that targets most of what is left is the **DensityHeard cold start**:
- the first full window does not count as strong;
- until the 8 s window fills, the level comes from the 3 s / 2 s windows (c3 and c2 ≥ `evC3` →
  tempo, otherwise bar).

**Falsifier:** on base_n / base, `bl_dh_rate` np_viol 474 / 598 → ≤ 150 / 200, while all of
these hold:
- clear-beat swaps stay ≥ 0.9 × the `bl_dh_rate` arm;
- first-stable-swap latency on clear-beat cells is no worse;
- the corpus is not worse than `bl_dh_rate` on any track.

**Risk:** clear-beat c3 p10 is 0.21, so about half of clear-beat starts would sit at bar rate
until c8 ≥ 0.45 (~8 s). That costs T5.

**Before any of this:** label the three field traces (pulse / no_pulse per minute, by the
owner's ear or by song). Without labels, T8 "NO PULSE on clear beat ≤ 10 %" cannot be told apart
from correct calm in drumless parts.

T4 "0 FAIL" is out of reach on the phone with the captured signals (separation ceiling AUC ~0.88).
The goal stands (frozen); report it as not met.

## Follow-up 2026-10-06: DensityHeard cold start (branch `feat/issue-21-dh-cold` off `feat/issue-18-dhr-losses`)

Offline only. Baseline = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1
bank_veto_down=1 bl_dh_rate=1` (L4 + `bl_dh_rate` + F1, the "arm" below); also reported against L4 alone.

**Falsification, written before any code.** The cold-start lever is KILLED if any of:
1. held-out base_n np_viol does not fall from 435 (F1 arm) to ≤ 150;
2. clear-beat swaps/min < 0.9 × the arm on any set;
3. clear-beat `on_beat` or `swap_in_eighth_share` falls below the arm (> 0.01, the F1 tolerance);
4. T5 (first stable swap, `tools/eval/startup.py --first`) is worse than the arm (fewer segments ≤ 5 s
   or a later median).

Tune set (constants may be chosen here): corpus (`eval.py`), phone `--matrix base`, `--matrix collect1`.
Held out (looked at once, at the end, nothing chosen on them): base_n, ab_dhr, devreal_P, ab_oct_rooms,
field_eval, and ab_dhr_rooms (device batch running now).

**Mechanism (trace, matrix base `real_ambient_ossuary5__054_near_a`, F1 arm, `eval/phone/t18_f1_b`).** `dh` t=8161
`c8 0.012 c3 0.10 c2 0.17` → `dh_rate l tempo` (the forced-strong first window, `density_heard.dart` `if
(_lastStrongMs < 0 || strongNow)`); the clock is locked at 200 → 144.6 BPM and `swap:bl` lands every 0.6–0.9 s
(8.7, 9.3, 9.7, 10.2, 10.9, 12.1, 13.0, 13.8, 14.7, 15.5 s) until t=16291 `dh_rate l twoBars` (release ran out).
The forced evidence stamp (`_lastEvidenceMs < 0 ||`) would have held `half` (stride 2 = still a violation) for the
same 8 s. Timing: the phone replays carry 4.4–5.2 s of recording before the clip, so the first full window lands at
clip 2.9–3.7 s and spans the pre-roll. Violations by clip time (`eval/t21c/summ.py` `np_0_8_18`), F1 arm: base
253 / 188 / 122 in [0, 8) / [8, 18) / rest.

**Lever A (built): the first full window is judged on what it heard** — no forced strong, no forced evidence; the
-1 sentinels can no longer read as "recent" (`_lastStrongMs >= 0 &&`, needed once `bl_dh_release_ms` > the first
window time). Inside `bl_dh_rate`, no new key. The other half of the proposal (level from c3/c2 before the 8 s
window fills) was NOT built: in these replays that span is the pre-roll (clip −2…3 s), the no_pulse grace is 2 s,
and a slow level set on pre-roll silence would make a clear beat at clip 0 wait `upMs` — T5 cost for ≤ 1 s of
counted time.

**Tune set** (corpus, matrix base, collect1; base = L4 → F1 arm → arm + lever):

| set | score | np_viol | clear sw/min | clear on_beat | clear in-⅛ | T5 first seg ≤ 5 s (median) |
|---|---|---|---|---|---|---|
| base (66) | 47.88 → 48.25 → **55.86** | 1775 → 563 → **207** | 67.7 → 61.1 → 57.2 | .225 → .233 → .237 | .173 → .189 → .181 | 3 → 2 → **0** of 48 |
| collect1 (53) | 65.55 → 65.78 → **69.33** | 750 → 468 → 385 | 66.2 → 65.1 → 64.6 | .589 → .590 → .588 | .536 → .537 → .534 | — → 8 → 8 of 47 (10.32 → 10.49 s) |
| corpus (78) | 64.28 → 65.26 → **67.09** | 2123 → 1006 → 825 | — | .669 → .667 → **.655** | .619 → .616 → **.605** | — |

- Corpus vs F1: synth_song_6 −6.6 (on_beat −44: no_pulse intro 0–15.5 s now at `bar`; drums enter, c3/c2 strong
  at 18.4 s, tempo after `upMs` at 22.5 s; the grid returns ~110 ms early and needs ~10 s to converge, F1 had stayed
  at tempo throughout), ballad_72 −3.2 (stride component appears with 14 pulse swaps, 0 legal pairs). vs L4: waltz
  −9.5 (known, issue-18), song_6 −6.6. The corpus clear-beat on_beat drop is song_6 alone (−0.0102 of −0.012).
- base T5: the two cells that lose are synth_mus_jump_100_140 near_b (3.6 → 8.4 s) and crowd (4.8 → 5.9 s): the
  first window reads c8 0.33 (it spans the pre-roll) → `half`; c8 crosses 0.45 at 12.2 s, tempo at 15.7 s (`upMs`);
  meanwhile stride-2 swaps on a drifting clock come 1.1–1.6 s apart and break the stable run.
- Variants tried on the tune set and dropped: **A2** (first window strong when it has evidence): base T5 1 of 48,
  collect1 median 11.99 s, corpus 66.89 (song_6 unchanged); **A + `bl_dh_rate_up_ms` 2000**: np_viol base 220 / c1
  430, corpus Chopin −16.6, ballad_72 −9.2; **G** (no `upMs` for one window after the first answer): base np_viol
  294, T5 base 0, song_6 −6.8. None improves A on the criteria.

**Held out, looked at once** (F1 arm → lever; L4 in brackets):

| set | score | np_viol | clear sw/min (× arm) | clear on_beat | clear in-⅛ | T5 ≤ 5 s |
|---|---|---|---|---|---|---|
| base_n (66) | 47.33 → 54.55 [46.84] | 435 → **177** [1879] | 57.2 → 51.2 (**0.896**) [62.6] | .276 → .278 | .239 → .244 | 1 → 1 of 48 (never 36 → 38) |
| ab_dhr (24) | 44.98 → 53.71 [46.67] | 417 → 145 [882] | 62.0 → 56.0 (0.904) [64.4] | .208 → **.197** | .173 → **.162** | 0 → 0 of 12 |
| devreal_P (13) | 49.25 → 55.61 [48.36] | 273 → 205 [1038] | 62.9 → 62.6 (0.995) [63.7] | .182 → .180 | .160 → .158 | 1 → 1 of 10 (24.7 → 20.8 s) |
| ab_oct (32) | 55.43 → 56.18 [53.52] | 105 → 27 [276] | 63.4 → 58.5 (0.92) [66.3] | .212 → **.199** | .187 → **.176** | 3 → 4 of 32 |
| ab_oct_rooms (32) | 28.51 → 29.65 [35.25] | 231 → 54 [386] | — | — | — | 1 → **0** of 32 |
| ab_dhr_rooms (48, device batch 2026-10-06 crowd/quiet, replayed after the verdict above was written) | 48.41 → 64.99 [48.64] | 418 → 112 [1808] | 64.8 → 61.8 (0.955) [69.9] | .294 → .289 | .249 → .246 | 1 → **0** of 24 |
| field (3 traces) | — | — | swaps/min 65.2/60.2/59.2 → 65.1/60.1/59.2 | on_grid .961/.981/.971 → .960/.982/.971 | holds > 5 s 0 → 0 | — |

Flag off: corpus with L4 only = `eval/t18_base` on every track (64.28, max |diff| 0.0); with `bl_dh_rate` off only
the telemetry shadow level (`onDensity` stride slot) differs.

**Verdict: FALSIFIED by its own pre-registered criteria — narrowly, on every one:**
1. base_n np_viol 177 > 150 (−59 %, not −65 %);
2. base_n clear-beat swaps 0.896 × the arm (< 0.9);
3. clear-beat on_beat / in-⅛ −0.011…−0.013 on ab_oct and ab_dhr (held out) and −0.012 / −0.011 on the corpus
   (tune; one track); the drops sit in 1–3 edm_running_breakdown / edm_detection cells per set;
4. T5 worse on matrix base (2 → 0 of 48, tune), ab_oct_rooms (1 → 0 of 32) and ab_dhr_rooms (1 → 0 of 24); better
   on ab_oct (3 → 4).
ab_dhr_rooms (the freshest held-out set) passes 1–3 (np_viol −73 %, clear swaps 0.955 ×, on_beat / in-⅛ −0.005 /
−0.003); worst cells songwriter quiet_3_B −13.5, crowd_2_B −3.5 (the issue-18 songwriter mechanism).

What it does do: no_pulse violations −59…−79 % against the F1 arm on every held-out phone set, phone scores +0.7…+8.7
(the calm component), field identical. The cost is one mechanism — a pulse whose first window reads middling starts
at `half` and waits `upMs` for the tempo rate (and a slow level keeps the onset paths off, so the grid's phase is not
pulled in; issue-18 F1's songwriter mechanism) — not noise. Stays on the branch, dark inside `bl_dh_rate` (itself
not promotable: waltz gate, issue-18). Not for the live row; the owner decides whether these criteria are relaxed.

**A/B expectation (only if the owner overrides):** arm B = L4 + `bl_dh_rate=1` on this branch: `dh_rate` rows at the
first window show `bar` / `twoBars` on calm music instead of `tempo`; swaps/min in the first ~20 s of calm music
−40…−60 %; drum music whose first window is middling starts at every 2nd beat for ~4–8 s. Long sessions: no change
(field identical).

**Revert:** code — restore the two forced first-window stamps in `DensityHeard.onFrame`
(`_lastEvidenceMs < 0 ||`, `_lastStrongMs < 0 ||`) and drop the `>= 0 &&` guards; config — `bl_dh_rate` = 0.
Raw: `eval/phone/t21c_{a,a2,aup2,g}_*`, corpus `eval/t21c_{a,a2,aup2,g,off}`, field `eval/field/t21c_a.txt`,
scripts `eval/t21c/` (summ.py with clip-time bins, corpus_clear.py, onbeat_t.py, run_tune.sh, run_held.sh).
