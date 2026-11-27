# 06 — Officially Approved Product Decisions, Rules & Stage Exit Gates

> **Charter Status:** **LOCKED / APPROVED BY FOUNDER (2026-11-26)**  
> **Purpose:** Official Single Source of Truth for Crowd's product direction, architectural constraints, execution sequence, and stage exit gates. **No major implementation begins until the corresponding specification and measurable exit criteria are approved.**

---

## 1. Officially Approved Decisions (D1–D6) & Guardrails

### D1 — Brand v2 ("Warm Signal") — **APPROVED**
- **Palette & Roles:** Warm Sand (`#EFE9D3`) and Warm Charcoal (`#161513`) form the core canvases; **Deep Teal (`#0F7C85`)** represents Crowd's brand identity, connection, and technology; **Terracotta (`#C4472F`)** and **Warm Amber (`#C06F1E`)** anchor visual effects, live action, and highlights.
- **Typography:** **`Geist`** + **`JetBrains Mono`** are the core typographic system. **`Archivo Black`** is used deliberately and sparingly—primarily for the wordmark and large web headlines.
- **Mark Governance:** `Crowd.` (wordmark) and `crowd_mark` (3-figure symbol) hold clearly separated roles across app headers, launcher/splash icons, web, and QR inlays.
- **Guardrail:** This is **not** merely a color swap—Crowd must establish one recognizable, cohesive visual language across the mobile app, website (`crowdapp.live`), pitch/demo presentations, and the Control Center (`webapp`).

### D2 — Android-First V1.0 — **APPROVED**
- **Focus:** Deliver one genuinely finished, reliable Android product rather than two half-working platforms.
- **Guardrail (iOS Non-Regression):** iOS must **not** become a forgotten platform. Every architectural, UX, wire-protocol, data-schema, and product decision made during Stages 1–5 must explicitly verify that it creates **no unnecessary constraints or deadlocks for iOS parity in Stage 6**.

### D3 — Solo Mode, Manual 6-Character Code & Web Join Link — **APPROVED**
- **Capabilities:**
  - **Solo mode** works cleanly without creating a group or requesting Nearby/Bluetooth/Location permissions.
  - Guests can **manually enter a 6-character invite code**.
  - `crowdapp.live/join/{CODE}` serves as the simple baseline web & App Link join flow.
- **Guardrail (Just-In-Time Permissions):** Open the app → pick mode → start. System permissions (Nearby, Bluetooth, Camera, Location) are requested **only at the moment the user activates the specific feature that needs them**.

### D4 — Shared Visual Effects Architecture — **APPROVED**
- **Individual Effect Character:** `docs/SPEC.md` R4 (*strict two pure hard-cut colors only*) applies **exclusively to `Basic`**. `Pulse`, `Flow`, and `Flash` keep distinct visual personalities rather than being forced into identical rules or becoming four variants of the same blink.
- **Shared Musical & Safety Backbone:** All four effects must run on one consistent engine (`MusicalConductor`) for audio analysis, pulse state, silence handling, group synchronization, and local safety protection.
- **Guardrails:**
  - `Pulse`, `Flow`, and `Flash` must react cleanly and predictably to **`NO PULSE`** (never freezing static on vocals or blinking blindly).
  - `Flash` (rear camera LED) must be **explicitly synchronized across connected devices** (no out-of-phase/inverted torches).
  - Flash protection runs **locally on every device** regardless of remote config. **A 3 Hz frequency ceiling is a necessary design limit, NOT by itself full WCAG 2.3.1 / 2.3.2 compliance**—flashing area coverage (full-screen vs ≥25% of 10° visual field), luminance contrast (`ΔL >= 0.10`, darker `< 0.80`), and saturated red flash ratios must all be verified.
  - **Honest Previews:** Every Setup and Home preview must accurately demonstrate the actual effect the user selects.

### D5 — Real Music Corpus & Multi-Device Physical Testing — **APPROVED**
- **Real Audio Requirement:** Synthetic tracks alone cannot prove musical quality. Offline evaluation must test real songs across genres, loudness levels, rhythms, instrumental passages, and transitions.
- **Validation Ladder (`2 → 5 → 15` phones):** Physical multi-phone testing progresses sequentially from 2 to 5 to 15 devices.
- **Guardrail:** **15 devices is an engineering validation target—NOT an unconditional upfront marketing guarantee** for every phone model or public venue Wi-Fi network.
- **Mandatory Stage Telemetry:** Every test stage must record measurable results across:
  1. Audio detection accuracy
  2. Visual & audio-to-screen latency
  3. Inter-device synchronization spread/deviation
  4. Battery consumption (`%/hr` & thermal state)
  5. Connection & reconnection stability

