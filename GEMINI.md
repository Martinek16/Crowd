# Project Guidelines

All project rules, architectural constraints and agent procedures are defined in
`CLAUDE.md` and `.claude/`. Read `CLAUDE.md` first and always follow it; this file adds
nothing of its own.

Antigravity runs no Claude Code hooks and cannot spawn `.claude/agents/` as subagents.
So: run `python .claude/hooks/verify.py` yourself before reporting done, and when the
workflow calls for an agent, read its `.claude/agents/<name>.md` and apply it as a checklist.
