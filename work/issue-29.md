# issue-29 — "drums stopped" within a song: a relative signal for the breakdown

**Status:** OPEN 2026-10-07. Offline only (phone traces, no device).

## Symptom

Owner's eye test 2026-10-06 (live config): "after clear drums the music calms (breakdown, vocals before a drop)
and it changes on everything — it should find the right thing, with fewer changes when only one element plays".
Probe of that show: raw kicks ~30 → 0–8 per 5 s in the calm part; swaps stayed 1.0 per beat (BarCadence `bl`
stride 1, clock locked, conf 0.85).

Known (issue-21, issue-18 "Release / hold retune"): across tracks only `dh_c8` separates pulse / no_pulse on the
phone (AUC 0.877). `bl_dh_rate=1` halves no-pulse swaps, but on the phone running_breakdown it sits at `bar` in
BOTH the drum part (c8 0.16–0.31) and the breakdown (0.08–0.17). Release 2000 failed its pre-registered bar.

## Hypothesis

A RELATIVE, within-song signal (c8 or a bass-band onset / periodicity measure over its own running max / median
of the last 20–60 s, or its fall at a section boundary) separates "the drums dropped out" much better than c8.

## Pre-registration (written 2026-10-07 before any measurement; held-out sets looked at once, at the end)

Script: `eval/t29/rel.py`. Sample = 500 ms step, causal, labelled by the reference sections (2 s guard,
silence out). Within-track AUC = mean over the cells that have >= 10 pulse AND >= 10 no_pulse samples of
P(pulse sample > no_pulse sample). Real = `real_*` tracks. Candidates are chosen on the TUNE sets only
(collect1, base, ab_oct, + collect_real_l); the best one (by tune real within-track AUC) is the single candidate
carried to held-out.

Amendment 2026-10-07, after the first tune run and BEFORE any held-out look: the real cells of base / ab_oct are
60 s clips whose first pulse section (0–12 s) falls inside the 8 s c8 fill-up, so they hold no drum history before
the breakdown — they cannot test a within-song relative signal. `collect_real_l` (13 full-length real tracks,
2026-10-04, in neither list) is added to TUNE. It shares songs with collect_bd (different recordings).

Held out: collect_bd, base_n, ab_dhr_rooms, rep_phase (event logs from the issue-18 `ho_base_*` replays, same
traces; c8 does not depend on config).

**The signal is worth building only if BOTH:**
1. its within-track AUC on held-out real cells is >= c8's + 0.10 (pooled over the four held-out sets);
2. it flags the running_breakdown breakdown: threshold θ fixed on the tune set as the p10 of tune real pulse
   samples; in BOTH collect_bd running_breakdown cells >= 50 % of the breakdown samples (84.25–107.75 s) are
   below θ, and <= 20 % of the drum part (30–82 s) is.

Note: a within-track AUC is unchanged by any fixed per-track rescaling, so c8 over its whole-track max scores the
same as c8; a relative form can win only where its normaliser moves over time. The pooled AUC (one threshold for
all tracks) is reported as information, not a criterion.

**If it passes, the lever** (inside the dark `bl_dh_rate` path, no new mechanism outside DensityHeard) must
also pass, on held-out vs baseline (live + `bl_slow_bpm=100 bl_fast_bpm=110 bank_veto=1 bank_veto_oct=1
bank_veto_down=1 bl_dh_rate=1`): no-pulse swaps/min −>= 20 %; clear-beat pulse swaps >= 0.9×; clear in-⅛ not
down > 0.01; no corpus track −2 (`eval.py` + `eval/cmp.py`); field_eval no hold > 5 s; verify.py green.

## Tune result (2026-10-07, before the held-out look)

`eval/t29/tune.txt`, `auc_tune.json`. Within-track AUC, real cells with both labels (ab_oct 12, base 18,
collect_real_l 7; 37 in all):

