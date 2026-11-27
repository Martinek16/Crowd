# Stage 1 Completion Package — Identity, Mini-Specs & AI Inventory

> **Status:** `STAGE 1 APPROVED (2026-11-26) — READY FOR COMMIT REVIEW & SCOPED STAGE 2 START`  
> **Rule:** Source code & config remain untouched until founder selects Commit Plan (`Option A` vs `Option B`) in [working-tree-inventory-and-commit-plan.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/working-tree-inventory-and-commit-plan.md) and opens Stage 2 execution.

---

## 1. Stage 1 Completion Checklist

- [x] **Approved Product & Brand Identity:** Locked in [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md) (`Warm Signal` + D1–D6 + Spec-Before-Code rule + Stage 1–6 exit gates).
- [x] **Five Stage 2 Mini-Specs Approved (Founder Decisions Locked):**
  1. [ms-01-warm-signal-tokens.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-01-warm-signal-tokens.md) — Warm Signal tokens, `Geist` (`w700` optically distinctive wordmark in APK; `Archivo Black` web/presentations only), `JetBrains Mono`, unified status colors, radii, icons, `AppColors` kept until all callers are migrated, unused `Oswald-VF.ttf` / `Roboto-VF.ttf` removed only after zero-reference check.
  2. [ms-02-crowd-subpage-and-themes.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-02-crowd-subpage-and-themes.md) — Unified `CrowdSubpage` (retiring `JoinScaffold`), real Light/Dark `ThemeData` + dark splash + dark-on-light QR, `CrowdButton`, Visualizer overlay unification & lifecycle fixes (`DisplayMode.auto`, `edgeToEdge`, intro gate, `_GuestPhaseOverlay` Exit).
  3. [ms-03-solo-and-manual-code.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-03-solo-and-manual-code.md) — Clean 2-step onboarding, Just-In-Time permissions, explicit **Solo vs. Share with Crowd**, manual 6-char code entry (`EnterCodeSheet`), `crowdapp.live/join/{CODE}` App Links, working Force-Update URL, and Stage 2 removal of `BatteryOptimizationPrompt` + `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
  4. [ms-04-responsiveness-and-accessibility.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-04-responsiveness-and-accessibility.md) — 3 breakpoints replacing `responsive.dart` `dp`/`sp`, fixing overflow/clipping defects (`320 px` to `1024 px`, `420 px` split-screen, `2.0×` real OS text scale), `Semantics`, human/context-reviewed 9-locale ARB parity (fixing 15 missing keys across 6 locales + pruning 206 orphan keys).
  5. [ms-05-effect-previews-and-palettes.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-05-effect-previews-and-palettes.md) — Fixing `Basic` flat `t=0` card preview, **Choice A locked** for `HomeEffectCarousel` (labeled 4-effect carousel with live/animated preview opening `SetupScreen` pre-selected, club photos moved to website/presentations), eliminating phantom `customColor3 = #FFFFFF` leak, aligning swatch sort, adding `Flash` disabled/no-torch warning + hue brightness hint.
- [x] **Approved AI System 7-Role Direction + 6 Guardrails:** [ai-system-inventory-and-7-roles.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ai-system-inventory-and-7-roles.md) (18 agents + 10 `egm` plugin agents + hooks/conflicts + ~26 MB obsolete folder proof + 7-role consolidation with founder guardrails).
- [x] **Full Working-Tree Audit & Commit Plan Prepared:** [working-tree-inventory-and-commit-plan.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/working-tree-inventory-and-commit-plan.md) (all 37 modified tracked + 4 untracked files classified across Issue 72, Issue 73, and `1.7.3+150`, verified clean of secrets).
- [x] **Zero Source Code or Config Changes:** Strictly documentation created/updated under `docs/design-blueprint/stage-1/`.

---

## 2. Resolved Founder Decisions (#1–#4)

