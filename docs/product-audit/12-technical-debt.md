# 12 — Technical Debt Register

Quantified technical debt grouped by urgency: **Pay Now** (blocks release, stability, or trust), **Pay Gradually** (slows iteration and onboarding), and **Leave Alone** (do not rewrite working systems).

---

## 1. Pay Now (Launch & Stability Blockers)

| Domain | Debt Item (Verified Evidence) | Impact |
|---|---|---|
| **Consent & Privacy** | `Analytics.setOptIn()` skips `Posthog().optIn()/optOut()`; `SupabaseService` & `BetaTelemetryService` (`_samplePct=100`) upload regardless of opt-out; no GDPR Art. 17 deletion endpoint. | Legal/GDPR violation and Google Play Data Safety rejection. |
| **Supabase RLS & Waitlist** | Unscoped `anon UPDATE USING(true)` on sessions/telemetry; `anon SELECT` on `events.pin`, `crash_reports`, `waitlist` emails; unbounded `show-logs` Storage uploads; `bootstrap.sql` drift; broken `get_overview_stats()` permission. | Public data exposure & session tampering risk. |
| **iOS Native Layer** | `BlePlugin.swift:114` syntax error; `DeviceStatePlugin.swift` `MissingPluginException` crash spam; `AudioReactivePlugin.swift` tap truncation (up to 89% drop), `+8 dB` RMS shift, v1 bank, `setConfig` `AVAudioEngine` restart; missing entitlements & iPad orientation config. | iOS cannot compile or run reliably without crashing or corrupting DSP. |
| **Play Store Compliance** | `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` in `AndroidManifest.xml:42`; silent debug signing fallback in `build.gradle.kts`; `fl_enabled=0` disabling WCAG `FlashLimiter`; missing native crash/ANR reporting; unused `image_picker` dependency. | Play Store rejection + safety/crash blind spots. |
| **Broken User Flows** | Hidden Solo mode (`SetupScreen` forces host); unreachable `GroupModeScreen` (no manual 6-char code join); no-op Force-Update dialog; `dispose()` sets `setLowRefreshRate()`; first-run intro double-starts audio; alternate exits trap `immersiveSticky`; 6 missing live l10n keys across 6 locales. | Direct user-facing defects on core flows. |
| **Eval Corpus & Fake Web Metrics** | `make eval` scores **0/13 real tracks** (8 missing WAV, 5 SHA mismatch) + 51/65 synth fails; `MeshClockTab`/`MeshGridTab`/`MeshNetworkTab` display hardcoded fake numbers when telemetry is empty. | Blind DSP tuning + misleading engineering dashboards. |

---

## 2. Pay Gradually (Maintainability & Velocity Debt)

| Domain | Debt Item (Verified Evidence) | Impact |
|---|---|---|
| **Audio/DSP Layering** | 80 files in `lib/audio/` with 8–12 sequential tempo overwrites in `audio_analyzer.dart` (2,547 L), uncoupled PLL phase (`beat_f_raw` 0.228), and 5,003-line `visualizer_effects.dart` running 6 stride authorities & 7 pulse gates. | Root cause of fix→break→fix regressions. Needs disciplined eval-gated consolidation, NOT a rewrite. |
| **Config Flag Sprawl** | 235 JSON keys in `1.7.3.json`, 211 registered in `dsp_params.dart` (2,279 L), 16 dead JSON keys, 54 dead legacy columns in `dsp_version_config`, in-place row-10 mutation without audit/validation. | High cognitive load and overnight config regressions (`Issue 65`). |
| **Mobile Monoliths & Dead Code** | `visualizer_screen.dart` (~6,000+ L), dead `StartupScreen`, `GroupModeScreen`, `ScheduledCueEngine`, `lib/performance/*`, `org_event` DB/Dart/206 ARB remnants, and `BinaryPacket` v2 unused framing. | Slows code review, inflates `flutter analyze` (205.8 s), confuses agents/devs. |
| **Webapp Monoliths & Studio Coupling** | `analysis/page.tsx` (335 KB), `sessions/[id]/page.tsx` (108 KB), `analysis/problem/page.tsx` (94 KB), `lib/analysis.ts` (86 KB), browser `limit(1000)` raw JSONB queries, unauthenticated `service_role` API, local-FS marketing routes, `GIN(events)` index bloat. | Blocks safe cloud deployment and slows 10k+ session queries. |
| **AI & Repo Hygiene** | Conflicting `.agents/hooks.json` Stop hook, 15/18 agents on `model: inherit`, `health.py` failing on deleted `org_dash_screen.dart`, hardcoded Windows `gradle.properties` & `.mcp.json`, ~100 MB clutter (`scratch/`, `.claude-flow/`, `.swarm/`, `ruvector.db`, stray root files, `docs/` 1.16 MB drift). | High token waste, non-portable builds, misleading docs. |

---

## 3. Leave Alone (Working Foundations — Do Not Rewrite)

- **Android Kotlin Audio Capture & FFT/Bank Core (`AudioReactivePlugin.kt` + `tools/jvm-harness`):** Works reliably and is already cleanly harnessed for deterministic JVM testing.
- **Android Radio HAL Isolation & Circuit Breakers (`MainActivity.kt`, `WifiAwarePlugin.kt`, `BlePlugin.kt`, `AppHealthDiagnostics`):** Solid defensive engineering (Issues 70 & 72); keep intact while validating on physical phones.
- **`BinaryPacket` + `UdpTransport` Isolate + `GuestRoster`:** Clean, fast, unit-tested wire layer; only needs scale-oriented optimizations when crossing >25–30 devices.
- **Deterministic Webapp Diagnostics (`PlainDiagnosisBanner`, `plainDiagnostics.ts`, `ShowLogPanel`, `fleetReport.ts`):** Already delivers high-signal root-cause visibility without LLM token burn; fix the 3 Mesh tab fallbacks and auth/egress rather than rebuilding the UI.
- **Visual Design System (`CrowdTokens`, `AppColors`, responsive width caps & Issue 73 tests):** Cohesive, distinct, and verified across 12 viewports.