### D6 — Controlled AI System Simplification — **APPROVED WITH CONSTRAINT**
- **Target Model:** Consolidate `.claude/` onto **7 governed roles** (`Product Lead`, `Brand & UI Designer`, `Mobile UX Specialist`, `Visual Experience Specialist`, `Technical Architect`, `QA Specialist`, `Business Strategist`) with:
  - One single source of truth for agent instructions
  - Clear ownership and boundaries per role
  - Unified change-review and approval rules
  - Zero conflicting hooks
  - Zero dead/confusing legacy systems
- **Guardrail (Audit-First, Reversible Cleanup):** Do **NOT** immediately delete old directories or configs. First inspect and map what is actively used vs. duplicated vs. obsolete, then clean up incrementally with full reversibility/archive backup.

---

## 2. Mandatory Execution Rule: Spec-Before-Code Governance

**No major implementation starts without an approved specification and measurable exit criteria.**

Every non-trivial change across Stages 2–6 must follow this 5-step sequence:
1. **Specify:** Define exact UI look, user behavior, edge cases, and objective acceptance criteria before touching code.
2. **Architecture Check:** Verify that the current architecture supports the spec (including an explicit **iOS non-regression check** per D2).
3. **Implement:** Build cleanly behind appropriate kill switches / dark-launch flags.
4. **Verify on Devices:** Test offline (`verify.py`, `make eval`) **and** on physical devices, logging measured outputs.
5. **Gate Check:** If tests fail or metrics miss acceptance criteria, the work is **NOT marked complete**—iterate or re-plan rather than moving forward.

### Standard Mini-Spec Template (Required Before Major Edits)
```markdown
- Feature / Change: <short title>
- Stage & Domain: <Stage N · Domain>
- User-Facing Behavior: <what the user sees and experiences, incl. empty/error/dark-mode/NO PULSE>
- Architecture & iOS Check: <shared contracts, wire compatibility, iOS impact>
- Acceptance Criteria: <objective numbers / states that define PASS>
- Verification Plan: <automated tests + physical device check>
```

---

## 3. Official 6-Stage Execution Sequence & Measurable Exit Gates

Work executes strictly **in stage order** (`Stage 1 → Stage 2 → Stage 3 → Stage 4 → Stage 5 → Stage 6`)—never as six uncoordinated parallel rewrites.

### Stage 1 — Product & Brand Identity Lock
- **Objective:** Establish a single official source of truth for Warm Signal brand tokens, typography, mark governance, product positioning, UX principles, and a safe audit map of the AI setup.
- **Core Scope:** Lock Brand v2 spec (`#EFE9D3`, `#161513`, `#0F7C85`, `#C4472F`, `#C06F1E`, `Geist`, `JetBrains Mono`, `Archivo Black` rules), define component & screen standards, lock Mini-Spec governance, and produce the read-only inventory of `.claude/` / `.agents/` / `.claude-flow/` / `.swarm/` usage before any deletion.
- **iOS Non-Regression Check:** Ensure token naming, font packaging, and mark assets work cleanly in both Android and Xcode asset pipelines.
- **Exit Criteria (Done = ALL pass):**
  - [ ] Official Warm Signal token table, typography scale, and mark guidelines locked in `docs/design-blueprint/` with zero conflicting color/font definitions.
  - [ ] Every active mobile screen and effect has an approved target behavior spec for Stages 2–3.
  - [ ] Complete `.claude/` usage/duplication audit map reviewed and approved by Founder prior to cleanup.

### Stage 2 — UI/UX Unification
- **Objective:** Make every mobile screen look, feel, and behave like one cohesive flagship product across all form factors and locales.
- **Core Scope:**
  - Unify `CrowdTokens` + true light/dark `ThemeData` (retire `AppColors`; fix dark splash flash, dark-mode QR contrast `#161513` on `#FBF7EC`, and Celebration button contrast).
  - Unify `JoinScaffold` → `CrowdSubpage` (consistent `arrow_back_rounded`, single `CrowdButton`, unified `r8`/`r12`/`r16` radii, press feedback + reduced-motion support).
  - Unify `VisualizerScreen` overlay visual language, fix `_sessionStartHeldForIntro` double-start, fix `edgeToEdge` restoration on alternate exits, replace `setLowRefreshRate()` with `DisplayMode.auto`, and fix `AppLifecycleState.inactive` teardown.
  - Fix all verified responsive layout breaks (`320 px` to `1024 px`, `2.0×` text scale, `420 px` split-screen, `_GuestPhaseOverlay` Exit visibility & scroll).
  - Complete the 15 missing translations across 6 locales; hide iOS-broken latency calibration on iOS; remove dead fonts (`Oswald`/`Roboto` 660 KB) & dead UI classes (`StartupScreen`, `GroupModeScreen`, etc.) via reversible PRs.
