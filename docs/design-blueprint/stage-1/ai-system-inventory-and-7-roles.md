# AI System Inventory, Usage Proof & 7-Role Consolidation Proposal

> **Status:** `APPROVED DIRECTION WITH 6 GUARDRAILS (2026-11-26) — ZERO FILES MODIFIED OR DELETED YET (Migration Pending Controlled Execution)`

---

## 1. Executive Diagnostic Table

| Area | Verified Findings (Evidence) |
|---|---|
| **Active Roles** | **18 agents** in `.claude/agents/*.md` + **10 external `egm@egm` plugin agents** enabled in `.claude/settings.json:80` = **28 personas** (plus parent `C:\Crowd\.claude\settings.json` enabling `ruflo-agent@ruflo: true`). In actual active workflows (`CLAUDE.md`, 6 auto skills, 3 user commands), `adversarial-reviewer` (`refs=9`), `performance-engineer` (`5`), `audio-dsp-engineer` (`4`), `security-robustness-reviewer` (`4`), `software-architect` (`4`), `documentation-maintainer` (`3`), `product-consistency-reviewer` (`3`), `test-engineer` (`3`) carry most mentions, while `eval-benchmark-specialist`, `field-test-director`, `hardware-oem-specialist`, and `telemetry-analyst` have **`refs = 1`** (listed only in `AI_DEV_SYSTEM.md`, **zero references in any skill or `CLAUDE.md`**). |
| **Duplications** | Three major overlap clusters: **(1) Platform/Hardware:** `android-engineer` ↔ `hardware-oem-specialist` (both edit Kotlin + OEM quirks); **(2) Audio/Eval/Field Loop:** `audio-dsp-engineer` ↔ `eval-benchmark-specialist` ↔ `telemetry-analyst` ↔ `field-test-director` (4 agents for one tight loop); **(3) Reviewers + External Plugin:** `adversarial-reviewer` ↔ `security-robustness-reviewer` ↔ `performance-engineer` ↔ `product-consistency-reviewer` + **10 duplicate `egm@egm` generic agents** (`egm-design`, `egm-codebase-details`, etc.). Additionally, `15/18` agents default to `model: inherit` (burning flagship Opus tokens on routine tasks). |
| **Conflicting Instructions** | **1.** `.agents/hooks.json:1-11` runs 300 s `verify.py` on `Stop`, directly contradicting `.claude/hooks/hooks.py:6-7` & `.claude/AI_DEV_SYSTEM.md:66` (*"never run verify in a Stop hook"*).<br>**2.** `.claude/AI_DEV_SYSTEM.md:107` claims *"No CI: `.github/` does not exist"*, contradicted by `.github/workflows/ci.yml`.<br>**3.** `.claude/skills/crowd-networking/SKILL.md:24` references deleted `org_dash_screen.dart` (causing `python .claude/hooks/health.py` to report **1 FAIL**).<br>**4.** `.claude/settings.json:28-29` gates `cfg_write.sh set *` behind `ask`, **missing `tools/cfg_write.sh v2 *`** (full JSONB overwrite) and keeping stale branch rule `feat/ui-redesign-plus-audio*` (`:35`).<br>**5.** `C:\Crowd\webapp\CLAUDE.md` is generic Ruflo boilerplate referencing non-existent `/src`, `/tests`, and `npm run build && npm test`. |
| **Hooks** | **Active `.claude/settings.json`:** `SessionStart` → `hooks.py session-start` (20 s, stamps session start); `Stop` → `hooks.py stop` (20 s, checks mtime vs `verify.json`, has `stop_hook_active` anti-loop guard); `PreToolUse Bash` → hardcoded `C:/Users/marti/.../graphify.EXE hook-guard search` (breaks on non-Windows/other machines).<br>**Conflicting `.agents/hooks.json`:** `Stop` → `python .claude/hooks/verify.py` (300 s — stalls any runner loading `.agents/hooks.json`).<br>**Manual/CI Gates:** `.claude/hooks/verify.py` (run manually by agents) + `.claude/hooks/health.py` + `.github/workflows/ci.yml` (PR `analyze` + `test`). |
| **Obsolete / Dead Directories** | Forensic proof (`git ls-files = 0`, untouched since `2026-10-02/04`, **`0` references in active configs/hooks/skills**):<br>• `.claude-flow/` — `1,252` files, **`10.46 MB`**, last modified `2026-10-04`<br>• `.swarm/` — `10` files (SQLite backups), **`12.61 MB`**, last modified `2026-10-04`<br>• `ruvector.db` — `1` file, **`1.52 MB`**, last modified `2026-10-04`<br>• `.claude/worktrees/` — `7` files (orphaned `silly-jemison-3b4fc6`), last modified `2026-10-02`<br>• `C:\Crowd\webapp\.claude/` + `.claude-flow/` — `255` generic Ruflo template files, **`1.44 MB`**<br>• `.agents/plugins/egm/` — `92` files (`~0.58 MB` in `.agents/`), enabled only via `"egm@egm": true`. |
| **Proposed Structure** | Consolidate **18 project agents + 10 `egm` plugin agents → 7 governed roles** (`Product Lead`, `Brand & UI Designer`, `Mobile UX Specialist`, `Visual Experience Specialist`, `Technical Architect`, `QA Specialist`, `Business Strategist`) with explicit model tiers (`Opus` / `Sonnet` / `Haiku`), **one single instruction source** (`CLAUDE.md` + `GEMINI.md` pointer), **one non-blocking hook set** (`hooks.py` + `verify.py` + `health.py`), and reversible archiving of dead swarm artifacts. |

