# 05 — Execution Model, AI Organization & Integrated 6-Stage Roadmap

## 1. Six Permanent Product Domains

To stop unrelated ad-hoc edits from breaking other parts of Crowd, every initiative belongs to one of six permanent domains with clear ownership and measurable gates:

| Domain | Primary Goal | Owned Surfaces & Artifacts | Non-Negotiable Quality Gate |
|---|---|---|---|
| **1. Brand & Design** | Cohesive, recognizable, professional product identity | Brand tokens ("Warm Signal"), typography, logo/mark, `crowdapp.live` visuals, Figma/HTML spec | 100% token parity across App, Web, Store & Marketing; zero dead fonts/colors |
| **2. Mobile Experience** | Effortless "Open → Connect → Enjoy" across all screens | Navigation shells, Onboarding, Home, Setup, Join, Settings, Visualizer overlays, l10n, accessibility | 0 layout overflows (`320–1024 px`, `2.0×` scale), all 9 locales complete, E2E flow tests green |
| **3. Visual Experience** | Four iconic, musical, safe effects with distinct character | `Basic`, `Pulse`, `Flow`, `Flash`, `MusicalConductor`, Palettes, Setup Previews, `FlashLimiter` | All 4 effects share NO PULSE, `brt_env`, group sync, & un-bypassable `<= 3 Hz` WCAG floor |
| **4. Core Technology** | Invisible background reliability (audio, sync, platform) | Kotlin/Swift native capture, `AudioAnalyzer`, P2P transport/sync, HAL breakers, Crashlytics, RLS | `make eval` green on real + synth corpus; physical 2–20 phone click p95 `<= 25 ms`; 0 P0 security/consent bugs |
| **5. Web & Platform** | Credible public web + honest deterministic diagnostics | `crowdapp.live`, `webapp` Control Center, Supabase schema, versioned `dsp_config`, Phase 2 Organizer portal | Authenticated webapp, 0 fake fallback metrics, validated append-only config |
| **6. Business & Growth** | Focused market wedge, launch compliance & monetization | Google Play / App Store ops, privacy/terms, 14-day closed beta, organizer partnerships, pricing | Play Policy compliant, ≥99.5% crash-free closed beta, validated organizer demand |

---

## 2. Governed 7-Agent AI Operating Model (Down from 18+ Agents)

Currently `.claude/` has **18 agents** (15 defaulting to expensive `inherit`/Opus), **10 `egm@egm` plugin agents**, a conflicting `.agents/hooks.json` Stop hook, and ~26 MB of dead `.claude-flow`/`.swarm`/`ruvector.db` artifacts.

**Target Lean Structure (7 Governed Roles — matching your exact operating vision):**

| Agent Role | Absorbs Current Agents | Model Tier | Authority & Guardrails |
|---|---|---|---|
| **1. Product Lead** | Main session (`crowd-dev-workflow`) | Flagship (Opus) | Owns product vision, prioritizes stages, approves cross-domain plans, reports in Slovenian. |
| **2. Brand & UI Designer** | `product-consistency-reviewer` + design system ownership | Sonnet | Guards Warm Signal tokens, typography, radii, shell consistency, and preview-to-runtime accuracy. |
| **3. Mobile UX Specialist** | `flutter-engineer` + `android-engineer` + `ios-engineer` + `hardware-oem-specialist` | Sonnet (Opus on complex native) | Implements screens, lifecycle, responsive layouts, l10n, and native Android/iOS platform code. |
| **4. Visual Experience Specialist** | Visualizer/Effects + `audio-dsp-engineer` visual seam | Flagship / Sonnet | Owns `Basic`, `Pulse`, `Flow`, `Flash`, `MusicalConductor`, palettes, and `FlashLimiter`. |
| **5. Technical Architect** | `software-architect` + `realtime-network-engineer` + `security-robustness-reviewer` | Flagship | Owns DSP/network architecture, Supabase RLS/schema, remote config governance, and security reviews. |
| **6. QA Specialist** | `test-engineer` + `eval-benchmark-specialist` + `field-test-director` + `adversarial-reviewer` | Sonnet / Haiku (runs) | Runs `verify.py`, `make eval`, E2E tests, physical click-test plans, and adversarial PASS/FAIL gate. |
| **7. Business Strategist** | Web/Brand copy + `telemetry-analyst` (product insights) | Sonnet | Maintains `crowdapp.live` messaging, Control Center product metrics, store assets, and monetization validation. |

**Mandatory Governance Rule (Spec-Before-Code):** No major implementation starts without an approved specification and measurable exit criteria (Specify → Architecture & iOS Check → Implement → Physical Verification → Pass/Fail Gate). No agent modifies visuals, DSP thresholds, or `dsp_config` ad-hoc. Every change requires (a) alignment with this Blueprint, (b) `verify.py` + domain gate pass, and (c) Founder approval before `main` merges, `dsp_config` fleet writes (`set` and `v2`), DB security migrations, or builds. AI system consolidation follows an **audit-first, reversible** path (no blind deletion of legacy folders).

