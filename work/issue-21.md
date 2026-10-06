# issue-21 — NO PULSE on the phone (T4), part of issue-15, runbook L6

**Status:** DIAGNOSIS DONE 2026-10-06, no code changed, no config changed. Result: **no lever meets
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