---

## 2. Proof-of-Usage Matrix: All 18 `.claude/agents/*.md` Files

*`Refs` counts exact occurrences across `CLAUDE.md`, `.claude/AI_DEV_SYSTEM.md`, and all 9 `.claude/skills/*/SKILL.md` files (minimum `1` = listed in `AI_DEV_SYSTEM.md` table only).*

| Agent File | Model | Lines | Tools | Refs | Target 7-Role Home |
|---|---|---:|---|---:|---|
| `adversarial-reviewer.md` | `inherit` | 34 | Read, Grep, Glob, Bash | **9** | **QA Specialist** (PASS/FAIL gate) |
| `performance-engineer.md` | `inherit` | 31 | Read, Grep, Glob, Bash | **5** | **Technical Architect** / **Visual Experience** (perf gate) |
| `audio-dsp-engineer.md` | `inherit` | 50 | Read, Edit, Write, Grep, Glob, Bash | **4** | **Visual Experience Specialist** / **Technical Architect** |
| `security-robustness-reviewer.md` | `inherit` | 30 | Read, Grep, Glob, Bash | **4** | **Technical Architect** (security review gate) |
| `software-architect.md` | `inherit` | 32 | Read, Grep, Glob, Bash | **4** | **Technical Architect** |
| `documentation-maintainer.md` | `sonnet` | 23 | Read, Edit, Write, Grep, Glob, Bash | **3** | **Product Lead** / **Business Strategist** (docs rule) |
| `product-consistency-reviewer.md` | `sonnet` | 26 | Read, Grep, Glob | **3** | **Brand & UI Designer** |
| `test-engineer.md` | `inherit` | 29 | Read, Edit, Write, Grep, Glob, Bash | **3** | **QA Specialist** |
| `android-engineer.md` | `inherit` | 26 | Read, Edit, Write, Grep, Glob, Bash | **2** | **Mobile UX Specialist** |
| `codebase-explorer.md` | `sonnet` | 27 | Read, Grep, Glob, Bash | **2** | *(Subsumed by lead Grep/Graphify or Haiku utility)* |
| `flutter-engineer.md` | `inherit` | 33 | Read, Edit, Write, Grep, Glob, Bash | **2** | **Mobile UX Specialist** |
| `ios-engineer.md` | `inherit` | 24 | Read, Edit, Write, Grep, Glob, Bash | **2** | **Mobile UX Specialist** |
| `realtime-network-engineer.md` | `inherit` | 32 | Read, Edit, Write, Grep, Glob, Bash | **2** | **Technical Architect** |
| `research-engineer.md` | `inherit` | 25 | Read, Grep, Glob, Bash, WebSearch, WebFetch | **2** | *(Optional web-lookup helper under Lead)* |
| `eval-benchmark-specialist.md` | `inherit` | 45 | Read, Grep, Glob, Bash | **1** *(zero skills)* | **QA Specialist** (`make eval` gate) |
| `field-test-director.md` | `inherit` | 47 | Read, Grep, Glob, Bash | **1** *(zero skills)* | **QA Specialist** (physical 2→5→15 protocols) |
| `hardware-oem-specialist.md` | `inherit` | 38 | Read, Edit, Write, Grep, Glob, Bash | **1** *(zero skills)* | **Mobile UX Specialist** |
| `telemetry-analyst.md` | `inherit` | 49 | Read, Grep, Glob, Bash | **1** *(zero skills)* | **Business Strategist** / **QA Specialist** |

