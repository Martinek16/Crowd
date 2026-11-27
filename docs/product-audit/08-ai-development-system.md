# 08 — AI Development System & Automation Audit

## 1. Current AI Infrastructure Inventory (`C:\Crowd\crowd`)

- **`.claude/agents/` (18 agents, 601 total lines, 8,876 chars / ~2,219 tokens in descriptions):**
  - **Write-capable (8):** `android-engineer`, `audio-dsp-engineer`, `documentation-maintainer` (`sonnet`), `flutter-engineer`, `hardware-oem-specialist`, `ios-engineer`, `realtime-network-engineer`, `test-engineer` (`test/` only).
  - **Read-only (10):** `adversarial-reviewer`, `codebase-explorer` (`sonnet`), `eval-benchmark-specialist`, `field-test-director`, `performance-engineer`, `product-consistency-reviewer` (`sonnet`, no Bash), `research-engineer` (`WebSearch`/`WebFetch`), `security-robustness-reviewer`, `software-architect`, `telemetry-analyst`.
- **`.claude/skills/` (9 skills):** 6 auto-invoked (`crowd-dev-workflow`, `crowd-native`, `crowd-networking`, `dsp-change`, `investigate-bug`, `test-campaign`) + 3 manual commands (`deep-review`, `dev-health`, `verify`).
- **`.claude/hooks/` (3 deterministic Python scripts):**
  - `hooks.py` (144 L): `session-start` + `stop` mtime gate (with `stop_hook_active` anti-loop guard).
  - `verify.py` (260 L): scoped `flutter analyze`, owning `flutter test` suites + reverse-import check, JVM Kotlin harness compile, syntax checks, diff hygiene (secrets, `print()`, `DateTime.now()` in `lib/audio`, TODOs, >5 MB files, ARB vs l10n), and eval reminder.
  - `health.py` (212 L): validates agent/skill frontmatter, hooks, paths, tools, gitignore. **Run live 2026-11-26:** `1 FAIL` (`crowd-networking/SKILL.md` references deleted `lib/features/group_mode/org_dash_screen.dart`), `1 WARN` (`claude` CLI `2.1.114 < 2.1.200`).
- **CI (`.github/workflows/ci.yml`, 27 L):** Runs `flutter analyze --no-pub` and `flutter test --no-pub` on `pull_request` and `workflow_dispatch`.

---

## 2. Concrete Defects, Duplication & Token Waste

1. **Conflicting Stop Hook in `.agents/hooks.json` (Git-tracked):**
   - `.agents/hooks.json:1-11` runs `python .claude/hooks/verify.py` (300 s timeout) directly inside a `Stop` hook—**directly contradicting** `.claude/hooks/hooks.py` and `.claude/AI_DEV_SYSTEM.md:66` (*"never run verify in a Stop hook"*). Any runner loading `.agents/hooks.json` stalls every turn for 90–300 s.
2. **Expensive Model Defaults (15/18 agents on `model: inherit`):**
   - Only 3 agents (`codebase-explorer`, `documentation-maintainer`, `product-consistency-reviewer`) specify `sonnet`; **0 use `haiku`**. When the lead session runs on Opus/Pro, routine log parsing (`telemetry-analyst`), deterministic corpus runs (`eval-benchmark-specialist`), test scaffolding (`test-engineer`), and exploration burn flagship tokens unnecessarily.
3. **Role Overlaps (18 project agents + 10 `egm@egm` plugin agents = 28+ personas):**
   - `android-engineer` ↔ `hardware-oem-specialist` overlap on Kotlin HAL/audio/display quirks.
   - `audio-dsp-engineer` ↔ `eval-benchmark-specialist` ↔ `telemetry-analyst` ↔ `field-test-director` split one tight DSP-eval-telemetry loop across 4 agents (causing handoff overhead).
   - `adversarial-reviewer` ↔ `security-robustness-reviewer` ↔ `performance-engineer` ↔ `product-consistency-reviewer` duplicate review passes.
   - `.claude/settings.json:79-81` enables external `egm@egm` (`.agents/plugins/egm/`, 92 files / 611 KB) adding 10 generic review/synthesizer agents on top of Crowd's bespoke reviewers.