| signal | ab_oct | base | collect_real_l | all real | pooled real |
|---|---|---|---|---|---|
| `c8` (absolute) | 0.865 | 0.771 | 0.749 | **0.797** | 0.853 |
| c8 / runmax 20 / 30 / 40 / 60 s | 0.52 | 0.41 | 0.73–0.74 | 0.51 | 0.65 |
| c8 − runmax 40 s | 0.42 | 0.32 | 0.69 | — | — |
| c8 / runmedian 30 s | 0.69 | 0.55 | 0.71 | — | — |
| c8 fall (now − max 8–16 s ago) | 0.53 | 0.42 | 0.66 | — | — |
| c3 / runmax 30 s | 0.54 | 0.49 | 0.66 | — | — |
| bass-rise (b0+b1) periodicity 8 s; / runmax 30 | 0.43; 0.32 | 0.47; 0.40 | 0.56; 0.46 | — | — |
| bass-rise energy 2 s; / runmax 30 / 40 | 0.53; 0.42 | 0.58; 0.53 | 0.53; 0.47 | 0.55 | 0.68 |
| bass share of rise; / runmax 30 | 0.48; 0.36 | 0.48; 0.40 | 0.50; 0.42 | — | — |
| b0 level 2 s; / runmax 30 | 0.41; 0.37 | 0.37; 0.42 | 0.46; 0.51 | — | — |
| hi-band (b4+b5) periodicity 8 s; / runmax 30 | 0.82; 0.65 | 0.68; 0.54 | 0.63; 0.61 | 0.72 | 0.82 |
| **`c8relgate`**: 0.45·c8/runmax40 where runmax40 ≥ 0.30, else c8 | 0.868 | 0.779 | 0.786 | **0.809** | 0.838 |
| (control, not relative) c8 mean of last 8 s | 0.848 | 0.820 | 0.707 | 0.808 | 0.855 |

- A pure ratio fails structurally: a no_pulse intro has no history (ratio 1), and drums that ENTER read low
  against nothing (songwriter cells 0.08–0.22, strum 0.07–0.62). Bass-band measures do not separate through the
  phone mic (0.43–0.58; synth collect1 bass-rise energy 0.93 — the synthetic gap again).
- The 60 s clips mislead the other way too: on base / ab_oct running_breakdown hi-band periodicity reads 0.81–0.96
  vs c8 0.66–0.84, but on the full track (collect_real_l) 0.77 vs c8 0.90.
- Carried to held-out: **`c8relgate`** (best relative by tune real within AUC, +0.012 over c8). θ (tune real
  pulse p10) = 0.106. On the tune full-length running_breakdown it already fails criterion 2: breakdown below θ
  0.30 (c8 0.34), drums 0.11 (c8 0.10).

## Held-out result (looked at once, 2026-10-07) — FALSIFIED, no lever

`eval/t29/held.txt`, `auc_held.json`, `flag.py`. Within-track AUC, real cells with both labels:

| set (cells) | `c8` | `c8relgate` | c8 / runmax40 | hi-band periodicity |
|---|---|---|---|---|
| base_n (16) | 0.785 | 0.801 | 0.509 | 0.750 |
| ab_dhr_rooms (7) | 0.891 | 0.910 | 0.232 | 0.688 |
| rep_phase (8) | 0.698 | 0.698 | 0.745 | 0.851 |
| collect_bd (6) | 0.838 | 0.804 | 0.737 | 0.724 |
| **all held-out real (37)** | **0.795** | **0.800 (+0.005)** | 0.545 | 0.756 |

1. Criterion 1 (≥ c8 + 0.10): **fails**, +0.005.
2. Criterion 2 (running_breakdown breakdown, θ 0.106): **fails** — collect_bd 000: breakdown below θ 0.51,
   drums 0.00; 004: breakdown 0.00, drums 0.04 (c8 alone: 0.51 / 0.11).

**Why.** Inside a song c8 already orders drums vs breakdown about as well as anything captured (collect_bd
running_breakdown within AUC 0.93 / 0.78; drums c8 p10/50/90 0.15/0.24/0.40 and 0.13/0.25/0.41, breakdown
0.09/0.11/0.17 and 0.11/0.16/0.24). A normaliser that moves over time adds lag at the boundary and reads 1 where
there is no history (no_pulse intros, drums entering); bass-band energy / periodicity does not separate through the
phone mic. The owner's running_breakdown symptom under `bl_dh_rate` is a level problem, not a missing contrast:
the drum part's c8 (p50 0.24–0.25) sits under `bl_dh_rate_lo` 0.30 and far under `hi` 0.45, so drums and breakdown
both land at `bar`. A relative rule cannot fix that without an absolute anchor, and c8's within-song overlap
(breakdown p90 0.17–0.24 vs drums p10 0.13–0.15) caps any rule built on it.

No code, no branch. Not tested: a measure outside the captured trace features (e.g. a native kick detector with a
real onset model) — the trace only carries 6 band levels, OSF, flux and native tempo fields.
