# Issue 74 — AI System Consolidation (18 -> 7 Governed Roles) & Tooling Cleanup

## Context & Problem
Per the Stage 1 AI system inventory (`docs/design-blueprint/stage-1/ai-system-inventory-and-7-roles.md`) and approved Blueprint Decision D6, the repo carried 18 overlapping `.claude/agents/` files (`15/18` set to `inherit` / Opus), ~25+ MB of dormant Ruflo/Swarm/worktree folders, an active `.agents/hooks.json` conflicting `Stop` hook running a 300s `verify.py` block, obsolete `egm@egm` and `ruflo-agent@ruflo` plugins, a hardcoded user path in `.claude/settings.json`, a missing-path `health.py` failure in `.claude/skills/crowd-networking/SKILL.md`, and a generic Ruflo template in `C:\Crowd\webapp\CLAUDE.md`.

## Changes
1. **Reversible Legacy Archive Created First:** Archived all obsolete/replaced files (`1638` files, `7.57 MB` compressed) to `C:\Crowd\archive\ai_legacy_2026-11-27.zip` and verified archive integrity (`zipfile.testzip() == None`) prior to any removal.
2. **Removed Obsolete Tooling & Conflicting Hooks:**
   - Deleted untracked legacy artifacts: `.claude-flow/`, `.swarm/`, `ruvector.db`, `.claude/worktrees/silly-jemison-3b4fc6/`, `.agents/plugins/egm/`, `../webapp/.claude/`, `../webapp/.claude-flow/`.
   - Removed git-tracked conflicting Stop hook `.agents/hooks.json` (kept `.agents/skills.json`).
   - Disabled `egm@egm` in `.claude/settings.json` and `ruflo-agent@ruflo` in `C:\Crowd\.claude\settings.json`.
   - Updated `.claude/settings.json`: replaced hardcoded Windows `graphify.EXE` path with portable `graphify hook-guard search`, removed stale `feat/ui-redesign-plus-audio*` rule, and added `tools/cfg_write.sh v2 *` to `permissions.ask`.
3. **Consolidated 18 Agents -> 7 Governed Roles (`.claude/agents/`):**
   - `product-lead` (`opus`), `brand-ui-designer` (`sonnet`), `mobile-ux-specialist` (`sonnet`), `visual-experience-specialist` (`opus`), `technical-architect` (`opus`), `qa-specialist` (`sonnet`), `business-strategist` (`sonnet`).
   - Preserved all legacy domain rules, DSP traps, OEM hardware quirks, telemetry query/metric traps, wire constraints, and bench protocols inside the 7 role specs, enforcing all 6 Founder Guardrails (strict boundaries, immutable `docs/SPEC.md` & Blueprint locks, `product-lead` vision guard, `qa-specialist` explicit VETO authority, cost-optimal model routing, knowledge preservation).
4. **Updated Skills, Hooks & System Docs:**
   - Fixed `.claude/skills/crowd-networking/SKILL.md` (`org_dash_screen.dart` -> `lib/core/binary_protocol.dart` & `lib/features/visualizer/visualizer_screen.dart`).
   - Updated `.claude/hooks/health.py`, `CLAUDE.md`, `.claude/AI_DEV_SYSTEM.md`, `.claude/skills/crowd-dev-workflow/SKILL.md`, `deep-review/SKILL.md`, `dsp-change/SKILL.md`, `test-campaign/SKILL.md`, and `C:\Crowd\webapp\CLAUDE.md`.

## Verification
- Verified archive integrity (`testzip() is None`, 1638 entries, 7.57 MB).
- Verified `python .claude/hooks/health.py` -> `health: OK` (0 FAIL).
- Verified `python .claude/hooks/verify.py` -> OK (0 FAIL).
