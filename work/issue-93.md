# Issue 93 — Dev system: per-agent effort, CLI update

_Renumbered from issue-90 on 2026-12-09: issue-90 was already taken by another unmerged branch. Commit messages before the rename still say issue-90._

## Context
Claude Code moved from 2.1.114 (terminal) to 2.1.337 between October and December 2026.
Since 2.1.292 a subagent definition takes an `effort` frontmatter field (`low` … `max`). Without
it, an agent on a model other than the main session's runs at that model's default level, so
the `sonnet` reviewers ran at default depth and the `opus` roles inherited the session level.

## Changes
1. `effort` on each of the 7 agents in `.claude/agents/`:
   `qa-specialist`, `technical-architect`, `visual-experience-specialist` = high (review, DSP,
   architecture, where depth pays); `product-lead`, `mobile-ux-specialist`,
   `business-strategist` = medium; `brand-ui-designer` = low (read-only token audit).
   An Agent call's `effort` parameter still overrides it; `CLAUDE_CODE_EFFORT_LEVEL` overrides both.
2. Global terminal CLI updated: `npm install -g @anthropic-ai/claude-code@latest` -> 2.1.337.
3. `.claude/AI_DEV_SYSTEM.md`: effort column in the role table, CLI note refreshed.
4. `REVIEW.md` at the repo root for `/code-review`: what Important means, nit cap 5, what CI
   already covers, evidence rules, and per-area checks (`lib/audio`, group sync, native), drawn
   from CLAUDE.md, `qa-specialist` and the dsp-change / crowd-networking / crowd-native skills.
   One root file instead of folder files: folder files are skipped for PR-number and path targets.
   CLAUDE.md rule 9 lists it as an allowed .md (owner OK 2026-12-08). Takes effect after a push
   to `origin/main` (read from the default branch).

No app code, config or behaviour change. Eval gate not applicable.

## Verify
`python .claude/hooks/health.py` OK, `python .claude/hooks/verify.py` OK (2026-12-08).

## Revert
`git revert <sha>` (the CLI update stays; downgrade with `npm install -g @anthropic-ai/claude-code@2.1.114`).
