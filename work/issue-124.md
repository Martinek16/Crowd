# issue-124 — bank_veto cooldown never starts against a late TempoConsensus (phase 2)

Status: code + tests on `claude/project-thread-t1jyef`; `bank_veto_override_ms` dark (200 = legacy).

## Field / owner
Owner plan 2026-12-13, phase 2: tempo jumps 85 <-> 170 persist on 1.0.0+158 (iPhone 12, session
5b10ff3b: 47-97 jumps/h). `BankVeto.notifyOverridden` only counts an override within 200 ms of
the veto, while `TempoConsensus` confirms a new pair 1-4 s later (`tc_fast_ms` 1000 /
`tc_agree_ms` 4000 live), so `bank_veto_cooldown_ms` = 10000 never engages and the two trade the
published tempo (82 <-> 168 at ~84 BPM).

## Root cause (code)
`lib/audio/bank_veto.dart` `notifyOverridden`: `nowMs - _lastVetoMs <= 200`. A veto that lands
while the consensus is unconfirmed is overridden seconds later, outside that window. Seen on the
Android golden 2026-09-29_runA2 (row 27 replay): veto 156.9 -> 82.0 at 2654.40 s, consensus
override 82 -> 160.3 at 2659.54 s (5.1 s later, no cooldown), veto again at 2659.56 s.

## Change
`bank_veto_override_ms` (`BankVeto.overrideWindowMs`, default 200, clamp 200-20000). Above 200:
an override within the window starts the cooldown only if the tempo it replaces is the vetoed
one (±4 %) and the tempo it publishes is not (> 4 % off) — so a consensus that agrees with the
veto, or one that moves an unrelated tempo seconds later (a new song), never blocks it; one
cooldown per veto (a consensus that overrides every frame does not extend it). 200 = the legacy path, bit-exact.
The analyzer passes the consensus tempo in the published (folded) domain. New counter
`AudioAnalyzer.bankVetoBackoffs`. Arrival logged as `remote_cfg.bkvow`.

## Evidence
- Unit (test/audio/bank_veto_test.dart, group issue-124): the 5b10ff3b shape (chain 168, bank
  84, consensus outvotes after 2 s): legacy >= 50 tempo changes per minute, window 5000 <= 10
  (one veto + one override per 12 s cooldown cycle); keeps-the-tempo override; an override of
  another tempo; clamps.
- Flags off: bit-exact (legacy branch unchanged). Replay rerun after the QA fix: identical.
- Replay, six Android field traces (eval/field/traces, 3.3 h music), row 27 config, published
  tempo change > 15 % between 1 s samples: 258 jumps (1.311/min) for 200, 5000, 8000 and 15000
  alike; 8000 starts one cooldown on runA2. Neutral on Android (few vetoes there: 0-18 per trace).
- iPhone: UNVERIFIED. No iPhone native trace exists yet (issue-121); the 85 <-> 170 case is
  iPhone-only in the field data.

## A/B expectation
B arm `bank_veto_override_ms` = 8000 (covers `tc_agree_ms` 4000 + the 5.1 s seen above).
`bpm_jump` per minute on iPhone shows down where the veto fires (session score unchanged or up);
the `tc` overrides count also drops. Corpus `make eval` before enabling: not run yet.

## Revert
Set `bank_veto_override_ms` = 200 (or remove the key); code: `git revert` of the issue-124 commit.
