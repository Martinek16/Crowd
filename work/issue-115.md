# issue-115 — Tempo trips to 2/3 / 4/3: a lone detector may not move the tempo (`tsg_*`, dark)

## Problem
Owner (2026-12-12): the tempo jumps "85 <-> 170" during shows. iPhone 12, 1.0.0+154 (incl. builds
from main 366e7e1), 13 sessions of 10+ min on 2026-12-11/12, 594 `bpm_jump` rows with the voters
[bank, ioi, bex, period] (issue-92):

| jump target backed by | jumps |
|---|---|
| 0 or 1 voter (consensus did not act) | 356 (60 %) — 160 of them the Dart IOI alone |
| 2+ voters | 238 |

The IOI parks for minutes on one value (175.3 in abf2ce9a, 166.6 / 175.6 in 7756fed7, 183.2 in
25996a56) and the chain publishes it whenever it becomes the source. Example 6e239d2e @ 21:32:
bank 124 + period 125 agree, the IOI says 92.7 and is published; the consensus restores 124.5
8 s later, 4 s after that the IOI takes it again. Earlier (18:50Z analysis): these are short trips
(median 2-4 s) from the true ~120-130 to its 2/3 or 4/3, not octave errors, so an octave fold
would lock the wrong value. Config levers (tjh stronger hold, trf) were tried live and failed.

## Change
`lib/audio/tempo_support_gate.dart` (TempoSupportGate), in `AudioAnalyzer` after `tjh_*`, before
`trf`. Voters each frame: native tempo, native bank, Dart IOI (not railed), BEX (live), periodicity
(clarity >= `tc_period_min_clar`). Support = voters within `tsg_tol` of a tempo.
- change <= `tsg_jump`: passes;
- candidate with support >= 2: passes;
- otherwise, if the published tempo has earned support >= 2 once since it was adopted: hold it
  while its support exceeds the candidate's; the held value follows its backers' mean;
- adopt the candidate after `tsg_grace_ms` without more backing, or at `tsg_max_hold_ms`.
Skipped (reset) while htg is folded; reset on track-gap flush and in `reset()`.

Keys: `tsg_enabled` 0, `tsg_jump` 0.12, `tsg_tol` 0.04, `tsg_grace_ms` 2500, `tsg_max_hold_ms` 30000.
Telemetry: event `tsg` {k: s|a, from, to, ms}; `tsg` in the `remote_cfg` summary.

## Eval (2026-12-12, cloud; native stage = the owner's recorded traces)
No corpus audio run through the JVM harness here (no Android SDK in the cloud container). Instead:
the Dart pipeline replayed on the native feature traces of the owner's last `make eval`
(`eval/out/<track>/trace.run1.jsonl`, 78 tracks) via `run_eval.dart` job `trace`, scored with
`tools/eval/metrics.py`; config `tools/eval/config/1.0.0.json` + the live row's tjh / bank-veto
cooldown / bph keys. Base reproduces the owner's per-track score (real_edm_running_breakdown 61.06).

| arm | corpus total | tracks < -2 | tempo_strict | phone traces jumps/min |
|---|---|---|---|---|
| base (live row) | 65.35 | — | 0.834 | 1.34 |
| v1 exact support | 65.32 | guitar_strum -5.47, song_11 -5.11, song_21 -2.96 | 0.841 | 0.81 |
| v2 + octave support | 65.11 | guitar_strum -20.15, song_11, song_21 | 0.841 | 0.96 |
| v3 v1 + earned-only | 65.43 | guitar_strum -5.47 | 0.841 | 0.85 |
| **v4 v3 + held follows backers (shipped)** | **65.50** | **none** (worst jump_100_140 -1.28) | **0.845** | **0.85** |
| v4, `tsg_grace_ms` 5000 | — | — | — | 0.78 |

Phone traces = the six field goldens in tools/results (test-day runs 1, 2, A2, field 2def / 63f /
c32; 197 min of real songs through a phone mic), published-tempo changes > 15 % between 1 s rows,
music only. Every trace improved (run1 1.18 -> 0.47, 63f 2.38 -> 1.40/min).
Eval gate: total >= base and no track regresses by more than 2 points — PASS for v4.
Caveat (QA): the corpus gain is one track (synth_ballad_72 +13.1); the other 77 net about -1.9.
The corpus mostly says "does no harm"; the evidence for the goal is the phone-trace jump rate.
A real tempo change only one detector sees is published ~2.5 s later (grace).

QA round 1 (CHANGES_REQUIRED): a one-frame flicker back near the held tempo ended the hold and
restarted the grace / max-hold clocks, so a wrong tempo could stay forever. Fixed: a hold ends on
the candidate's return only after it stayed near for 500 ms (`TempoSupportGate.nearMs`); max
hold now counts the whole excursion; `tsg_grace_ms` >= 500 and `tsg_max_hold_ms` >= 1000 (no
"0 = no cap"); `tsg` rows at most every 2 s with session totals `ns` / `na`. Re-run (v5): corpus
65.50, worst -1.28, phone traces 0.85/min — unchanged.

## A/B
B arm `tsg_enabled=1` (in-session `alt_b`, 5-min blocks). Expect `bpm_jump`/min down ~35 % in B,
`tsg` events with k=s outnumbering k=a, lock % and swap cadence unchanged.
Needs a build from main containing this change. Revert: `tsg_enabled=0`.

QA round 2 (CHANGES_REQUIRED): a 500 ms return debounce is shorter than grace, so 0.6 s returns
every 2.4 s still restarted the clocks. Fixed: a hold ends on the candidate's return only after it
stayed near for `tsg_grace_ms` — grace is the single "returned for real" threshold and max hold
bounds the whole excursion. Re-run (v6): corpus 65.50, worst -1.28, phone traces 0.85/min.
