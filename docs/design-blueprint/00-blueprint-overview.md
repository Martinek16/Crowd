# Crowd — Product & Design Blueprint Overview

> **North Star:** **CROWD — Turn every crowd into part of the show.**  
> **Blueprint Status:** **APPROVED BY FOUNDER (2026-11-26)** — see [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md) for locked decisions, guardrails, Spec-Before-Code governance, and stage exit gates.  
> **Baseline Audited:** `C:\Crowd\crowd` (`1.7.3+150`), `C:\Crowd\webapp`, `C:\Crowd\landing`, `assets/Crowd Brand Kit.html`, `assets/Crowd Brand Foundations.html`, and `assets/privacy_policy.html`.  
> **Companion Technical Audit:** [docs/product-audit/00-executive-summary.md](file:///c:/Crowd/crowd/docs/product-audit/00-executive-summary.md).

---

## 1. What We Are Actually Building: Three-Layer Platform

Crowd is not merely a utility that flashes one phone screen. It is a platform connecting **audiences, live music, and event organizers** using the smartphones already in every pocket. Structuring Crowd as three clean layers prevents short-term fixes from painting the product into a corner:

```mermaid
flowchart TD
    subgraph L1["Layer 1 — Audience Experience (Mobile App V1 Core)"]
        A1["Zero-Account Instant Entry"]
        A2["Solo Show & 3-Second Group Sync"]
        A3["4 Signature Musical Effects + Matte Palettes"]
    end

    subgraph L2["Layer 2 — Event Experience (Organizer Tools, Phase 2+)"]
        E1["Branded Event Palettes & Custom Visuals"]
        E2["Pre-Show Sync Check & Live Cue Control"]
        E3["Event Passes & Post-Event Highlights"]
    end

    subgraph L3["Layer 3 — Crowd Platform (Engine, Control Center & Web)"]
        P1["Shared MusicalConductor + DSP Eval Gate"]
        P2["Hybrid P2P Sync (UDP / NAN / BLE + Future Relay)"]
        P3["Versioned Remote Config + Hardened Supabase"]
        P4["Control Center (webapp) + crowdapp.live"]
    end

    L1 --> L3
    L2 --> L3
    L1 <-->|"Joined via Nearby / QR / Code / Link"| L2
```

- **Layer 1 (Audience Experience — Now):** The consumer-facing mobile app. Must feel effortless, tactile, and finished on first open: **Open → Connect → Enjoy**.
- **Layer 2 (Event Experience — Phase 2+):** Built cleanly after Layer 1 is rock-solid (do *not* revive the deleted `org_event` remnants or its 206 orphan ARB keys). Gives DJs, clubs, and event organizers branded control and unlocks B2B/prosumer monetization.
- **Layer 3 (Crowd Platform — Backbone):** Audio intelligence, group synchronization, versioned remote config, privacy-compliant telemetry, and the internal Control Center (`webapp`).

---

## 2. Quality Over Quantity: The 5 Flagship Capabilities

Rather than 30 half-finished features, Crowd V1 commits to **five extraordinary core capabilities**:

1. **One-Tap Live Show (Solo + Effortless Host):** Open the app, tap Start, and the phone reacts immediately to music—without forcing Nearby/Location permissions on solo users (`SetupScreen` currently forces `VisualizerRole.host` unconditionally).
2. **3-Second Group Sync (Every Join Path Works):** Nearby discovery, QR scan, manual 6-character code entry (restoring what died with `GroupModeScreen`), and `crowdapp.live/join/{CODE}` App/Universal Links.
3. **4 Distinct Flagship Effects on ONE Musical Engine:** `Basic` (Stadium Cut), `Pulse` (Club Ripple), `Flow` (Ambient Tide), and `Flash` (Crowd Strobe), paired with curated matte palettes—every effect sharing the same rhythm, silence/NO PULSE calm discipline, group sync, and WCAG safety floor.
4. **Invisible Adaptive Reliability:** Auto-calibrated audio thresholds, hardened radio HAL (`RadioCircuitBreaker`), honest battery/thermal management, dark/light theme parity, and clean adaptation from 320 px phones to foldables and tablets.
5. **Cohesive Brand, Website & Control Center:** One visual identity ("Warm Signal") uniting the mobile app, `crowdapp.live`, marketing assets, and an authenticated, honest Control Center (`webapp`) with zero fake fallback numbers.

---

## 3. Six Structural Product & Design Truths Discovered in Audit

*(Distilled from screen-by-screen, effect-by-effect, and brand inspection—not a 200-bug list.)*

1. **Five-Way Brand Fragmentation (Fact):**
   - `Crowd Brand Kit.html` & `Crowd Brand Foundations.html` specify **Deep Teal `#0F7C85` + Cream `#F2EDE3` + `Archivo Black` / `Geist` / `JetBrains Mono`** and explicitly say *"no symbol"* (wordmark only).
   - The Mobile App (`crowd_tokens.dart`) uses **Warm Sand `#EFE9D3` + Terracotta `#C4472F` + Sage `#4C875A` + Amber `#C06F1E` + `Geist` only**, while pairing a geometric `crowd_mark` symbol on splash/QR/About.
   - `C:\Crowd\landing/` uses **Neon Cyan `#00E4C4` + `#0A0A0A` black + `Barlow`** (with `Surf & Turf` leftover comments in `script.js`).
   - `C:\Crowd\webapp/` uses generic dark neutral Tailwind (`#0C0C0C` + emerald/sky/amber).
   - `assets/privacy_policy.html` uses `#1FA2AD` cyan, `#F7F4EE` beige, and falsely states *"works in solo mode"* and *"diagnostics disabled by default"*.
2. **Split UI Shells & Incomplete Dark Mode (Fact):**
   - Host subpages use `CrowdSubpage`, while join flows use a completely different `JoinScaffold` (with duplicate room header on `EventInfoScreen`), and `QRScannerScreen` uses a mismatched iOS back chevron (`arrow_back_ios_new_rounded`) and hardcoded light-mode colors.
   - `VisualizerScreen` mixes **three visual languages** (`CrowdTokens` in `VisualizerIntroOverlay`, legacy `AppColors` in `_SignalMeter`, and raw `#060606`/`Colors.white*`/Material colors everywhere else).
   - `CrowdApp` keeps `ThemeData.light` pinned even in dark mode; splash flashes bright cream `#EFE9D3`; Invite QR inverts to cream-on-charcoal (risking camera scan failures); Celebration gold button drops text contrast to ~1.9:1; `Oswald-VF.ttf` and `Roboto-VF.ttf` bundle **660 KB of dead fonts**.
3. **Massive Quality Chasm Across the 4 Effects (Fact):**
   - Only `Basic` (`SwapEffect`, 3,630 L) uses the modern DSP stack (`BarCadence`, `HeardGate`, `PulseState`, `brt_env`, `FlashLimiter`, group `GridDescriptor`).
   - `Pulse`, `Flow`, and `Flash` run on older, disconnected paths: hardcoded `rms < 0.005`, no `NO PULSE` calm behavior, no `brt_env`, no `FlashLimiter`, unsynced group `Flash` (torches can blink inverted), `Pulse` breaks when `se_audio_clock=1` (`DateTime.now()` vs audio timestamp), and `Flow` suffers an identity crisis (comment promises calm solid bar tide; code paints 3 beat-pulsing 2:1 `A/B/A` ribbons over black).
4. **Misleading Previews & Phantom White Leak (Fact):**
   - `HomeEffectCarousel` shows 3 unlabelled club photos and **silently switches the user's effect to `EffectStyle.flow` on tap** (`home_tiles.dart:587`) with zero feedback.
   - Setup's `Basic` card freezes `BasicCutPainter` at `t=0.0`, displaying a single flat rectangle of `c1` (hiding `c2` completely).
   - Custom palette saves a phantom `customColor3 = #FFFFFF` (`setup_screen.dart:714`) with no UI to edit/clear it—causing `heroLitColor()` to turn the Home hero pure white on every Custom palette and inflating auto-brightness averages.
5. **High-Friction First Launch & Broken Responsive Edge Cases (Fact):**
   - Users face 4–5 stacked gates before their first show, Solo mode is unreachable, manual 6-char code entry died with `GroupModeScreen`, Force-Update pops without opening a store link, and 6 of 9 locales miss 15 keys (6 active in live UI).
   - At `1.6×` text scale or `420 px` split-screen, `HomeScreen` wordmark and `SetupScreen` effect labels overflow/clip, `_BatteryOptimizationSheet` clips `"Skip for now"` in a 1:2 row, and `AudioPage` overlaps `_statusLine` on scroll.
6. **P0 Security, Consent & Store Gates Must Sequence Into Launch (Fact):**
   - GDPR opt-out bypass (`Posthog` + `Supabase` + `BetaTelemetry` 100%), public `waitlist`/`events.pin`/`crash_reports` RLS, Play-restricted `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, missing native Crashlytics, disabled `fl_enabled=0`, and iOS Swift compile/crash bugs (documented in [docs/product-audit/](file:///c:/Crowd/crowd/docs/product-audit/00-executive-summary.md)).

---

## 4. Blueprint Document Index

1. [01-brand-identity-system.md](file:///c:/Crowd/crowd/docs/design-blueprint/01-brand-identity-system.md) — **Brand Identity System v2 ("Warm Signal"):** Unifying Brand Kit Teal + Mobile Warm Sand/Terracotta/Amber, 3-font typography, Wordmark vs Symbol governance, voice, and photography.
2. [02-ui-ux-design-system.md](file:///c:/Crowd/crowd/docs/design-blueprint/02-ui-ux-design-system.md) — **UI/UX Design System:** Screen-by-screen inventory, unified `CrowdSubpage` & `ThemeData`, button/radius/motion rules, streamlined "Open → Connect → Enjoy" flows, and multi-device breakpoints.
3. [03-visual-effects-blueprint.md](file:///c:/Crowd/crowd/docs/design-blueprint/03-visual-effects-blueprint.md) — **Visual Effects & Musicality Blueprint:** Deep critique of `Basic`/`Pulse`/`Flow`/`Flash` + palettes + previews, shared `MusicalConductor` architecture, WCAG floor, and `SPEC.md` alignment.
4. [04-web-and-platform-ecosystem.md](file:///c:/Crowd/crowd/docs/design-blueprint/04-web-and-platform-ecosystem.md) — **Web & Platform Ecosystem:** `crowdapp.live` website redesign, authenticated honest Control Center (`webapp`), and Phase 2+ Organizer Layer 2.
5. [05-execution-model-and-roadmap.md](file:///c:/Crowd/crowd/docs/design-blueprint/05-execution-model-and-roadmap.md) — **Execution Model & 6-Stage Roadmap:** 6 permanent product domains, 7 governed AI agent roles, and the integrated 6-stage execution plan.
6. [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md) — **Approved Decisions & Stage Exit Gates (LOCKED):** Official founder decisions D1–D6, guardrails, Spec-Before-Code rule, and measurable exit gates for Stages 1–6.
