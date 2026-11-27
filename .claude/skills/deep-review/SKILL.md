---
name: deep-review
description: Thorough independent multi-lens review of the current Crowd changes or a branch — adversarial correctness plus security/robustness, performance and product-consistency lenses where the diff touches their area.
argument-hint: "[base-ref, default: uncommitted changes]"
disable-model-invocation: true
---

Scope: if `$ARGUMENTS` names a ref, review `git diff $ARGUMENTS...HEAD` plus uncommitted changes;
otherwise the uncommitted changes (`git diff HEAD`, and untracked files from `git status`).

1. Get the file list and classify the areas touched (DSP/visual, sync/network, native,
   permissions/storage/deps/secrets, per-frame hot paths, user-visible behaviour).
2. Launch in ONE message, in parallel, unnamed subagents:
   - `qa-specialist` — always (adversarial review + VETO authority);
   - `technical-architect` — if network, permissions, storage, config parsing,
     dependencies, native APIs, release config, or per-frame/per-packet/painter paths are touched;
   - `brand-ui-designer` — only if behaviour or UI visible to a concert-goer changes
     (Warm Signal, Dark/Light parity, product-consistency rules).
   Give each the goal of the change (from the work/issue file or commit messages), the file list,
   and ask for its standard verdict line.
3. Run `python .claude/hooks/verify.py` (with `--base $ARGUMENTS` if a ref was given) in the
   background while they review.
4. Merge: deduplicate findings, drop anything without a concrete failure scenario, rank
   BLOCKER > MAJOR > MINOR. Resolve disagreements between reviewers by reading the code yourself.
5. Report in Slovenian: overall `PASS` / `CHANGES_REQUIRED`, the ranked findings
   (`path:line — problem — fix`), verify result, and what nobody could verify.
Do not apply fixes unless the owner asks.
