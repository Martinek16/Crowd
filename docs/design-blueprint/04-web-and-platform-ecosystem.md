# 04 — Web & Platform Ecosystem Blueprint

Crowd's digital ecosystem spans three web/platform surfaces that currently look and behave like separate projects. Under this Blueprint, all three share the **Warm Signal** visual tokens and **Crowd Platform** data contracts:

```mermaid
flowchart LR
    APP["Mobile App\n(Audience + Host)"] -->|"telemetry & show_logs\n(consent-gated)"| SUP["Hardened Supabase Platform\n(RLS + Append-Only dsp_config + Storage)"]
    WEB["1. Public Website\ncrowdapp.live\n(Brand + Effects + Waitlist + /join Fallback)"] -->|"Waitlist INSERT only\n(no public SELECT)"| SUP
    CC["2. Internal Control Center\nC:\\Crowd\\webapp\n(Authenticated QA & Diagnostics)"] <-->|"Server RPCs + Signed ShowLogs\n+ Versioned Config"| SUP
    ORG["3. Organizer Portal\n(Phase 2+ Layer 2)\nBranded Presets, Event Passes & Highlights"] <--> SUP
```

---

## 1. Public Website (`crowdapp.live` — Replacing `C:\Crowd\landing\`)

### Current State (Fact)
- Static HTML/CSS/JS using `#00E4C4` neon cyan, `#0A0A0A` black, and `Barlow` fonts (`landing/index.html`), `Surf & Turf` leftover comments in `script.js`, unverified live `/privacy` & `/terms`, and an **unsafe `waitlist` RLS policy** (`landing/supabase-setup.sql`) allowing `anon SELECT` on all subscriber emails.

### Target Website Architecture
- **Visual Identity:** Built on **Warm Signal** (`#161513` dark hero / `#EFE9D3` warm sand sections, `#0F7C85` Deep Teal + `#C4472F` Terracotta CTAs, `Archivo Black` / `Geist` / `JetBrains Mono`, subtle 1× Aurora backdrop). Zero leftover template code.
- **5 Clean Pages / Routes:**
  1. **`/` (Product Showcase):** Real low-light crowd hero + *"Turn every crowd into part of the show."* + 3-step explanation (*Open → Connect → Light the Room*) + short real video previews of the **4 Flagship Effects** (`Basic`, `Pulse`, `Flow`, `Flash`) + Google Play (and later App Store) badges.
  2. **`/organizers` (Early Access & Waitlist):** Positioned honestly for parties, DJs, clubs, and live events; waitlist form backed by `INSERT`-only RLS (returning only aggregate count via RPC, **never** `SELECT` on emails).
  3. **`/join/[code]` (Web Fallback for Shared Invite Links):** Opens the native app directly via Android App Links / iOS Universal Links; if the app is not installed, displays the 6-character code in `JetBrains Mono` with one-tap Play Store download.
  4. **`/privacy` & `/terms` (Live Legal Compliance):** Accurate, human-readable policies matching the real app (updating `assets/privacy_policy.html` where it falsely claims solo mode works without mic and telemetry is off by default).

---

## 2. Internal Control Center (`C:\Crowd\webapp`)

### Current Strength to Preserve
`webapp` already proves the right architectural principle: **deterministic analysis first, zero per-session AI burn** (`PlainDiagnosisBanner`, `plainDiagnostics.ts`, `ShowLogPanel`, `fleetReport.ts`, `132/132` Vitest tests).

### Required Cleanup Before Any Non-Local Use
1. **Eliminate Fake Fallback Data Immediately:** Delete hardcoded sample numbers and static `stabilityCohorts` in `MeshClockTab.tsx:133-150`, `MeshGridTab.tsx:110-150`, and `MeshNetworkTab.tsx:107-150`. Render honest `"No telemetry recorded for this cohort"` states instead.
2. **Add Authentication & Server-Side Queries:** Protect `/api/show-log/[sessionId]` (`SUPABASE_SERVICE_ROLE_KEY`) and all dashboard routes behind Supabase Auth (admin allowlist). Move browser `anon` `limit(1000)` full-`events` queries to authenticated server RPCs.
3. **Visual & Code Consolidation:**
   - Replace the generic `webapp/CLAUDE.md` Ruflo template with real Crowd Control Center docs.
   - Align Control Center theme subtly with Warm Charcoal (`#161513`) + Deep Teal (`#0F7C85`) + unified semantic status tokens (`OK` / `Warn` / `Error`).
   - Split oversized monoliths (`analysis/page.tsx` 335 KB, `sessions/[id]/page.tsx` 108 KB) gradually and decouple local-FS marketing routes (`/api/params`, `/api/manifest`, `/api/social-stats`) so `webapp` can deploy cleanly to Vercel/cloud.
4. **Upgrade 5-Stage Session Reconstruction:** Once mobile emits `group_session_id`, monotonic `ms`, and protected `grid_swap`/`sync_sum` events, add a unified **Multi-Device Group Timeline** comparing Host Intent → Host TX → Client RX → Client Processed → Client Rendered side-by-side—with an **optional** AI Investigation trigger only for deterministically flagged anomaly IDs.

---

## 3. Future Organizer Platform — Layer 2 (`Event Experience`, Phase 2+)

*Do not build Layer 2 until Layer 1 (Mobile V1) and Stage 5 stabilization are proven in live events.*

When unlocked in Phase 2+, Layer 2 provides **Event Experience** capabilities cleanly without cluttering the consumer audience app:
- **Organizer Studio (Web / Host Pro Mode):** Create named events, lock custom branded color palettes, test room Wi-Fi/sync readiness before doors open, and manage paid Event Passes / subscriptions.
- **Live Show Controls:** Optional organizer cue overrides (force palette switch, drop accent, calm hold between sets) synced to connected audience phones.
- **Post-Event Summary:** Automated anonymous attendance peak, sync health score, and shareable highlight stats—driving organic organizer retention.
