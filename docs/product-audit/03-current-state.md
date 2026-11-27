# 03 — Historical Development Review & Current Product State

## 1. Git History & Development Pattern Analysis

- **Mobile repo (`C:\Crowd\crowd`):** `496` commits on `main` (HEAD `f250cf1`, `ahead 4` of `origin/main`).
  - **Monthly cadence:** `2026-03` (5), `2026-04` (4), `2026-05` (9), `2026-06` (1), `2026-07` (13), `2026-08` (6), **`2026-09` (249)**, **`2026-10` (157)**, **`2026-11` (52)**.
  - **Webapp (`C:\Crowd\webapp`):** `13` commits (`7aa95aa`, `ahead 12` of `origin/main` — heavy work in Sep and Nov 2026 has never been pushed to `origin`).
- **Major architectural milestones observed in git history:**
  1. `v1.0–1.3` (Mar–Jul 2026): Initial prototype, beta database (`opgnspbhyatctxbtwpkx`), `org_event` organizer stack, early telemetry.
  2. **Sep 2026 surge (249 commits):** Rapid addition of DSP modules (`BarCadence`, `BeatExplanation`, `TempoConsensus`, `BankVeto`, `SectionLevel`, `EvidenceGate`), creation of `dsp_config` v2, and `infra/eval-system` (`jvm-harness` + `make eval`).
  3. **Oct 1, 2026 consolidation (`1.6.7+102–103`):** Merged UI redesign + eval system onto `main`, deleted `org_event` / `org_dash_screen.dart` (`chore/cleanup`), launched `.claude/` 18-agent dev system.
  4. **Nov 2026 stabilization wave (Issues 48–73):** Field telemetry & webapp diagnostics overhaul (`ShowLogPanel`, `PlainDiagnosisBanner`, `app_health`), tethering LAN/USB sync (Issue 69), non-blocking radio HAL (Issue 70), BankVeto/BpTempoHold backoff (Issue 71), and uncommitted fast discovery + foldable compatibility (Issues 72–73).
- **Recurring instability pattern (verified in commit messages & `work/issue-*.md`):**
  - Frequent full/partial baseline restores in November alone: `1.7.0+134` → `+135` → `+136` → `+137` ("restore proven 1.7.0+130 baseline") → `+142` → `+143` ("restore proven 140 baseline") → `+144` ("freeze proven cadence") → `Issue 65` (row-10 rollback caused 61/65 eval failures) → `Issue 66` (flipped `bl_prefer_stride_2=1`, `calm_enabled=0`).
  - **11 local feature/fix branches** + old remote WIP branches (`claude/reverent-wescoff`, `claude/silly-jemison-3b4fc6`) remain unpruned.
  - **Uncommitted working tree on `main`:** 37 modified tracked files + 4 untracked files spanning two distinct issues (Issues 72 & 73) plus `pubspec.yaml` bumped to `1.7.3+150` ahead of commit `f250cf1` (`1.7.3+149`).

---

## 2. Product Status Classification (Evidence-Based)

- **Implemented & Verified (Offline/Code):**
  - Dart static analysis (`0` issues) & `2,557` Flutter unit/widget tests + `132` Webapp Vitest tests.
  - Binary Wire Protocol v1 (`BinaryPacket` 7 B header + 100 B `SyncTick`), sequence dedupe, `RadioCircuitBreaker` & `AppHealthDiagnostics`, responsive UI caps & cutout handling (`device_compatibility_test.dart`), release no-op `audioTraceOff` stub, deterministic `PlainDiagnosisBanner` & `ShowLog` upload/parse pipeline.
- **Implemented but Insufficiently Tested (Hardware / Real-World Gaps):**
  - Android P2P discovery & group sync (`UdpTransport`, `WifiAwarePlugin.kt`, `BlePlugin.kt`, `NetworkLockService`) — unit/mocked-loopback tested only; M1 2-phone acoustic click test (`work/issue-24.md`) is unrun; >2-phone field tests are unverified.
  - Android DSP pipeline on real concert music — `eval/score.json` currently evaluates **0 real tracks**, and live devices run wall-clock (`se_audio_clock=0`) and shared `AudioAnalyzer` (`show_fresh_analyzer=0`).
  - Webapp `app_sessions` / `show_logs` at commercial scale (10k+ sessions, `get_overview_stats()` RPC permission bug on `beta_testers`).
