# Crowd — Executive Summary (Product Audit & Startup Readiness)

> **Audit scope:** Read-only ecosystem discovery and technical/product audit across `C:\Crowd\crowd`, `C:\Crowd\webapp`, `C:\Crowd\landing`, `C:\Crowd\marketing`, `C:\Crowd\data`, `supabase/`, and `.claude/`.  
> **Codebase baseline:** `1.7.3+150` (`pubspec.yaml`), Git HEAD `f250cf1` (`main`, 496 commits in `crowd`; 13 commits in `webapp`), plus uncommitted local work for Issues 72 & 73.  
> **Verification boundary:** Live Supabase database introspection via MCP returned `Unauthorized` (`SUPABASE_ACCESS_TOKEN` unset), so backend schema/RLS findings are verified from `supabase/*.sql` migrations and client/webapp code. iOS Swift code cannot be compiled on this Windows host, and live `crowdapp.live` HTTP endpoints were not fetched. All such items are explicitly labeled **Unverified**.

---

## 1. What Crowd Currently Is

**Fact:** After roughly one year of development (March–November 2026, 496 commits), Crowd is an **advanced Android-focused prototype** of an audio-reactive synchronized concert light-show mobile app paired with a **surprisingly capable internal web diagnostics suite** (`C:\Crowd\webapp`).

The ecosystem consists of:
1. **Mobile App (`C:\Crowd\crowd`)**: Flutter/Dart application (`194` Dart files in `lib/`) with native Kotlin (`AudioReactivePlugin.kt`, `WifiAwarePlugin.kt`, `BlePlugin.kt`, `AudioCaptureService.kt`) and Swift (`AudioReactivePlugin.swift`, `WifiAwareStub.swift`, `BlePlugin.swift`, `DeviceStatePlugin.swift`) plugins.
2. **Offline DSP Evaluation & Device Harness (`tools/eval/`, `tools/jvm-harness/`, `tools/device/`)**: Runs the exact Android Kotlin DSP code on JVM + Dart `AudioAnalyzer` + `SwapEffect` against a beat/segment corpus and acoustic phone-click measurements.
3. **Internal Observability Webapp (`C:\Crowd\webapp`)**: Next.js 15 / React 19 / Recharts dashboard reading Supabase telemetry (`app_sessions`, `beta_dsp_log`, `beta_beat_events`, `show_logs` gzipped frame logs) with strong **deterministic** diagnostics (`PlainDiagnosisBanner`, `ShowLogPanel`, `fleetReport`).
4. **Backend (`supabase/`)**: 18 tables, 1 storage bucket (`show-logs`), 4 views, 10 RPCs/functions across 144 SQL files, plus PostHog EU analytics.
5. **Marketing & Landing (`C:\Crowd\landing`, `C:\Crowd\marketing`)**: Static waitlist site (`crowdapp.live`) and brand/video content instructions.

---

## 2. What Has Already Been Built & What Actually Works

