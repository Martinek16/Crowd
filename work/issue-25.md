# issue-25 — published tempo below 90 BPM is read at ×2 (SPEC R2, campaign lever after L4)

**Status:** diagnosed 2026-10-05, **no lever built — hypothesis falsified on the traces before code.**
Branch `feat/issue-17-pr` (worktree `C:\Crowd\crowd_test`, 1.6.7+113). Numbered 25, not 24: `work/issue-23.md`
and `work/issue-24.md` (group sync M1) are both taken on `main`. Follows issue-19 root cause #3.

## Symptom

`real_songwriter_slow_lane_drums_enter` (66.7 BPM, 7 phone clips) and `synth_song_23` (70) are published
at ×2 (issue-19). Goal T2: strict ±4 %; on slow material octave-tolerant must not drop and strict should rise,
without flipping halftime EDM (`drop_halftime_140`) or 120-BPM drums with a strong 2/4 to the slow octave.

## Method

Paired replays, no device. Arm = live 1.6.7 + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1`
(L4), sets base / collect_real_l / collect1 / ab_rate / devreal_P (`eval/run_i24.sh oct`, raw
`eval/phone/i24_oct*`). New: the eval `tmp` row logs `perl`, the periodicity's best lag BEFORE the 90–180
fold (`AudioAnalyzer.periodLagMs`, read-only), carried as column 13 of `tempo_sources.py` rows;
`tools/eval/slow_octave.py` answers both questions below. Flag-free change: totals identical to
`t19o_oct*` on all five sets (47.88 / 47.91 / 48.36 / 65.60 / 50.28).

## Evidence

**Where the slow octave is thrown away (songwriter, devreal_P, ablation of one track):**

| arm (L4 base +) | pub strict | pub ×2 |
|---|---|---|
| — | 0 | 100 % |
| `tfg_enabled=0` | 19 | 81 % |
| `aa_tempo_dwell_enabled=0` (± tfg, ± bank_veto) | 30 | 66 % |
| BEX alone (live, any arm) | 50 | — |

Three stages, not one: (1) `TempoFloorGuard` (`tempo_floor_guard.dart` `shouldHold`) holds a ½ drop in a soft
passage and re-engages the frame after its 20 s cap, so BEX's held 66 never reaches the dwell; (2) the dwell's
6 s alias window; (3) with both off, `TempoConsensus` publishes the IOI ×2 (129.7) + bank (128) pair as soon as
BEX has not been stable for 2 s (row 88.5 s, override #2) and `bp_tempo_hold` keeps it (96–124 s).
The IOI is not clamped at 80 on these clips — it reads the eighths (129.7, dP 105/105 s at ×2) — so
`bpm_range_min` is not the cause. song_23: BEX stable is ×2 on 46/46 s, the raw periodicity is at ×2 on 41 s
vs ×1 on 24; only bank/nat see 70 (38 / 33 s).

**Hypothesis 1 — a fold change is enough.** Falsified if the periodicity's overall accuracy drops more than
it gains on slow truth. Periodicity within ±4 % (clarity ≥ 0.3):

| set | fold 90–180 (live) all / slow | fold 60–120 all / slow | no fold all / slow |
|---|---|---|---|
| base | 81.3 / 0.0 | 32.8 / 69.5 | 47.5 / 62.9 |
| crl | 74.4 / 0.0 | 33.2 / 67.3 | 44.4 / 67.3 |
| devP | 79.2 / 0.0 | 52.9 / 89.9 | 50.7 / 84.1 |
| c1 | 89.9 / 0.7 | 27.0 / 89.5 | 62.3 / 57.9 |

The raw lag sits at the SLOW level on most 120–170 BPM material too (EDM detection 130 dP 104/140 s at ½,
mus_jump 140, mountain_king, synth songs 1/2/8/10/13/18–24). **Falsified**: the fold costs 30–60 points.

**Hypothesis 2 — a slow-octave witness (periodicity raw lag at S < 90 on ≥ 5 of the last 8 s, clarity ≥ 0.3,
AND BEX's last stable value within 4 s at S; or the bank at S on ≥ 5 of 8 s).** Falsified if it fires on
wrong seconds as often as on right ones. Counterfactual over all five sets, 1 Hz:

| witness | right | WRONG | songwriter right (7 clips) | wrong on |
|---|---|---|---|---|
| BEX | 64 | 166 | 20 | mus_halftime_140 61, song_21 19, song_20 18, song_22 17, song_15 16, song_18 14, song_8 / song_24 7 |
| bank | 69 | 234 | 0 (5 wrong) | mus_halftime_140 61, mus_jump_100_140 cells 25–34 each, song_15 12 |

(The "right" seconds outside songwriter are waltz_90 and song_11, already published right.) song_23 gets
nothing from either. **Falsified**: on phone audio the evidence available in the pipeline (OSF periodicity,
BEX, bank, nat, IOI) does not separate a 66 BPM song from a 120–170 BPM song whose kick/snare pattern
repeats every two beats — both look like "slow pulse + ×2 eighths". A lever gated on it would buy
songwriter ~20 s and cost ≥ 166 s elsewhere, including the halftime case the brief forbids.

## Root cause

The slow octave is not missing from the detectors (BEX 50 %, raw periodicity 75 % on songwriter dP), it is
indistinguishable from a two-beat pattern at double the tempo with every signal the Dart pipeline sees. Three
stages then pick ×2 (TFG hold, dwell alias window, consensus IOI ×2 + bank pair), but removing them only
reaches BEX's 50 % on songwriter and would remove the very protection that keeps 120–170 BPM songs at ×1.

## Implementation

None in the DSP. Diagnostic only: `AudioAnalyzer.periodLagMs` getter (read, never fed back), `perl` in the
`tempo_log` row (`tools/eval/run_eval.dart`), column 13 in `tempo_sources.py` rows, `tools/eval/slow_octave.py`.

## Results

| arm × set (score / tempo strict real) | base | crl | devP | c1 | ab_rate |
|---|---|---|---|---|---|
| live + bl 100/110 (without L4, `t19o_base*`) | 46.85 / 42.2 | 47.30 / 46.5 | 45.89 / 42.8 | 64.65 / 75.8 | 49.67 / 66.6 |
| + L4 (`i24_oct*`, = `t19o_oct*`) | 47.88 / 46.8 | 47.91 / 49.6 | 48.36 / 56.2 | 65.60 / 79.4 | 50.28 / 68.8 |
| + slow-octave lever | not built (falsified above) | | | | |

Offline corpus, field_eval and the `bl_dh_rate` songwriter check were not run: there is no lever to measure.
`bl_dh_rate`'s songwriter −11.2 stays (issue-18 attributes it to phase on stride 2/4, and the tempo cannot be
moved to 66 without the losses above).

**Verdict:** stop. No flag. A slow-octave decision needs a signal the pipeline does not have yet — a
kick/bass-band periodicity (native b0/b1 rises) that sits at the slow period on songwriter and at the beat on
four-on-the-floor — measured on phone traces with `slow_octave.py`-style right/WRONG counts BEFORE any code.
Untested: whether such a band signal exists in the TRACE=1 features (the traces carry the bands; not measured
here). **Revert:** nothing to revert in behaviour; the getter / tool lines are inert.