---

## 3. Proposed 7-Role Governed AI Structure

| # | Governed Role | Absorbs | Model Tier | Core Scope & Authority |
|---|---|---|---|---|
| **1** | **Product Lead** | Main session (`crowd-dev-workflow`) + `documentation-maintainer` | **Opus / Flagship** | Owns product vision & Blueprint compliance, sequences Stages 1–6, approves Mini-Specs, merges findings, updates docs, reports in Slovenian. |
| **2** | **Brand & UI Designer** | `product-consistency-reviewer` + Brand/Design guardrails | **Sonnet** | Audits & enforces Warm Signal tokens (`#EFE9D3`, `#161513`, `#0F7C85`, `#C4472F`, `#C06F1E`), `Geist`/`JetBrains Mono`/`Archivo Black`, `CrowdSubpage`, radii, previews, and dark/light parity. |
| **3** | **Mobile UX Specialist** | `flutter-engineer` + `android-engineer` + `ios-engineer` + `hardware-oem-specialist` | **Sonnet** *(Opus on complex native)* | Implements Flutter screens, navigation, Solo/Code flows, responsive layouts, l10n, and Android/iOS platform channels (checking iOS non-regression per D2). |
| **4** | **Visual Experience Specialist** | `audio-dsp-engineer` (visuals & musicality) + `MusicalConductor` | **Opus / Sonnet** | Owns `Basic`, `Pulse`, `Flow`, `Flash`, `MusicalConductor`, NO PULSE behavior, group effect parity, and local WCAG safety limits (`<= 3 Hz`, area, contrast, red). |
| **5** | **Technical Architect** | `software-architect` + `realtime-network-engineer` + `security-robustness-reviewer` + `performance-engineer` | **Opus** | Owns DSP/sync architecture, Supabase schema & RLS, GDPR consent gates, remote config safety, performance ceilings, and security reviews. |
| **6** | **QA Specialist** | `test-engineer` + `eval-benchmark-specialist` + `field-test-director` + `adversarial-reviewer` | **Sonnet** *(Haiku for log/run checks)* | Runs `verify.py`, `make eval` (real + synth corpus), physical `2→5→15` click-test protocols, and acts as independent **PASS / CHANGES_REQUIRED** adversarial reviewer. |
| **7** | **Business Strategist** | `crowdapp.live` + `webapp` product insights + `telemetry-analyst` | **Sonnet** | Owns website positioning, Control Center product metrics (deterministic-first), Play/App Store compliance copy, organizer Layer 2 planning, and monetization. |

*(Plus keeping `codebase-explorer` / `research-engineer` strictly as optional lightweight Haiku/Sonnet read-only helpers only when a single Grep/Search does not suffice.)*

### Approved Governance Guardrails (Founder Locked `2026-11-26`)
1. **Strict Scope & Limits:** Every role file defines explicit ownership, allowed paths, and forbidden actions (`out_of_scope`).
2. **Spec Immutability:** No agent may autonomously alter `docs/SPEC.md` or locked Product/Blueprint decisions (`D1–D6`, `MS-01..MS-05`) without explicit Founder approval.
3. **Vision Guardian:** `Product Lead` checks every Stage/PR against the approved Crowd Product Blueprint before closure.
4. **QA Rejection Authority:** `QA Specialist` has explicit **veto / `CHANGES_REQUIRED` rejection power** over any implementation failing acceptance criteria, `verify.py`, real font-scale checks, or eval gates.
5. **Cost-Optimal Model Routing:** Each task uses the cheapest model tier that still guarantees required engineering quality (Haiku/Flash for mechanical verification & log inspection; Sonnet for standard implementation/UI/reviews; Opus reserved for architecture/DSP/lead orchestration).
6. **Knowledge Preservation Before Archiving:** Before consolidating/archiving the 18 existing `.claude/agents/` files, extract and preserve all domain rules, gotchas, hardware quirks, and invariants into the 7 role definitions & domain skills.

