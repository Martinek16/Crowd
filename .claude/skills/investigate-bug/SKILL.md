---
name: investigate-bug
description: Crowd bug and regression investigation procedure — use when something behaves wrong or differently than before (colour freezes, swaps too fast/slow, wrong tempo, reacts to speech, dark screen, group phones drift or lose the host, crash, "worked in the last APK"), before proposing any fix. Covers the known false leads, reproducing offline (eval corpus, show log, unit test), competing hypotheses, bisecting with eval-compare, and root-cause proof.
---

# Investigating a Crowd bug

Goal: a root cause proven by a failing test or a trace — not a plausible story.

## 1. Pin the symptom

- Which build? The APK's reported version picks the config row, not pubspec
  (`app_sessions.app_version`). Which branch/worktree was built? (`git worktree list`)
- Which config was live? `tools/cfg_write.sh show` (read-only). NULL is the Dart default, not off.
- Field session: show log (`tools/device/fetch_showlog.py`, service key — owner) or telemetry in
  the webapp. Do not re-derive telemetry stats here (CLAUDE.md rule 10).

## 2. Rule out the known false leads

Read the "Read before blaming the DSP" list in auto memory and check each entry that matches
the symptom. Most "the DSP is wrong" reports so far were a gate, a config row, the wrong
worktree, or a metric that does not measure what it seems to.

## 3. Reproduce offline, smallest first

1. Unit test with synthetic input (pure Dart, injected time) — fastest, deterministic.
2. Eval corpus track that shows it: `make eval TRACKS=<t>` then read
   `eval/out/<t>/events.run1.jsonl` (`why`, `bpm`, `conf`, `st`, `rms`), `tools/eval/replay.html`.
3. Device: `make device-test` (installed APK; `BUILD=1` only with the owner's OK).
If it cannot be reproduced offline, say so and list what data would make it reproducible.

## 4. Hypotheses

Write 2-4 competing hypotheses, each with the observation that would falsify it. Test the
cheapest first. For genuinely independent hypotheses on a hard bug, investigate them in
parallel (unnamed read-only subagents; an Agent Team debate only if they must challenge each
other). Stop when one survives and the others are falsified.

## 5. Regression? Bisect.

`make eval-compare BRANCH=<suspect> BASE=<last good>` (committed refs; builds temporary
worktrees under `eval/.worktrees`). Or `git bisect` driven by a unit test. Also check whether a
retired A/B arm came back (`docs/ab_flags.md` Retired table).

## 6. Hand over to the fix

Record in `work/issue-<n>.md`: symptom, evidence (numbers, trace rows, `path:line`), root cause,
the failing test. Then continue with `crowd-dev-workflow` (and `dsp-change` for audio).