| Domain | Verified Working (Facts) | Verification Evidence |
|---|---|---|
| **Codebase & Static Hygiene** | Clean Dart static analysis and large automated test coverage across pure-Dart DSP, protocol, telemetry, and responsive UI. | `flutter analyze --no-pub`: **0 issues** (205.8 s). Flutter tests: **2,557 passed, 2 skipped, 0 failed**. Webapp Vitest: **132/132 passed** (21 files). |
| **Android Audio Capture & DSP Core** | 48/44.1 kHz `AudioRecord` (`UNPROCESSED`→`CAMCORDER`→`MIC`), 10.67 ms FFT + whitening + SuperFlux OSF + 71-band v2 resonator bank + PLL + timestamp latency compensation, compiled identically on JVM for offline eval. | Verified in `AudioReactivePlugin.kt` (2,567 L) and `tools/jvm-harness/`. |
| **Privacy of Raw Audio** | **Raw microphone audio is never uploaded or stored in release builds.** `AudioTrace.kt` is restricted to `debug`/`profile` sourceSets; `release` compiles a no-op `audioTraceOff` stub. | Verified in `android/app/build.gradle.kts:48-52` and `src/audioTraceOff/`. |
| **Android Radio HAL Hardening** | Blocking `WifiManager`, `WifiAwareManager`, and `BlePlugin` calls are offloaded onto dedicated `HandlerThread`s with timeouts and `RadioCircuitBreaker` (`wifi_lock`, `nan`, `ble`) protection. | Verified in `MainActivity.kt`, `WifiAwarePlugin.kt`, `BlePlugin.kt`, `app_health_diagnostics.dart` (11 tests pass). |
| **Responsive UI & Foldables (Issue 73)** | Content width caps (`440`/`520`/`480` px), cutout-safe padding, 1.6× text-scaler clamp, tested across 12 viewport sizes and 1.0×–3.0× text scales. | Verified in `test/common/device_compatibility_test.dart` (641 L) passing in test run. |
| **Deterministic Web Diagnostics** | `PlainDiagnosisBanner` (5 traffic-light checks + decision breakdown), `ShowLogPanel` (millisecond swap-gap timeline & anomalies), `fleetReport`, and `versionCompareAggregate` compute deterministic diagnostics without LLM calls. | Verified in `C:\Crowd\webapp` code + 132 passing Vitest tests. |

---

## 3. What Remains Incomplete, Broken, or Unusable

1. **P0 — Legal, Privacy & Consent Bypass:**
   - `Analytics.setOptIn(bool)` flips a Dart boolean and **never calls `Posthog().optIn()` / `Posthog().optOut()`**.
   - `SupabaseService` (`app_sessions`, `crash_reports`, `join_attempts`, `show_logs`) and `BetaTelemetryService` (default `_samplePct = 100`) upload persistent `device_id` + device metadata + telemetry **even when the user declines opt-in**.
   - No automated GDPR Art. 17 server-side deletion exists (Settings → "Delete my data" only opens the manual Feedback form) and no table retention TTLs exist.