---

## 4. Controlled, Reversible Disposition Plan (KEEP / MERGE / ARCHIVE / REMOVE)

**Execution Rule (per D6):** Execute **only after Founder approves this list**. Archive obsolete folders to a timestamped backup outside git before deleting anything.

| Action | Exact Targets | Rationale & Safety Proof |
|---|---|---|
| **KEEP** | `CLAUDE.md` (Single Source of Truth), `GEMINI.md` (pointer), `.claude/hooks/{hooks.py, verify.py, health.py}`, `.agents/skills.json`, `.github/workflows/ci.yml`, domain skills (`crowd-dev-workflow`, `crowd-native`, `crowd-networking`, `dsp-change`, `investigate-bug`, `test-campaign`, `verify`, `deep-review`, `dev-health`) | Active, deterministic, verified working (`health.py` passes everything except the 1 stale `org_dash_screen.dart` path in `crowd-networking/SKILL.md`). |
| **MERGE** | 1. Consolidate `.claude/agents/` (`18` files → **7 governed role files**).<br>2. Update `.claude/AI_DEV_SYSTEM.md` (or fold directly into `CLAUDE.md` + `crowd-dev-workflow` so **one** instruction source exists) — remove false *"No CI"* claim and stale agent list.<br>3. Fix `crowd-networking/SKILL.md:24` stale `org_dash_screen.dart` reference.<br>4. Replace generic Ruflo `C:\Crowd\webapp\CLAUDE.md` with accurate Next.js Control Center instructions. | Eliminates 11 redundant agent prompts, cuts ~2,219-token overhead, lowers default model cost from 15/18 Opus (`inherit`) to tiered Sonnet/Opus, and brings `health.py` to **0 FAIL**. |
| **ARCHIVE** *(zip outside active repo before removing from working dir)* | 1. `C:\Crowd\crowd\.claude-flow\` (10.46 MB, 1,252 files, untouched since Oct 4)<br>2. `C:\Crowd\crowd\.swarm\` (12.61 MB, 10 files, untouched since Oct 4)<br>3. `C:\Crowd\crowd\ruvector.db` (1.52 MB, untouched since Oct 4)<br>4. `C:\Crowd\crowd\.claude\worktrees\silly-jemison-3b4fc6\` (0.01 MB, Oct 2)<br>5. `C:\Crowd\webapp\.claude\` & `.claude-flow\` (1.44 MB generic Ruflo template) | `git ls-files` = `0`, `0` references in any active script, hook, or skill. Archiving to e.g. `C:\Crowd\archive\ai_legacy_2026-11-26.zip` guarantees 100% reversibility. |
| **REMOVE** *(after Archive + Founder OK)* | 1. **`.agents/hooks.json`** (git-tracked conflict running 300 s `verify.py` on `Stop`).<br>2. **`"egm@egm": true`** in `.claude/settings.json:80` + untracked `.agents/plugins/egm/` (`0.58 MB`, 10 duplicate generic agents).<br>3. **`"ruflo-agent@ruflo": true`** in `C:\Crowd\.claude\settings.json`.<br>4. Stale `feat/ui-redesign-plus-audio*` rule in `.claude/settings.json:35`, while **adding `tools/cfg_write.sh v2 *` to `ask`** and replacing hardcoded Windows `C:/Users/marti/.../graphify.EXE` (`:70`) with portable `graphify hook-guard search`. | Stops conflicting Stop-hook stalls, closes the `cfg_write.sh v2` safety loophole, and removes machine-hardcoded path breakage. |
