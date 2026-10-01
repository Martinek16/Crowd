---
name: dev-health
description: Health check of the Crowd AI development environment (agents, skills, hooks, settings, tool availability) and, with "project", of the project itself (analyze, tests, docs drift, open issues).
argument-hint: "[project]"
disable-model-invocation: true
---

1. Run `python .claude/hooks/health.py`. Report every FAIL and WARN line in Slovenian with the
   one-line fix.
2. If `$ARGUMENTS` contains `project`, also:
   - `python .claude/hooks/verify.py --full --dry-run` to show what a full verify would run, then
     run `flutter analyze --no-pub` and `flutter test --no-pub` in the background;
   - compare the test counts with the ones in CLAUDE.md "Commands" and say if they drifted;
   - list open `work/issue-*.md` (Status line) and `work/CLEANUP.md` items waiting for the owner;
   - `git status --short | head`, current branch, commits ahead of `origin/<branch>`.
3. End with one line: `DEV SYSTEM: HEALTHY` or `DEV SYSTEM: <n> problem(s)`.
Change nothing.