- **iOS Non-Regression Check:** Confirm all shared UI/navigation flows, `Platform.isIOS` guards, and asset bundles remain clean for Stage 6 Xcode builds.
- **Exit Criteria (Done = ALL pass):**
  - [ ] `flutter analyze --no-pub` = **0 issues**; full Flutter widget/unit suite green.
  - [ ] `device_compatibility_test.dart` passes 100% across `320 px`–`1024 px` viewports × light/dark × `2.0×` text scale with 0 overflows.
  - [ ] 9/9 ARB locale files have **0 missing active UI keys**.
  - [ ] Visual inspection on physical Android device confirms cohesive shell, dark mode parity, and 120 Hz preserved after Visualizer exit.

### Stage 3 — Music & Visual Effects Quality
- **Objective:** Elevate all 4 effects (`Basic`, `Pulse`, `Flow`, `Flash`) onto one musical & safety foundation with distinct personalities, honest previews, and real-music eval coverage.
- **Core Scope:**
  - Restore real-music WAVs and SHA-256 references in `corpus/real_*`; enable `se_audio_clock=1` and `show_fresh_analyzer=1`; fix `calm` & `startup` eval failures.
  - Extract shared `MusicalConductor` (`NoiseFloorGate`, `PulseState` [PULSE/NO PULSE], coupled beat/bar grid, `brt_env`) so `Pulse`, `Flow`, and `Flash` share `Basic`'s musical intelligence without forcing `Basic`'s R4 hard-cut look onto them.
  - Fix `Pulse` (`se_audio_clock` mismatch, NO PULSE breathing ring), `Flow` (balanced 1:1 `A↔B`, vibrant base over dark venues, preserve `fe_speed` on `reset()`, NO PULSE tide), `Flash` (synced torch bit in `syncTick`, OFF in NO PULSE instead of blind 1.5 s blink, Setup guard when torch unavailable/disabled).
  - Enforce local un-bypassable WCAG safety verification covering frequency (`<= 3 Hz`), full-screen flashing area coverage, luminance contrast (`ΔL`), and saturated red flash checks.
  - Fix Setup previews (`Basic` A|B visibility, remove `customColor3=#FFFFFF` leak, replace misleading `HomeEffectCarousel` silent-`flow` tap).
- **iOS Non-Regression Check:** Confirm shared `MusicalConductor`, `syncTick` torch bit, and `BinaryPacket` additions stay strictly backward-compatible and platform-agnostic for Swift parity.
- **Exit Criteria (Done = ALL pass):**
  - [ ] `make eval` evaluates **≥ 10 real music tracks + 65 synth tracks** with `deterministic: true`, **0 `calm` gate fails**, **0 `startup > 5 s` gate fails**, and total score **≥ 85 / 100** (or agreed baseline threshold).
  - [ ] Local WCAG safety unit tests prove `<= 3 Hz`, area/contrast bounds, and saturated-red limits cannot be bypassed remotely across all screen effects.
  - [ ] Every Setup & Home preview matches runtime visual behavior in manual device review.