- **Partially Implemented:**
  - `org_event` (UI removed, DB tables/Dart methods/206 ARB keys left behind).
  - GDPR privacy controls (`Analytics` opt-in UI exists, but PostHog toggle & Supabase gating are incomplete; deletion link is manual Feedback form).
  - Remote config governance (`dsp_config` v2 works, but no audit history, validation, or single-key rollback).
  - L10n (3 locales complete [`en`, `sl`, `hr`]; 6 locales missing 15 keys including 6 active UI strings).
- **Experimental (Dark-Launched / Shadow / Unused):**
  - `nan_data_path_enabled` (NAN IPv6 UDP port 4445), `ts2_enabled` (two-way NTP `TimeSync`), `basic_group_enabled` (`BasicShowLink`), `net_low_latency_enabled` (socket-boundary `rxMs`), `grid_sync_enabled` (0 in row 10), `pulse_state` (`calm_enabled=0`), `evidence_gate` (`0`), `density_heard` (`bl_dh_rate`), `grid_engine` / `grid_shadow` (1,932 L shadow-only), `BinaryPacket` v2 16 B framing, `ScheduledCueEngine` (dead).
- **Documented but Not Implemented:**
  - Manual 6-character invite code entry (host shares & copies code; `GroupModeScreen` is unreachable).
  - OS Deep Links / Universal Links for `https://crowdapp.live/join/{CODE}`.
  - Native crash & ANR reporting (Crashlytics/Sentry).
  - Automated GDPR Art. 17 deletion & data retention TTLs.
  - Publicly hosted & verified legal/support operations.
- **Broken or Currently Unusable:**
  - **iOS Build & Runtime:** `BlePlugin.swift:114` syntax error; `DeviceStatePlugin.swift` unhandled `MissingPluginException` crash spam; `AudioReactivePlugin.swift` CoreAudio tap sample truncation & `setConfig` engine restart; missing iOS multicast/hotspot entitlements & iPad orientation config; `WifiAwareStub.swift` missing MethodChannel handlers & `.tcp` mismatch; broken iOS latency calibration button in AudioPage.
  - **Force-Update Gate:** Pops dialog with no store link and leaves Home discovery uninitialized.
  - **Webapp Mesh Tabs:** `MeshClockTab`, `MeshGridTab`, `MeshNetworkTab` render hardcoded fake numbers/histograms when fields are absent.
  - **Legacy Beta Admin Scripts:** `analyze_last_sessions.js`, `archive_old_versions.js`, `delete_archived.js` target a paused old Supabase project.
- **Unknown (Cannot Verify in Read-Only Local Environment):**
  - Live Supabase DB row counts, actual RLS state, and active `dsp_config` row 10 contents (MCP `Unauthorized`).
  - Live `https://crowdapp.live/privacy` and `/terms` availability/content.
  - Actual Android physical-device group latency, battery drain, and R8 release APK behavior on diverse OEMs.

---

## 3. Current State Matrix