4. **Missing Permission Guard on Destructive Config Overwrite:**
   - `.claude/settings.json:28-29` gates `tools/cfg_write.sh set *` behind `ask`, **but omits `tools/cfg_write.sh v2 *`** (which replaces the entire live `dsp_config` JSONB blob).
5. **Hardcoded Machine Paths & Stale Docs:**
   - `.claude/settings.json:70` & `.mcp.json` hardcode `C:/Users/marti/...` Windows paths and a specific Supabase project ref.
   - `.claude/AI_DEV_SYSTEM.md:107` falsely claims *"No CI: `.github/` does not exist"* and omits `test-campaign`.
6. **Dead Legacy Swarm Bloat (~26 MB+ in `crowd` + `webapp`):**
   - `.claude-flow/` (10.97 MB, 1,252 files), `.swarm/` (13.22 MB), `ruvector.db` (1.59 MB), orphaned `.claude/worktrees/silly-jemison-3b4fc6/`, plus `webapp/.claude/` Ruflo template bloat (`byzantine-coordinator`, `crdt-synchronizer`, etc.) add context/workspace confusion while doing zero active work.

---

## 3. Recommended Lean Agent Architecture (Evaluation of Proposed 8-Role Model)

The founder's proposed ~8-role model fits Crowd's actual workflow far better than 18+ overlapping agents:

| Consolidated Role | Absorbs Existing Agents | Recommended Model Tier | Primary Responsibility |
|---|---|---|---|
| **1. Lead Orchestrator** | Main session (`crowd-dev-workflow`) | Flagship (Opus / High) | Triage, planning, context ownership, final merge of findings, Slovenian reporting |
| **2. Product & Architecture Reviewer** | `software-architect` + `product-consistency-reviewer` + `adversarial-reviewer` | Flagship / Strong Sonnet | Level 3–4 design review, SPEC compliance, adversarial PASS/FAIL gate |
| **3. Mobile Engineer (Flutter + Platform)** | `flutter-engineer` + `android-engineer` + `ios-engineer` + `hardware-oem-specialist` | Sonnet (Opus for complex native) | UI, lifecycle, Kotlin/Swift plugins, Store compliance |
| **4. Audio & DSP Specialist** | `audio-dsp-engineer` + `eval-benchmark-specialist` | Flagship / Strong Sonnet | `lib/audio`, native FFT/PLL, `make eval` gate |
| **5. Networking & Sync Specialist** | `realtime-network-engineer` | Flagship / Strong Sonnet | `group_mode`, UDP/NAN/BLE, clock sync, scale limits |
| **6. QA & Field Test Specialist** | `test-engineer` + `field-test-director` | Sonnet / Haiku | Break-it tests, click-test protocols, regression reproduction |
| **7. Data & Observability Specialist** | `telemetry-analyst` (plus webapp/Supabase scope) | Sonnet (SQL/stats via scripts, not raw LLM crunching) | Webapp diagnostics, Supabase schema/RPCs, deterministic anomaly rules |
| **8. Security & Privacy Reviewer** | `security-robustness-reviewer` | Strong Sonnet / Flagship | RLS, GDPR consent, permissions, secrets, untrusted LAN input |
| *(Optional Utility)* | `codebase-explorer` / `research-engineer` / `documentation-maintainer` | **Haiku / Flash** (Explorer/Docs) | Fast read-only lookups & doc sync (`CLAUDE.md` rule: skip subagent when 1 Grep suffices) |

### Automation Boundaries: Autonomous vs. Human Approval

| Fully Automated (Zero / Minimal Human Involvement) | Always Require Founder / Human Approval |
|---|---|
| `flutter analyze`, `flutter test`, `vitest`, `verify.py`, `health.py`, GitHub PR CI | Merging to `main`, `git tag`, store releases (`aab` / `ipa`) |
| `make eval` / `eval-compare` against corpus + deterministic regression threshold check | Any live `dsp_config` fleet change (`cfg_write.sh set` AND `v2`) |
| Daily deterministic Supabase anomaly digest (queries flagging `cadence_drop`, `crash`, `radio_degraded`) | Supabase DDL migrations touching RLS, auth, or retention deletes |
| Doc freshness checks & stale-path detection (`health.py`) | Changing `docs/SPEC.md`, privacy policy, pricing, or App Store metadata |
| Code review gates (`adversarial-reviewer` / security checklist on PRs) | Physical multi-phone APK installation & acoustic field verification |
