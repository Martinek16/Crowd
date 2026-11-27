# 10 — Commercial Readiness & Startup Strategy

## 1. Product Positioning & First Realistic Beachhead

- **Core Value Proposition:** Zero-hardware, zero-internet, real-time music-synchronized smartphone light shows—solving the cost and logistics barrier of DMX LED wristbands for smaller live experiences.
- **Why Crowd vs. Alternatives:**
  - *Vs. LED wristbands (PixMob/Xylobands):* Zero hardware rental/distribution/waste, instant setup—only viable for organizers who cannot afford €3–10+/attendee hardware.
  - *Vs. Generic flashlight/screen strobe apps:* Crowd adds multi-phone synchronization without internet plus an automatic musical-cadence engine (no manual tap-tempo needed).
- **Recommended First Market Segment (Beachhead):**
  - **DO NOT target 500+ festivals or arenas initially**—current single-phone star UDP/SoftAP/NAN networking cannot reliably support >20–30 devices, and public venue Wi-Fi often enforces client isolation.
  - **First viable beachhead:** **Small-to-medium organizers & performers (5–25 phones):** house parties, university/student events, local DJ sets, small clubs/bars, weddings, and indie band gigs where attendees are near a host phone or shared local Wi-Fi/hotspot.
- **Minimum Commercially Viable Product (MCVP — Android-first):**
  1. Reliable solo mode + 2–20 device Android group host/join (Nearby + QR + manual 6-char code + deep link).
  2. Real-music verified DSP (`make eval` passing on restored real tracks, `fl_enabled=1` WCAG floor locked ON, `se_audio_clock=1`).
  3. GDPR-compliant opt-in/opt-out, hardened Supabase RLS, Play Store compliance (remove `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, add native Crashlytics, `.aab` signing).

---

## 2. Business Model Evaluation (Assumptions Stated Explicitly)

*Assumption: Participant download must remain 100% free and frictionless (zero account, zero paywall) to avoid killing adoption at an event.*

| Model | Free vs. Paid Split | Pros for Crowd | Risks / Prerequisites | Verdict |
|---|---|---|---|---|
| **Freemium Host + Paid Organizer Tier** | Free: Solo + small groups (e.g. up to 5–10 phones). Paid: Larger rooms, custom palettes/branding, priority sync/event codes. | Zero friction for viral party use; natural upgrade trigger when an organizer runs a real event. | Requires reliable >10-phone sync and lightweight organizer account/entitlement check (Play Billing / Stripe). | **Recommended V1.1 wedge** after free reliability is proven |
| **Per-Event / Event Pass** | Free participant app; organizer pays per event (e.g., 24-hour unlock for higher capacity/branded show). | Matches seasonal/occasional DJ & party-organizer spend; easy to understand. | Needs robust offline/pre-cached entitlement verification (venues often have weak cell service). | **Strong fit for small events** |
| **Monthly SaaS / Venue License** | Recurring fee for clubs, DJs, event agencies (custom presets, multi-host, analytics). | Predictable recurring revenue. | High expectation of SLA, iOS+Android parity, and 50–100+ phone scale. | **Phase 2 / P3** (only after scale & iOS parity exist) |

*Note: No revenue projections are invented here because conversion rates, venue Wi-Fi success rates, and paid willingness-to-pay have zero empirical validation yet.*

---

## 3. Operational Infrastructure: Launch Now vs. Scale Later

| Infrastructure | Required for Initial Release (V1.0) | Scale Later (V2+) |
|---|---|---|
| **Backend & DB** | Hardened Supabase Prod (fixed RLS, storage size caps, automated backups / Point-in-Time Recovery on Supabase Pro ~\$25/mo once users grow, retention TTLs). | Read replicas, partitioned telemetry tables, multi-region edge caching. |
| **Crash & Health Monitoring** | **Firebase Crashlytics or Sentry** for native Kotlin/Swift crashes + ANRs (currently missing!), alongside `app_health`. | Real-time alerting (PagerDuty/Slack/Telegram webhooks) on crash/jank spikes. |
| **Remote Config** | Append-only/versioned `dsp_config` with key/range validation, audit trail, single-key rollback, and **un-overrideable local WCAG safety floor**. | Staged % rollouts (`1% → 10% → 100%`) gated by automated health metrics. |
| **Web Observability** | Authenticated Next.js deployment (Supabase Auth / Basic Auth / Vercel Access) for internal QA, fake Mesh fallbacks removed. | Automated daily anomaly digest + replay regression generator. |
| **Legal, Support & Hosting** | Live `crowdapp.live/privacy`, `/terms`, GDPR Art. 17 self-service deletion endpoint, support email (`info@crowdapp.live`) + Play Store listing assets. | Automated support triage & organizer portal. |
| **CI/CD & Updates** | GitHub Actions running `flutter analyze` + `test` + **signed `.aab` build validation** + working Force-Update store redirect. | Automated Firebase Test Lab matrix + Fastlane Play/TestFlight upload. |

---

## 4. Remote Config Governance Audit & Target Design

- **Current flaw:** `tools/cfg_write.sh set` mutates live `dsp_config` row 10 **in place** without schema validation, audit log (`updated_by`, `reason`), or single-key rollback. `dsp_config_v2.dart` assumes rollback = deactivating the row, which drops all ~187+ keys back to raw Dart defaults. Worse, `fl_enabled=0` in `1.7.3.json` proved remote config can silently disable safety-critical WCAG flash protection!
- **Target requirements:**
  1. **Append-only versioned rows** (or mandatory `dsp_config_history` audit table) enabling instant rollback to exact prior version `N-1`.
  2. **Pre-write validator** in `cfg_write.sh` rejecting unknown keys, out-of-range numbers (matching `DspParams`), and conflicting flags (`detectConfigConflicts` rules).
  3. **Hard local safety invariants:** WCAG `FlashLimiter` (`<= 3 flashes/s`) and emergency bounds must remain enforced locally regardless of remote config.

---

## 5. App Store & Google Play Readiness Checklist

### Google Play (Android-First Target)
- [ ] **Remove `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`** (`AndroidManifest.xml:42`) or expect Play Store policy rejection.
- [ ] **Fix GDPR / Data Safety blockers:** Gate Supabase & PostHog strictly on user opt-in; implement automated `device_id` deletion; add `POST_NOTIFICATIONS` + `camera required="false"` + `BLUETOOTH* maxSdkVersion="30"`.
- [ ] **Signing & Packaging:** Fail Release Gradle builds if `key.properties` is missing (remove silent debug fallback); build `.aab` (`flutter build appbundle`); remove hardcoded Windows `org.gradle.java.home` for CI portability.
- [ ] **Closed Test Mandate:** Personal Play Console accounts require **12+ opted-in testers continuously for 14 consecutive days** before production access (`NACRT_LANSIRANJE.md`).
- [ ] **Store Compliance Assets:** Complete Data Safety form matching actual telemetry, record `FOREGROUND_SERVICE_MICROPHONE` declaration video, verify live `crowdapp.live/privacy` & `/terms`.

### Apple App Store (Currently Blocked — P0/P2 depending on Android-first decision)
- [ ] Fix Swift syntax error in `ios/Runner/BlePlugin.swift:114`.
- [ ] Fix `DeviceStatePlugin.swift` `MissingPluginException` crash spam + `AudioReactivePlugin.swift` CoreAudio tap drop / `setConfig` restart / RMS scaling.
- [ ] Fix iPad `TARGETED_DEVICE_FAMILY="1,2"` orientation/fullscreen violation in `Info.plist`, add `multicast` & `HotspotConfiguration` entitlements, justify or drop background BLE modes, remove unused `image_picker`.

---

## 6. Commercial Readiness Assessment (By Area — No Arbitrary Aggregate %)

| Area | Readiness Rating | Evidence & Rationale |
|---|---|---|
| **Technical Functionality** | **Early Beta (Android) / Unusable (iOS)** | Core Android solo audio & P2P code compiles and passes 2,557 unit tests, **but** Solo mode & manual code join are broken in UI, `eval/score.json` fails 51/65 synth tracks, and iOS has compile + runtime bugs. |
| **Reliability** | **Unproven at Event Scale** | Radio HAL hardening (Issue 70/72) is strong on paper, **but** 0 multi-phone hardware click tests are recorded, wall-clock jitter (`se_audio_clock=0`) is still live, and DSP config has oscillated repeatedly. |
| **Testing** | **Strong Unit / Weak E2E & Real-Audio** | 2,557 Flutter + 132 Vitest tests are an asset, **but** 0/13 real music tracks score in eval, 0 iOS tests, 0 >2-phone tests, and fake Mesh fallbacks exist in webapp. |
| **User Experience** | **Polished Visuals / Broken Edges** | Tactile theme + Issue 73 foldable/tablet support are polished, **but** 4–5 startup modals, hidden Solo mode, broken 6-char code join, no-op Force-Update, and 6-locale missing strings block public users. |
| **Infrastructure** | **Prototype Grade** | Supabase schema + outbox + webapp exist, **but** webapp runs unauthenticated on localhost only, `dsp_config` mutates in place, and no native crash/ANR service exists. |
| **Security & Privacy** | **Not Ready (P0 Blockers)** | Raw audio privacy is strong (`audioTraceOff`), **but** consent opt-out is bypassed in Supabase/PostHog, `waitlist` emails & `events.pin` & `crash_reports` are `anon`-readable, and `anon` can overwrite others' sessions. |
| **Operational Maintenance** | **Manual / High Bus-Factor** | Heavy reliance on founder's Windows machine (`gradle.properties`, `.mcp.json`, local `eval`, local `webapp`), stale docs, and ~100 MB workspace clutter. |
| **Business Model** | **Defined Concept / Unvalidated** | `org_event` was deleted; no billing, paywall, or customer validation exists yet (appropriate while stabilizing core free utility first). |
| **Launch Preparation** | **Not Ready** | Play Store policy blockers (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, Data Safety mismatch), missing native crash reporting, and unrun 14-day closed test remain ahead. |