| Component | Current State | Evidence | Main Issues | Priority |
|---|---|---|---|---|
| **Consent & Privacy Controls** | **Broken / Non-compliant** | `analytics.dart:39`, `beta_telemetry_service.dart:36-38,1189`, `supabase_service.dart`, `home_pages.dart:865` | Supabase & `BetaTelemetryService` (100% sample) upload despite opt-out; `Posthog` SDK not toggled dynamically; no GDPR Art. 17 deletion; no TTL. | **P0** |
| **Supabase Security & RLS** | **Exposed / Vulnerable** | `supabase/bootstrap.sql`, `20260914_anon_privileges.sql`, `20260930_show_logs.sql`, `landing/supabase-setup.sql`, `webapp_scale_*.sql` | `anon` `UPDATE` `USING(true)` on sessions; `anon SELECT` on `waitlist`, `events.pin`, `crash_reports`, `app_sessions`; unbounded `show-logs` uploads; `get_overview_stats` permission bug; unauthenticated webapp `/api/show-log`. | **P0** |
| **iOS Native App & DSP** | **Broken / Unusable** | `BlePlugin.swift:114`, `DeviceStatePlugin.swift`, `AudioReactivePlugin.swift`, `WifiAwareStub.swift`, `Info.plist`, `Runner.entitlements` | Swift compile syntax error; `MissingPluginException` crash loop; 89% audio tap drop + `+8 dB` RMS + `setConfig` restart; missing entitlements & iPad config; broken NAN stub. | **P0 (if shipping iOS)** / **P2 (if Android-first)** |
| **Play Store Compliance & Signing** | **Blocked** | `AndroidManifest.xml:42`, `build.gradle.kts:28-62`, `1.7.3.json:29`, `pubspec.yaml:52` | Restricted `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; release signing falls back to debug; `fl_enabled=0` disables WCAG flash limiter; unused `image_picker`; missing native crash/ANR reporting. | **P0** |
| **Android Audio & DSP Core** | **Working Core / Unstable Decision Layer** | `AudioReactivePlugin.kt` (2,567 L), `audio_analyzer.dart` (2,547 L), `visualizer_effects.dart` (5,003 L), `eval/score.json` | Kotlin capture/FFT/bank solid; Dart has 8–12 tempo overwrites, uncoupled PLL phase (`beat_f_raw` 0.228), 6 stride gates, `eval/score.json` 67.42 (51/65 FAIL, 0 real tracks). | **P1** |
| **Offline Eval & Corpus** | **Partially Broken** | `tools/eval/`, `tools/jvm-harness/`, `eval/score.json:57-63` | JVM harness works for synth WAVs, **0/13 real music tracks score** (8 missing WAV, 5 SHA mismatch); `se_audio_clock` & `show_fresh_analyzer` OFF live. | **P1** |
| **Mobile UX & Group Join Flows** | **Functional Core / Broken Edges** | `setup_screen.dart:271`, `group_mode_screen.dart`, `startup_screen.dart:131`, `visualizer_screen.dart` | Solo mode removed; manual 6-char code join unreachable; no deep links; no-op Force-Update; `dispose()` locks `setLowRefreshRate()`; `inactive` kills show; first-run intro double-starts audio; 6 locales miss 15 keys. | **P1** |
| **Android Group Networking & Sync** | **Implemented / Hardware Unverified** | `group_repository.dart`, `udp_transport.dart`, `WifiAwarePlugin.kt`, `BlePlugin.kt`, `work/issue-24.md` | Unit/loopback tests pass; Radio HAL hardened (Issue 70/72); **0 empirical multi-phone click tests run**; no guest FGS; star architecture unviable ≥50–100+ devices. | **P1 (2–20 dev)** / **P3 (100+ dev)** |
| **Webapp Observability (`C:\Crowd\webapp`)** | **Strong Deterministic Core / Unsafe & Local-Only** | `PlainDiagnosisBanner.tsx`, `ShowLogPanel.tsx`, `Mesh*Tab.tsx`, `api/show-log/[sessionId]/route.ts`, `132/132` Vitest | Excellent deterministic diagnostics; **fake fallback numbers in 3 Mesh tabs**; no auth on `service_role` route; browser fetches 1,000 raw `events` JSONBs; no deployment config. | **P1** |
| **Remote Config Governance** | **Fragile** | `dsp_params.dart`, `tools/cfg_write.sh`, `docs/FLAGS_AUDIT.md` | In-place mutation of row 10, no validation, no audit log, no single-key rollback, 54 dead columns, 16 dead JSON keys. | **P1** |
| **AI Dev System (`.claude/`)** | **Over-Engineered / Minor Conflicts** | `.claude/`, `.agents/hooks.json`, `health.py`, `.claude-flow/`, `.swarm/` | `hooks.py` & `verify.py` solid; conflicting `.agents/hooks.json` Stop hook; 15/18 agents on `inherit` (Opus); `health.py` fails on missing `org_dash_screen.dart`; ~100 MB workspace bloat. | **P2** |
