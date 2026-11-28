# Stage 4 Mini-Spec Package — Privacy, Store Release, Stability & Multi-Device Proof

> **Status:** `APPROVED (2026-11-28) — Sequence MS-09 -> MS-10 -> MS-11 · Sentry (EU) Selected for MS-10`  
> **Gate Governance:** [`06-approved-decisions-and-gates.md`](../06-approved-decisions-and-gates.md) (`Specify -> Architecture & iOS Check -> Implement -> Verify -> Pass/Fail Gate`)

---

## 1. Already Shipped in Stage 2–3 (No Rework in Stage 4)

The items below from the original Stage 4 list are already live on `main` and must not be re-engineered:

- **Solo Mode + Manual 6-Char Code (`MS-03`):** Solo starts directly without Nearby/BLE/Location prompts; guests join via 6-character code cleanly.
- **Android App Links (`https://crowdapp.live/join/{CODE}`):** Verified `android:autoVerify="true"` `<intent-filter>` (`android/app/src/main/AndroidManifest.xml:97-105`), `flutter_deeplinking_enabled="true"`, and routing in `CrowdApp.didPushRouteInformation` (`lib/app/app.dart:282-327`, parsed by `parseCrowdJoinUri` in `lib/features/group_mode/join_code.dart:22-30`). Only server-side `assetlinks.json` verification remains on `crowdapp.live` (Stage 5).
- **Force-Update Dialog (`StartupCoordinator.showForceUpdateDialog`):** Uses `CrowdTokens` matte bottom sheet + store URL launcher (`lib/features/startup/startup_screen.dart:87-198`).
- **`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`:** Already absent from `android/app/src/main/AndroidManifest.xml:1-135`.

---

## 2. Hard Visual & Product Quality Standard (Zero AI Slop)

Any Stage 4 UI touch (GDPR deletion dialog, permission rationale sheet, fallback error widget) must adhere strictly to **Warm Signal** hardware restraint (`docs/design-blueprint/01-brand-identity-system.md` & `02-ui-ux-design-system.md`):

- **Allowed surfaces:** Matte `CrowdTokens` (`#EFE9D3` Warm Sand / `#161513` Warm Charcoal, `#0F7C85` Deep Teal, `#C4472F` Terracotta), flat 1 px `hairline` borders, `r8`/`r12`/`r16` radii, `Geist` + `JetBrains Mono` (`tabularFigures` for metrics/codes), single `CrowdButton` primary/secondary hierarchy.
- **Strictly banned:** Generic purple/fuchsia gradients, glassmorphism / backdrop blur cards, decorative glowing outlines, pill-wrapping every tag, raw red debug screens (`Colors.red.shade900`), and padded filler copy. Keep confirmations to one concrete sentence + two clear actions.

---

## 3. Stage 4 Execution Sequence

| Mini-Spec | Goal | Primary Targets | Order |
|---|---|---|---|
| [**MS-09**](ms-09-privacy-consent-gdpr-and-rls.md) | Enforce strict telemetry opt-in parity, real GDPR Art. 17 server+local erasure RPC, hardened Supabase RLS + `lookup_event_public`, and append-only `cfg_write.sh` | `analytics.dart`, `supabase_service.dart`, `home_pages.dart`, `supabase/`, `tools/cfg_write.sh` | **1st (P0)** |
| [**MS-10**](ms-10-play-store-release-crash-and-error-ux.md) | Fail loud on unsigned Play `.aab` releases, SDK-accurate Android 13+ JIT permissions, calm matte `CrowdErrorSurface`, and native crash/ANR capture | `build.gradle.kts`, `permissions_service.dart`, `main.dart`, crash SDK wiring | **2nd** |
| [**MS-11**](ms-11-group-observability-and-physical-ladder.md) | Add `group_session_id` correlation (`JOIN_ACK` + `app_sessions`), monotonic `SessionClock` telemetry + protected sync-event lane, and execute `2 -> 5 -> 15` Android validation | `session_event_logger.dart`, `group_repository.dart`, `supabase/`, device logs | **3rd** |

---

## 4. Approved Stage 4 Decisions (2026-11-28)

1. **Native Crash/ANR Provider (`MS-10`):** **Sentry (`sentry_flutter`, EU ingest)** — zero Firebase dependency, single Android NDK/ANR & iOS crash capture under strict opt-in parity.
2. **Sequence & Supabase Migration (`MS-09 -> MS-10 -> MS-11`):** Approved to start with **`MS-09`** and prepare `supabase/20261128_stage4_rls_and_gdpr.sql` for live Supabase application.
