# issue-32 — calm parts (breakdown, vocals only, one element) on the phone: how full is the arrangement

**Status:** OPEN 2026-10-08. Offline only (phone traces, no device). Branch `feat/issue-32-calm` off `main`
(a742aa7, 1.6.7+115), worktree `C:\Crowd\crowd_phase`. Scripts and raw numbers: `eval/t32_calm/`
(untracked, shared eval junction).

## Symptom

Owner (field, 2026-10-06/07): "after clear drums the music calms (breakdown, vocals before a drop) and it
changes on everything; with only one element (just vocals) it should change less". Live swaps/min in calm
sections ≈ drum sections (80–147 vs 77–116). `bl_dh_rate` halves calm swaps but on some clear-drum tracks
reads the drums as weak and halves the beat (promo_ab2 running_breakdown drums 62 → 30 /min). Every c8
threshold moves both (issue-18, issue-29: within-song relative c8 +0.005 AUC; issue-31: kick-band presence
AUC 0.38).

## Angle

Not "is there a drum pulse" but "how full / how busy is the arrangement", from what the trace carries:
per-band transient rate (6 bands, rise > 0.15), band level mean and modulation depth (std / mean over 4 s),
broadband co-onsets (≥ 3 bands rising), band flatness, spectral centroid mean / sd, flux CV, high-band share
of the rise, hi-band (b4+b5) rise periodicity, rms modulation, crest, onset mean, salience — 34 features,
every 500 ms over causal 4 s windows (`eval/t32_calm/feat.py`), plus c8 / c3 / c2 recomputed from the
native OSF with PulsePeriodicity's function. The rule is ASYMMETRIC: flag calm only when c8 is low AND the
arrangement looks sparse, so a clear drum part keeps its tempo rate.

## Measure

Sample = 500 ms, label from the reference section (2 s guard), x ≥ 8 s (8 s window full), rms > 1e-3.
Lag: `eval/t30_align` music lag where present, else the cell's marker lag (`score.json` `lag_s`).
**Drum** = `pulse` sections of straight_to_the_light, edm_detection_mode, edm_running_breakdown,
songwriter_slow_lane (drums part). **Calm** = every `no_pulse` section of a `real_*` track.
Metric: share of calm time flagged at ≤ 5 % of drum time flagged (pooled), real cells only.

## Tune (TUNE sets: collect1, base, collect_real_l, collect_bd, ab_dhr — 118 real cells, 5 071 drum and
5 693 calm samples; `tune.txt`, `search_rooms.txt`)

Single features at a 5 % drum budget (calm flagged): onset mean 0.51, b3 modulation 0.44, centroid sd 0.43,
**c8 0.42**, c3 0.34, b0 transient rate 0.33, hi-band periodicity 0.32, … crest 0.03. c8 alone, by room:
crowd drums flagged **0.23** (the 5 % budget is spent on the crowd room), near 0.03.