### Stage 4 — Stability, Reliability & Critical Fixes
- **Objective:** Deliver rock-solid Solo, Join, Security/Consent, Store Compliance, and empirically measured Android multi-device sync.
- **Core Scope:**
  - **UX & Join Reliability:** Explicit Solo Mode (0 Nearby/BLE/Location prompts); manual 6-character code entry; Android App Links (`crowdapp.live/join/{CODE}`); working Force-Update store redirect; Just-In-Time permissions.
  - **P0 Privacy, Security & Config:** Fix `Analytics.setOptIn()` (`Posthog().optIn()/optOut()`); gate Supabase/BetaTelemetry strictly on opt-in; implement GDPR Art. 17 `delete_device_data` RPC; harden Supabase RLS (revoke `anon SELECT` on `events.pin`, `crash_reports`, `app_sessions`, scoped session writes, `show-logs` Storage caps); upgrade `cfg_write.sh` to append-only validated rows.
  - **Play Store Compliance & Observability:** Remove `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; enforce signed Release `.aab`; add Firebase Crashlytics/Sentry for native crashes/ANRs; add `group_session_id`, protected `sync_*`/`grid_swap` events, and monotonic intervals.
  - **Physical Validation Ladder (`2 → 5 → 15` phones):** Run `tools/sync_clicks.py` + field sessions at 2, 5, and up to 15 Android devices, logging all 5 mandatory metrics.
- **iOS Non-Regression Check:** Ensure App Link JSON (`assetlinks.json` / future `apple-app-site-association`), Supabase RPCs, and `group_session_id` schema are platform-neutral.
- **Exit Criteria (Done = ALL pass):**
  - [ ] 0 network telemetry packets sent when opted out; GDPR deletion clears server + local IDs.
  - [ ] Signed R8 Release `.aab` passes smoke test on physical phones with Crashlytics verified.
  - [ ] Recorded physical test log for **2 → 5 → 15 phones** documenting:
    - Detection quality & `dropped_beats_pct < 8%`
    - End-to-end audio-to-screen latency
    - Sync spread (target lab Wi-Fi/NAN **p95 ≤ 25 ms, max ≤ 45 ms** for validated tiers)
    - Battery drain (`%/hr`) & thermal peak (`< 2`)
    - Join success (`≥ 95%`) & reconnection recovery (`≤ 10 s`)

### Stage 5 — Web & Product Presentation
- **Objective:** Present Crowd externally as a credible commercial product and operate an honest, authenticated internal Control Center ready for closed beta & first real events.
- **Core Scope:**
  - Launch rebuilt `crowdapp.live` on Warm Signal tokens (real effect clips, `/join/{CODE}` fallback, live `/privacy` & `/terms`, `INSERT`-only waitlist RLS).
  - Remove all hardcoded fake Mesh fallbacks from `C:\Crowd\webapp` (`MeshClockTab`, `MeshGridTab`, `MeshNetworkTab`), add authentication protecting `/api/show-log/*`, and enable multi-phone `group_session_id` timeline inspection.
  - Complete Google Play **12+ tester / 14-day closed beta** and controlled real-event field trials; execute reversible `.claude/` cleanup to the 7 governed roles if not already finalized.
- **iOS Non-Regression Check:** Keep `crowdapp.live/join/{CODE}` ready for Universal Links (`apple-app-site-association`) and `webapp` platform filters ready for iOS telemetry.
- **Exit Criteria (Done = ALL pass):**
  - [ ] `crowdapp.live` live with valid `/privacy`, `/terms`, `/join/{CODE}`, and secured waitlist (`anon SELECT` fails).
  - [ ] `webapp` Vitest `100%` green with 0 fake fallback numbers and unauthenticated `/api/show-log/*` returning `401`.
  - [ ] 14-day closed Play test achieves **≥ 99.5% crash-free sessions** and real-event trial passes Stage 4 sync/audio targets.

### Stage 6 — iOS Parity & Expansion
- **Objective:** Bring iOS to full commercial parity with Android and expand into Layer 2 Organizer tools and larger venue scale.
- **Core Scope:**
  - Execute full iOS native parity sprint (`BlePlugin.swift`, `DeviceStatePlugin.swift`, `AudioReactivePlugin.swift` CoreAudio buffer chunking / RMS / v2 bank / lock-free `setConfig`, entitlements, iPad `Info.plist`, macOS CI `flutter build ios` + Swift tests).
  - Run Android↔iOS cross-platform acoustic click tests and TestFlight beta.
  - Roll out **Layer 2 Organizer Experience** (branded palettes, pre-show checks, monetization) and **P3 relay sync** when commercial demand crosses >30–100+ devices.
- **Exit Criteria (Done = ALL pass):**
  - [ ] iOS builds cleanly in CI with 0 `MissingPluginException`s; iOS RMS/BPM matches Android within `±2%`; Android↔iOS sync spread meets Stage 4 targets.
  - [ ] App Store Review & TestFlight guidelines passed without entitlement or iPad rejections.

---

## 4. Controlled AI System Cleanup Protocol (Per D6)

1. **Phase A (Stage 1 — Read-Only Audit):** Inventory every file in `.claude/`, `.agents/`, `.claude-flow/`, `.swarm/`, `ruvector.db`, and `webapp/.claude/` into `Active`, `Duplicated`, and `Obsolete`.
2. **Phase B (Founder Sign-Off):** Present the exact removal/archive list and the consolidated **7-role** agent definitions + single instruction file.
3. **Phase C (Reversible Execution):** Archive obsolete folders before removal, delete the conflicting `.agents/hooks.json`, update `health.py` to 0 failures, and verify full workflow continuity.