1. **`HomeEffectCarousel` (`MS-05`) — Choice A Locked:** Honest labeled 4-effect showcase carousel (`Basic`, `Pulse`, `Flow`, `Flash`) using live/animated previews where feasible; tap opens `SetupScreen` pre-selected to that effect with zero silent state mutation. Club photography moves to `crowdapp.live` & presentations.
2. **`Archivo Black` Font (`MS-01`) — Web & Presentations Only:** Mobile APK uses `Geist` (`w700`, with distinctive optical wordmark styling for `Crowd.` vs `crowd_mark`) — zero extra APK font asset. `Archivo Black` stays strictly on web & pitch materials.
3. **Uncommitted Working Tree (Issues 72 & 73) — Inventoried Before Committing:** All `37` tracked + `4` untracked files are audited in [working-tree-inventory-and-commit-plan.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/working-tree-inventory-and-commit-plan.md) with **Option A (4 commits)** vs **Option B (3 commits)** ready for founder sign-off prior to any `git commit` or Stage 2 edits.
4. **`BatteryOptimizationPrompt` Removal (`MS-03`) — Approved for Stage 2:** Remove `BatteryOptimizationPrompt` and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` during Stage 2 (`AudioCaptureService` `FOREGROUND_SERVICE_MICROPHONE` + `WakelockPlus.enable()` sustain active shows; add contextual help later only if field tests show OEM kills).

### Key Stage 2 Risks & Mitigations
- **Risk — Mixing Stage 2 UI refactor with Stage 3 DSP/effect changes:** *Mitigation:* `MS-01..MS-05` explicitly forbid modifying `AudioAnalyzer`, `SwapEffect`, or runtime `pulse`/`flow`/`flash` DSP logic during Stage 2.
- **Risk — Visual regression during `AppColors` → `CrowdTokens` & `JoinScaffold` → `CrowdSubpage` migration:** *Mitigation:* Keep `AppColors` until all callers are safely migrated; run incremental screen-by-screen checks against `device_compatibility_test.dart`, real OS font scaling, and `verify.py`.
- **Risk — AI hook/agent cleanup breaking local dev workflows or losing rules:** *Mitigation:* Preserve useful knowledge/instructions/references from existing 18 agents before archiving `.claude-flow/`, `.swarm/`, `ruvector.db`, `.claude/worktrees/`, and `webapp/.claude/` to backup ZIP, and validate `python .claude/hooks/health.py` → `0 FAIL`.

---

## 3. Per-Item Founder Approval Checklist (Stage 2 Gate)

| Item | Document | Ready for Sign-Off? | Founder Decision (`2026-11-26`) |
|---|---|---|---|
| **MS-01** | [ms-01-warm-signal-tokens.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-01-warm-signal-tokens.md) | Yes | `[x] APPROVED` *(Geist w700 in APK; staged AppColors removal; verify dead font refs)* |
| **MS-02** | [ms-02-crowd-subpage-and-themes.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-02-crowd-subpage-and-themes.md) | Yes | `[x] APPROVED` *(Full scope)* |
| **MS-03** | [ms-03-solo-and-manual-code.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-03-solo-and-manual-code.md) | Yes | `[x] APPROVED` *(Full scope + Stage 2 BatteryOptimizationPrompt removal)* |
| **MS-04** | [ms-04-responsiveness-and-accessibility.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-04-responsiveness-and-accessibility.md) | Yes | `[x] APPROVED` *(Real OS font scale tests + context-reviewed l10n)* |
| **MS-05** | [ms-05-effect-previews-and-palettes.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ms-05-effect-previews-and-palettes.md) | Yes | `[x] APPROVED` *(Choice A locked)* |
| **AI 7-Role Plan** | [ai-system-inventory-and-7-roles.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/ai-system-inventory-and-7-roles.md) | Yes | `[x] APPROVED` *(7 roles + 6 founder guardrails locked)* |
| **Git Baseline** | [working-tree-inventory-and-commit-plan.md](file:///c:/Crowd/crowd/docs/design-blueprint/stage-1/working-tree-inventory-and-commit-plan.md) | Yes | `[ ] PENDING FOUNDER CHOICE` *(Select Option A or Option B before commits)* |