c8 AND one or two features (thresholds on a 19-quantile grid of the drum distribution; constraint: pooled
drum ≤ 5 % AND every room's drum ≤ 10 % — c8 alone cannot meet the room constraint):

| rule | calm | drum | worst room drum |
|---|---|---|---|
| c8 < 0.294 AND centroid < 0.496 AND b3 modulation < 0.576 | **0.658** | 0.049 | 0.097 |
| c8 < 0.514 AND centroid < 0.462 AND b3 level > 0.347 | 0.628 | 0.048 | 0.060 |
| c8 < 0.196 AND onset mean > 0.152 AND flux CV > 0.300 | 0.625 | 0.048 | 0.097 |
| c8 < 0.196 AND flux CV > 0.445 | 0.507 | 0.047 | 0.079 |
| c8 alone (5 % budget, room constraint ignored) | 0.424 | 0.050 | 0.231 |

Inside running_breakdown alone (9 tune cells) the band-2/3 modulation depth separates drums from the
breakdown better than c8 (calm flagged at that track's 5 % drum budget: b2 modulation 0.56, b3 level 0.40,
c8 0.25) — a sustained pad / voice keeps the 250–2000 Hz level steady, a drum part pumps it. Persistence
(flag held 2–8 s) lowered calm and drum together — not used.

## Pre-registration (written 2026-10-08 BEFORE any held-out number)

**Frozen candidate** (best tune calm share under the room constraint):
`calm = c8 < 0.294 AND cen4 < 0.496 AND mod3_4 < 0.576`, where cen4 = mean `spectralCentroid` over the last
4 s, mod3_4 = std / mean of `bands[3]` (600–2000 Hz) over the last 4 s, c8 = DensityHeard's 8 s clarity.

**Held out** (looked at once): promo_ab, promo_ab2, ab_dhr_bd, ab_dhr_rooms (real cells), and the new
collect_calm (its 8 real tracks), only once its report exists.

**Worth building only if, on BOTH (a) the four batches pooled and (b) collect_calm:** calm flagged ≥ 50 % AND
drum flagged ≤ 5 %. Compared with c8 alone at the same 5 % drum budget (threshold set on the held-out drum
samples themselves — the most favourable c8 can get) and at its tune threshold 0.111. A fail is a stop, not a
retune.

**If it passes**, the lever (smallest dark change inside DensityHeard / `bl_dh_rate`; new clamped key, default
off, `reset()`, breaking tests) must pass a paired replay on held-out vs live: calm swaps/min −≥ 30 %,
clear-drum swaps/min ≥ 0.95 × live, clear in⅛ not down > 0.01; corpus gate vs `eval/promo_live/score.json`
(no track −2 beyond the known waltz / songwriter); field_eval no hold > 5 s; verify.py green.

Known risk written now: the centroid is absolute — it depends on the phone's mic response and the speaker; every
trace here is one phone (SM-G780G) through one JBL.

## Held-out result (four batches, looked at once, 2026-10-08) — FAILS, no lever

`eval/t32_calm/held4.txt`. 103 real cells (promo_ab2 19 incl. the 4 re-recorded this morning), 5 260 drum and
4 357 calm samples.

| rule (thresholds frozen on tune) | drum flagged | calm flagged |
|---|---|---|
| **candidate** c8 < 0.294 AND cen4 < 0.496 AND mod3_4 < 0.576 | 0.025 | **0.480** |
| c8 < 0.111 (c8's tune threshold) | 0.036 | 0.535 |
| c8 at the held-out 5 % drum budget (0.121, oracle) | 0.050 | 0.618 |
| c8 at the candidate's 2.5 % drum rate (0.101, oracle) | 0.025 | 0.445 |

Criterion (a) calm ≥ 0.50 at drum ≤ 0.05: **missed (0.480)**, and c8 alone does better pooled. Per batch
(candidate vs c8 at 0.111): promo_ab 0.72 / 0.35, promo_ab2 0.69 / 0.47, ab_dhr_bd 0.54 / 0.46,
ab_dhr_rooms **0.36** / 0.60.

Why: the crowd room. By room, candidate vs c8 0.111 (drum · calm): near 0.035 · **0.663** vs 0.042 · 0.458;
loud 0.076 · 0.541 vs 0.022 · 0.472; quiet 0.000 · 0.633 vs 0.006 · 0.676; **crowd 0.000 · 0.023** vs
0.061 · 0.498. Babble at SNR 0 dB brightens the centroid and keeps the 600–2000 Hz band moving, so the
arrangement never reads sparse there — it fails safe (no drum halved) but helps nothing. Per track it misses
bright / moving calm: strum 0.13 (c8 0.74), speech 0.32 (0.71), Chopin 0.36 (0.70).

Information, not a criterion: on the owner's case — the calm part inside a drum track (running_breakdown
breakdown + songwriter intro, held-out) — the candidate flags **0.84** vs c8 0.42 at 5 % and 0.24 at 2.5 %,
with fewer false flags on those tracks' drums (running_breakdown 0.072 vs c8 0.144, songwriter 0.052 vs 0.101).
The arrangement angle sees the breakdown c8 cannot, in clean rooms only; a pooled "all no_pulse" criterion
is dominated by whole-track calm (ambient, speech, Chopin) that c8 already flags.

**Verdict: no build** (a fail is a stop, not a retune). `collect_calm` was NOT opened — (a) already decided
the frozen candidate, so the batch stays an untouched held-out set for any successor (it was still queued
behind promo_ab2 at 09:48, ~2–3 h of recording). A successor would need its own pre-registration, e.g.
in-song calm vs drums as the primary target and a crowd-room guard, judged on collect_calm.
