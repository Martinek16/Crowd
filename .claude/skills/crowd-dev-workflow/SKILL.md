---
name: crowd-dev-workflow
description: The Crowd lead-orchestrator procedure. Use at the start of ANY request to fix, implement, improve, change, refactor, investigate or review something in Crowd (e.g. "improve silence handling", "implement X", "why does group sync drift", "fix the freeze", "is this commit correct", "review before I merge") — it classifies the task Level 0-4, picks only the useful specialist agents from .claude/agents, sets success criteria, runs the implement -> verify -> review loop with iteration limits, and defines when the task is actually done. Skip for pure questions answerable from memory or one file read.
---

# Crowd lead orchestrator

You (the main session) are the lead. You own the goal, the decisions and the final report.
Agents do deep, bounded work and return summaries. Nobody else decides "done".

## 1. Understand, then classify

Restate the goal in one sentence and the observable success criteria (what a test, eval score
or trace will show). Read just enough code to classify; if unclear after ~5 tool calls, send
`codebase-explorer`.

| Level | Shape | Team |
|---|---|---|
| 0 | question, trivial edit, docs typo | you alone, no agents |
| 1 | small isolated change, 1-2 files, obvious | you (or the domain engineer); `verify.py`; no review |
| 2 | normal bug/feature in one area | explorer if location unknown -> domain engineer (or you) -> `test-engineer` if tests are thin -> `adversarial-reviewer` |
| 3 | cross-component, or domain-complex (DSP decision logic, protocol, provider graph) | explorer + `software-architect` (+ `research-engineer` if a fact is unknown) -> engineer(s) -> `test-engineer` -> `adversarial-reviewer` -> `documentation-maintainer` |
| 4 | high risk: audio pipeline ownership, sync/clock, concurrency, native lifecycle, permissions, release | Level 3 + domain specialist leads the design + `security-robustness-reviewer` and/or `performance-engineer` where the diff touches their area + `product-consistency-reviewer` if user-visible |

Domain engineer by path: `lib/audio`, swap/brightness logic, native OSF/PLL -> `audio-dsp-engineer`;
group_mode / protocol / udp / clock_sync / lib/platform -> `realtime-network-engineer`;
other Dart -> `flutter-engineer`; `.kt` -> `android-engineer`; `.swift` -> `ios-engineer`.

Rules of proportion:
- Do not send an agent to rediscover what one Grep or one file read tells you.
- Never spawn every agent. Each agent must have a question only it can answer.
- Prefer the project agents above over plugin agents with similar names (ruflo-*, cavecrew-*,
  superpowers:code-reviewer) — the project ones carry Crowd's rules.
- Pass each agent what it needs: the goal, the files/lines you already know, the relevant memory
  rules (auto memory is NOT loaded into subagents), and the return format. Never "figure it out".

## 2. Parallelism

- Independent READ work (explorer + research, or two hypotheses) -> launch in one message.
- Code-writing agents in parallel only on disjoint files, each with `isolation: "worktree"`
  (worktrees branch from HEAD: `worktree.baseRef = head`). Otherwise sequential.
- Agent Teams (enabled, experimental): a named agent (`name:` on the Agent call) becomes a
  teammate. Use names ONLY when peers must talk — competing-hypothesis debugging, an architecture
  debate, a multi-lens review. Everything else: unnamed subagents. If teammates fail to appear or
  misbehave, fall back to subagents; nothing here depends on teams.

## 3. Before implementation (Level 2+)

- Owner rules: `work/issue-<n>.md` exists or is created for the change (CLAUDE.md eval rule 3);
  new behaviour is dark-launched; no new flag without an eval result that justifies it; prefer
  removing a mechanism over adding one; SPEC.md is the target and is owner-only.
- Audio/visual behaviour -> load the `dsp-change` skill. Bug or unexplained behaviour -> load
  `investigate-bug` first. Native -> `crowd-native`. Sync -> `crowd-networking`.
- Resolve agent disagreements yourself, with evidence (a test, a trace, a line of code). State
  the decision and why in one line.

## 4. The loop (max 3 fix rounds per stage)

```
IMPLEMENT -> python .claude/hooks/verify.py -> FAIL? diagnose root cause, fix, re-verify
          -> adversarial-reviewer (Level 2+) -> CHANGES_REQUIRED? fix BLOCKER/MAJOR, re-verify, re-review
          -> PASS -> docs (documentation-maintainer, Level 2+ with behaviour/config change) -> report
```

- verify.py picks checks from the changed files (analyze, owning test suites + importers,
  Kotlin harness compile, py/sh syntax, diff hygiene). `--full` for refactors or Level 4.
  `--base <ref>` after commits.
- After 3 failed rounds on the same stage: stop, report what was tried, the evidence, and the
  exact decision or input needed from the owner.
- A reviewer finding you reject needs a one-line reason with evidence, not silence.
- The Stop hook blocks completion once if code changed after the last passing verify. That is a
  floor, not the bar.

## 5. Done means

- verify.py OK (no FAIL); every UNVERIFIED line listed in the report;
- Level 2+: reviewer PASS (or rejected findings justified);
- audio/visual change: eval gate result (`make eval-compare BRANCH=<b>`, after commit; standing
  permission to commit to `infra/*` and feature branches, never merge to main /
  feat/ui-redesign-plus-audio);
- docs + `work/issue-<n>.md` updated; flag, A/B expectation and revert line stated.

Never equate "code written" with done. If evidence is missing, the report says "untested".

## 6. Report (Slovenian, short)

Kaj je spremenjeno (datoteke), zakaj (dokaz), flag in kako ga vklopiti, pričakovanje za A/B,
rezultati verify/testov/eval, UNVERIFIED stvari, kaj mora lastnik narediti (APK, telefon), revert.