2. **P0 — Backend & Waitlist Security Exposure:**
   - `anon` role (compiled into every APK) has `INSERT`/`UPDATE` with `USING (true)` on session/telemetry tables (any client can overwrite another user's session), `SELECT` on `events.pin` (plaintext), `crash_reports`, `app_sessions`, and `org_*`, and unbounded `INSERT` to `show-logs` storage.
   - `landing/supabase-setup.sql` grants `anon` `SELECT` on the `waitlist` table (`USING (true)`), exposing subscriber emails.
   - `webapp` `/api/show-log/[sessionId]` uses `SUPABASE_SERVICE_ROLE_KEY` with **zero authentication or middleware**.
3. **P0 — Google Play & App Store Release Blockers:**
   - Android declares `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (Play Store restricted permission, high rejection risk).
   - **iOS is currently unshippable:** `ios/Runner/BlePlugin.swift:114` has a syntax error (premature closing brace); `DeviceStatePlugin.swift` omits `muteForVisualizer`/`unmuteForVisualizer` and throws unhandled `MissingPluginException` crash spam on every iOS show; `AudioReactivePlugin.swift` truncates CoreAudio taps >512 samples (up to 89% audio loss), applies `rms * 2.5` (+8 dB shift), runs v1 bank with wall-clock `frameMs` (5.7% tempo bias), and restarts `AVAudioEngine` mid-show on `setConfig`; `Info.plist` claims iPad support (`TARGETED_DEVICE_FAMILY="1,2"`) without iPad orientations or `UIRequiresFullScreen`; `Runner.entitlements` omits `multicast` and `HotspotConfiguration`.
   - WCAG `FlashLimiter` (`fl_enabled`) is set to `0` (OFF) in `tools/eval/config/1.7.3.json` and only guards `SwapEffect`.
4. **P1 — Core UX & Lifecycle Bugs:**
   - **Solo mode is hidden/removed:** `SetupScreen` unconditionally calls `_startHosting()`, forcing every user into `VisualizerRole.host`.
   - **Manual 6-character code join is broken:** `GroupModeScreen` (the only screen with the code entry field) is unreachable dead code, and no OS Deep/Universal Links exist for `https://crowdapp.live/join/{CODE}`.
   - **No-op Force-Update dialog:** Tapping "I updated, continue" simply pops the dialog without opening the store and skips Home onboarding/discovery initialization.
   - **Visualizer bugs:** First-run `_sessionStartHeldForIntro` is checked before being set (starts audio + host announcements twice); alternate exit buttons pop without restoring `SystemUiMode.edgeToEdge`; `dispose()` forces `FlutterDisplayMode.setLowRefreshRate()` permanently throttling the app after the first show; `AppLifecycleState.inactive` tears down active shows on dialogs/notification shade.
   - **L10n gaps:** 6 of 9 locales (`de`, `es`, `fr`, `id`, `it`, `pt`) miss 15 keys including 6 live UI strings (`eventErrNanWifiOff`, `eventErrHotspotUnavailable`, `paletteCustom`, etc.).
5. **P1 — Audio/Eval Blind Spots & Unverified Group Scale:**
   - `eval/score.json` scores **67.42 / 100** (**14 PASS / 51 FAIL** across 65 synth tracks; 39 calm gate failures, 36 startup >5s failures, median startup **5.81 s**), and **0 of 13 real music tracks score** (8 missing `audio.wav`, 5 `audio_sha256` mismatches).
   - Live phones still run `SwapEffect` on wall-clock time (`se_audio_clock` absent/OFF) and reuse `AudioAnalyzer` across shows (`show_fresh_analyzer` absent/OFF), diverging from offline eval.
   - **Zero empirical multi-phone hardware measurements exist:** `work/issue-24.md` M1 2-phone acoustic click test is unrun, `nan_data_path_enabled` and `ts2_enabled` are OFF, and no >2-phone load test exists. Current single-phone star architecture cannot sustain 100–500+ devices.
6. **P1 — Fake Fallback Metrics in Webapp:**
   - `MeshClockTab.tsx`, `MeshGridTab.tsx`, and `MeshNetworkTab.tsx` silently fall back to **hardcoded fake numbers and histograms** (e.g., `3.2 ms` skew, `stabilityCohorts` `[72.5%, 21.0%, 5.2%, 1.3%]`) when telemetry fields are absent—risking false engineering confidence.

---

## 4. Why the Project Keeps Entering "Fix → Break → Fix" Cycles

**Root Cause Synthesis (Fact + Structural Diagnosis):**
1. **Stacked Competing Authorities in Audio & Visuals:** `AudioAnalyzer.analyze()` runs **8–12 sequential tempo overwrites** while native PLL phase runs at the *bank* tempo instead of the published tempo (`beat_f_raw` median is only **0.228**). Downstream, `SwapEffect` (5,003 lines) mediates **6 stride mechanisms** and **7 pulse/calm gates** via a first-match priority gauntlet. Fixing one edge case shifts frame ownership and breaks another (evidenced by repeated `1.7.0+130 → +137 → +140 → +143` baseline restores and `Issue 65 ↔ Issue 66` flips).
2. **Broken Real-World Eval Loop:** With 0/13 real music tracks scoring in `make eval`, `se_audio_clock=0`, and `show_fresh_analyzer=0` live, offline green runs do not predict field behavior.
3. **Unversioned In-Place Fleet Config Mutations:** `tools/cfg_write.sh set` mutates live `dsp_config` row 10 in place without validation, audit trail, or per-change rollback—allowing config tweaks to break dozens of corpus tracks overnight (Issue 65).
4. **Incomplete Observability:** Missing `group_session_id`, wall-clock timestamp drift, and missing per-swap rx/tx/render timestamps prevent pinpointing multi-phone failures deterministically.

---

## 5. Commercial Readiness Verdict & Top Risks

- **Commercial Verdict:** Crowd is **NOT ready for public Google Play or App Store launch today** due to P0 privacy/consent violations, Supabase/waitlist security exposures, Google Play restricted battery permission, iOS compile/crash defects, and unverified group sync on real hardware. **However, no rewrite is required.** The Android audio core, radio HAL hardening, responsive UI, and deterministic webapp give a strong foundation for a **focused Android-first closed beta (2–20 devices on Wi-Fi/NAN)** once P0 blockers are resolved.
- **Top 5 Risks:**
  1. **GDPR / Store Rejection Risk** from unconditional telemetry upload despite opt-out + `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
  2. **Database / Privacy Breach Risk** from public `anon SELECT` on `waitlist` emails, `events.pin`, `crash_reports`, and unauthenticated `service_role` webapp API.
  3. **iOS Brand Damage** if shipped in current state (Swift compile error in `BlePlugin.swift`, crash spam on every show, 89% audio tap drop).
  4. **Group Sync Expectation Mismatch** if marketed for "concerts/unlimited phones" when >2 phones have 0 empirical measurements and single-phone star UDP/SoftAP/NAN hits hard ceilings around 8–30 devices.
  5. **Engineering Burnout** from tuning 235 DSP flags without restoring real-music eval tracks and locking config governance.

---

## 6. Document Index (`docs/product-audit/`)

- [01-product-vision.md](file:///c:/Crowd/crowd/docs/product-audit/01-product-vision.md) — Vision vs. reality, UX alignment, positioning gaps
- [02-project-inventory.md](file:///c:/Crowd/crowd/docs/product-audit/02-project-inventory.md) — Full ecosystem inventory, obsolete assets, documentation index & contradictions
- [03-current-state.md](file:///c:/Crowd/crowd/docs/product-audit/03-current-state.md) — Git history analysis, capability status classification, Current State Matrix
- [04-mobile-application.md](file:///c:/Crowd/crowd/docs/product-audit/04-mobile-application.md) — End-to-end UX flow, lifecycle bugs, compatibility, accessibility, store gaps
- [05-audio-analysis.md](file:///c:/Crowd/crowd/docs/product-audit/05-audio-analysis.md) — DSP inventory, Android vs iOS parity, regression root causes, eval/corpus audit
- [06-networking-and-sync.md](file:///c:/Crowd/crowd/docs/product-audit/06-networking-and-sync.md) — Transports, wire protocol, clock sync, HAL hardening, 2-to-500+ device scale analysis
- [07-web-platform-and-observability.md](file:///c:/Crowd/crowd/docs/product-audit/07-web-platform-and-observability.md) — Telemetry pipeline, 5-stage reconstruction, webapp audit, storage & deterministic AI layer
- [08-ai-development-system.md](file:///c:/Crowd/crowd/docs/product-audit/08-ai-development-system.md) — `.claude/` agents/hooks/skills audit, bloat/conflicts, lean target model
- [09-testing-and-quality.md](file:///c:/Crowd/crowd/docs/product-audit/09-testing-and-quality.md) — Test coverage audit & 13-dimension measurable Quality Framework
- [10-commercial-readiness.md](file:///c:/Crowd/crowd/docs/product-audit/10-commercial-readiness.md) — Beachhead strategy, business model, ops infra, remote config governance, 9-area assessment
- [11-security-and-privacy.md](file:///c:/Crowd/crowd/docs/product-audit/11-security-and-privacy.md) — Data minimization, consent bugs, Supabase RLS/storage audit, secrets & GDPR
- [12-technical-debt.md](file:///c:/Crowd/crowd/docs/product-audit/12-technical-debt.md) — Quantified debt register (Pay Now vs Pay Gradually vs Leave Alone)
- [13-risks-and-dependencies.md](file:///c:/Crowd/crowd/docs/product-audit/13-risks-and-dependencies.md) — Full Gap Analysis table & Risk Register
- [14-recommended-architecture.md](file:///c:/Crowd/crowd/docs/product-audit/14-recommended-architecture.md) — Current vs Target architecture (with Mermaid diagrams) & anti-regression rules
- [15-development-roadmap.md](file:///c:/Crowd/crowd/docs/product-audit/15-development-roadmap.md) — Prioritized P0–P3 roadmap with 8-field specs & Freeze List
- [16-open-questions.md](file:///c:/Crowd/crowd/docs/product-audit/16-open-questions.md) — Concise founder decisions required to lock the launch plan