---

## 3. Integrated 6-Stage Roadmap (Official Founder Sequence)

*Follows the founder-approved sequential execution order and merges all technical P0/P1 findings from [docs/product-audit/15-development-roadmap.md](file:///c:/Crowd/crowd/docs/product-audit/15-development-roadmap.md). Detailed exit gates for every stage live in [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md).*

### Stage 1 — Product & Brand Identity Lock
- Lock Warm Signal brand tokens (`#EFE9D3`, `#161513`, `#0F7C85`, `#C4472F`, `#C06F1E`, `Geist`, `JetBrains Mono`, `Archivo Black` display rules, `Crowd.` vs `crowd_mark`), UX principles, Spec-Before-Code discipline, and the read-only `.claude/` usage/duplication audit map before any AI cleanup.

### Stage 2 — UI/UX Unification
- Consolidate `CrowdTokens` + native light/dark `ThemeData` (fix dark splash flash, dark QR contrast, Celebration button contrast, remove dead `Oswald`/`Roboto` 660 KB & dead UI classes).
- Unify `JoinScaffold` → `CrowdSubpage`, standardize `CrowdButton` & `r8`/`r12`/`r16` radii, fix all `320–1024 px` / `2.0×` scale / split-screen breaks, unify `VisualizerScreen` overlays & lifecycle bugs (`_sessionStartHeldForIntro`, `edgeToEdge`, `DisplayMode.auto`, `inactive` debounce), hide iOS-broken calibration, and complete 9/9 locales—preserving iOS parity compatibility.

### Stage 3 — Music & Visual Effects Quality
- Restore real-music WAVs/hashes in `corpus/real_*` (`make eval`), enable `se_audio_clock=1` & `show_fresh_analyzer=1`, and eliminate `calm` / `startup` gate failures.
- Extract shared `MusicalConductor` so `Pulse`, `Flow`, and `Flash` share `Basic`'s `NoiseFloorGate`, `PulseState` (`NO PULSE`), `brt_env`, and local safety seam while keeping distinct visual personalities (R4 hard-cut scoped strictly to `Basic`).
- Sync `Flash` via explicit torch bit, fix `Pulse`/`Flow` bugs, verify local WCAG limits (frequency `<= 3 Hz` + flashing area + luminance contrast + red ratio), and fix previews (`Basic` split/motion, remove `customColor3=#FFFFFF`, fix `HomeEffectCarousel`).

### Stage 4 — Stability, Reliability & Critical Fixes
- Deliver clean **Solo Mode** (no forced Nearby/Location permissions), manual **6-character code entry**, `crowdapp.live/join/{CODE}` App Links, working Force-Update store URL, and Just-In-Time permissions.
- Close all P0 blockers: consent-gated PostHog + Supabase/BetaTelemetry + GDPR Art. 17 deletion, hardened Supabase RLS & Storage caps, append-only validated `cfg_write.sh`, remove `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, signed Release `.aab`, native Crashlytics/Sentry, and `group_session_id` observability.
- Execute the **`2 → 5 → 15` phone physical validation ladder** (`tools/sync_clicks.py` + field logs) measuring detection, latency, sync spread, battery, and stability (`15` = validation target, not blanket promise).

### Stage 5 — Web & Product Presentation
- Rebuild `C:\Crowd\landing` (`crowdapp.live`) on Warm Signal tokens with real effect clips, `/join/{CODE}`, live `/privacy` & `/terms`, and `INSERT`-only waitlist RLS.
- Strip fake Mesh fallbacks (`MeshClockTab`, `MeshGridTab`, `MeshNetworkTab`) and add authentication to `C:\Crowd\webapp`; execute controlled `.claude/` consolidation to 7 roles; complete 12-tester / 14-day closed Play test and first live event trials.

### Stage 6 — iOS Parity & Expansion
- Full iOS native Swift stabilization & parity sprint (`BlePlugin.swift`, `DeviceStatePlugin.swift`, `AudioReactivePlugin.swift`, entitlements, iPad config, Xcode CI) + cross-platform Android↔iOS sync validation.
- Build **Layer 2 Organizer Experience** (branded palettes, pre-show readiness, monetization) and **P3 relay sync** for >30–100+ device venues.

---

## 4. Official Approval Status

**Status: APPROVED & LOCKED (2026-11-26).** All six founder decisions (D1–D6), guardrails, the Spec-Before-Code rule, and measurable Stage 1–6 exit gates are formally recorded in [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md).
