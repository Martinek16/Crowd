# issue-146 — music states: false drops, beatless colour change (dark)

Thread "Prepoznaj drope, tišino in govor". Everything is dark (default OFF).
Offline only (PC corpus and unit tests). Nothing is proven on a phone.

## Drops (full AudioAnalyzer replay, 80 traces, events closer than 2 s merged)
Truth: 8 drops on 7 tracks, window -1..+3 s; "false" = any edge outside a window
(unlabelled tracks may hold real drops).

| arm | caught | tracks with an edge 1-8 s early | false | edges/10 s |
|---|---|---|---|---|
| live (bdd + drop_rec + legacy) | 8/8 | 5 | 1268 | 1.73 |
| bdd_enabled=0 | 7/8 | 3 | 340 | 0.47 |
| bdd_strict=1 | 8/8 | 5 | 503 | 0.69 |

bdd_strict adds one synthetic drop (synth_drop_edm_128 at 60 s) for 163 more false
edges. Recommendation: config only, bdd_enabled=0; do not promote bdd_strict.
An energy-step trigger on top of strict changed nothing in the full chain and was removed.

## hcx (SwapEffect only, `hcx_enabled`)
No audible pulse (PulsePeriodicity clarity of the OSF < hcx_weak_clarity) and a live
harmonic branch: colour changes on HarmonicChangeGate's edge (>= hcx_min_gap_ms apart)
with a 1.8 s crossfade; otherwise it holds, also through short silences, for at most
hcx_weak_still_ms / hcx_max_still_ms, then the legacy paths and watchdog resume.
Pulse, Flow and Flash effects are not covered.

17-track eval, hcx off -> on: total 53.91 -> 56.21, Q 84.61 -> 84.94.
Swaps/min in labelled no_pulse parts: speech 57 -> 10, chopin 52 -> 12, pad 68 -> 7,
ambient 56 -> 8. Longest hold inside labelled pulse parts: <= 6 s (speech track 12 s).
FAILS the eval gate: real_ballad_never_easy 58.7 -> 53.1, synth_drop_edm_128 76.2 -> 70.2
(the on-beat latency component drops after a beatless passage). A second short clarity
window (4 s / 6 s) did not fix synth_drop_edm and cost most of the calm gain.
On 78 traces the clarity test alone calls 8.3 % of labelled pulse time beatless
(worst: synth_ballad_72, waltz), bounded by the still caps.
No rap material in the corpus.
