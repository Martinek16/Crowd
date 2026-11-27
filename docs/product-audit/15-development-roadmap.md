# 15 — Prioritized Development Roadmap

> **Timeline policy:** Tasks are ordered into dependency-driven waves (**P0 → P1 → P2 → P3**) with complexity estimates (`S / M / L / XL`) and objective acceptance criteria—no speculative calendar dates are promised.

---

## What NOT to Touch (Freeze List)

1. **Do NOT rewrite `AudioReactivePlugin.kt`** capture/FFT/resonator core or `tools/jvm-harness` — they work and form the deterministic eval foundation.
2. **Do NOT rewrite `UdpTransport` or Android `WifiAwarePlugin`/`BlePlugin` HAL isolation** — harden via hardware click tests first.
3. **Do NOT add new visual effects, animations, or new `lib/audio/` heuristics** until P0 blockers and real-music `make eval` are green.
4. **Do NOT build 100–500 device cloud/relay mesh** before proving 2–20 device local sync empirically on real phones.
5. **Do NOT deploy `C:\Crowd\webapp` publicly** until authentication and service-role isolation are implemented.

---

## P0 — Critical Blockers (Must Fix Before Any External Beta / Store Submission)

### P0.1 — Enforce Telemetry Consent, Fix PostHog Toggle & Add GDPR Deletion
- **Problem:** `Analytics.setOptIn()` skips `Posthog().optIn()/optOut()`, `SupabaseService` & `BetaTelemetryService` (`_samplePct=100`) upload persistent `device_id` telemetry regardless of user opt-out, and Settings → "Delete my data" only opens a feedback form.
- **Proposed solution:** Wire `Posthog().optIn()` / `optOut()` inside `Analytics.setOptIn()`; gate `app_sessions`, `beta_dsp_log`, `beta_beat_events`, `show_logs`, `join_attempts`, and `crash_reports` on explicit consent (lowering default `_samplePct` for non-opted-in users to `0`); implement a `SECURITY DEFINER` `delete_device_data(p_device_id uuid)` Supabase RPC + local `device_id` regeneration & `Posthog().reset()`.
- **Expected outcome:** Zero telemetry leaves the device without valid consent; users can self-delete server and local data in one tap.
- **Dependencies:** Supabase migration access.
- **Testing requirements:** Unit tests for `Analytics`, `BetaTelemetryService.decideTier`, `SupabaseService` opt-out guards; live manual verification with network proxy/logs confirming zero uploads when opted out.
- **Acceptance criteria:** 0 Supabase/PostHog telemetry requests emitted when `analytics_opt_in=false`; Art. 17 deletion deletes rows across all session/crash/feedback tables for `device_id` and rotates local UUID.
- **Estimated complexity:** **M**
- **Risks:** Reduced telemetry volume from opted-out users (acceptable and legally mandatory).

### P0.2 — Harden Supabase RLS, Waitlist Privacy & Storage Caps
- **Problem:** `anon` has unscoped `UPDATE USING(true)` on sessions, `SELECT` on `events.pin`, `crash_reports`, `app_sessions`, and `landing/waitlist` emails, plus unbounded `show-logs` Storage uploads; `get_overview_stats()` fails on `beta_testers` permissions; `bootstrap.sql` is out of date.
- **Proposed solution:** Issue a single consolidating Supabase migration (and update `bootstrap.sql` + `landing/supabase-setup.sql`): revoke `anon SELECT` on `waitlist`, `events.pin` (use `verify_event_pin` RPC), `crash_reports`, `org_*`, and `app_sessions`; replace `anon UPDATE USING(true)` with per-session ephemeral write-secret check (`sha256(write_token)`) or append-only `SECURITY DEFINER` RPCs; enforce Storage file-size/MIME/prefix policy on `show-logs`; fix `get_overview_stats()` (`SECURITY DEFINER`) and `beta_testers` upsert RPC; add 90–180 day `pg_cron` retention TTLs.
- **Expected outcome:** `anon` key in APKs cannot read other users' data, scrape waitlist emails, overwrite foreign sessions, or flood Storage.
- **Dependencies:** `SUPABASE_ACCESS_TOKEN` / DB admin access; coordinated app update for write-token/RPC signatures.
- **Testing requirements:** Automated `pgTAP` or SQL integration checks testing `SET ROLE anon` against every table/RPC; Flutter integration test for session upload + outbox replay.
- **Acceptance criteria:** `anon` `SELECT` returns 0 rows on `waitlist`, `crash_reports`, `events.pin`, `app_sessions`; cross-session `UPDATE` fails with `42501`; `show-logs` rejects >10 MB or non-`.gz` uploads.
- **Estimated complexity:** **L**
- **Risks:** Breaking old APK versions (`<1.7.4`) if legacy write paths are revoked without a deprecation window (mitigate with versioned RPC cutover).

### P0.3 — Google Play Policy Compliance, Signing Fail-Fast & WCAG Safety Lock
- **Problem:** `AndroidManifest.xml:42` declares restricted `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; release builds silently fall back to debug signing if `key.properties` is missing; `1.7.3.json` sets `fl_enabled=0` disabling WCAG `FlashLimiter`; `image_picker` is an unused dependency; no native crash/ANR reporter exists.
- **Proposed solution:** Remove `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (keep standard educational prompt if needed, or drop prompt); add `POST_NOTIFICATIONS`, `camera required="false"`, and `maxSdkVersion="30"` on legacy `BLUETOOTH*`; fail release Gradle builds if signing config is absent; remove `image_picker` from `pubspec.yaml`; make WCAG `FlashLimiter` (`<=3 flashes/s`) locally enforced across all effects regardless of remote config; integrate Firebase Crashlytics (or Sentry) for native Kotlin/JNI crashes & ANRs.
- **Expected outcome:** Play-Store-compliant Android `.aab` builds with real native crash visibility and guaranteed photosensitivity safety.
- **Dependencies:** Firebase/Sentry project setup; release keystore verification.
- **Testing requirements:** Unit tests verifying `FlashLimiter` cannot be disabled by `fl_enabled=0` and covers all visualizer effects; test release `.aab` build with R8 enabled on physical Android device.
- **Acceptance criteria:** `flutter build appbundle --release` produces signed `.aab`; R8 build boots, runs shows, reports a synthetic test crash to Crashlytics/Sentry, and passes `FlashLimiter` <=3 Hz invariant test.
- **Estimated complexity:** **M**
- **Risks:** Minor R8 keep-rule adjustments for Crashlytics/PostHog/MLKit (must be verified on release APK/AAB).

### P0.4 — Secure `C:\Crowd\webapp` Before Any Non-Local Use & Remove Fake Mesh Data
- **Problem:** `/api/show-log/[sessionId]` uses `SUPABASE_SERVICE_ROLE_KEY` with zero auth, and `MeshClockTab`/`MeshGridTab`/`MeshNetworkTab` render hardcoded fake numbers/histograms when telemetry is missing.
- **Proposed solution:** Delete hardcoded fallback sample numbers/arrays in all 3 Mesh tabs and show explicit `"No telemetry recorded"` states; gate all webapp routes & `/api/*` behind Supabase Auth (admin allowlist) or server session middleware; convert browser `anon` raw-JSONB `limit(1000)` queries to authenticated server routes/RPCs.
- **Expected outcome:** Honest diagnostics with zero fake charts and safe authenticated access.
- **Dependencies:** P0.2 RLS hardening.
- **Testing requirements:** Vitest unit tests verifying Mesh components render empty state (not fake numbers) on empty sessions; unauthenticated HTTP request test returning `401` on `/api/show-log/*`.
- **Acceptance criteria:** `vitest run` green; zero hardcoded fallback numbers in `Mesh*Tab.tsx`; `/api/show-log/*` rejects unauthenticated requests.
- **Estimated complexity:** **M**
- **Risks:** None (internal tool).

---

## P1 — Required Before Commercial Release (Android-First V1.0)

### P1.1 — Fix Broken User Flows (Solo Mode, Manual Code Join, Force-Update, Visualizer Lifecycle)
- **Problem:** Solo mode is forced into Host; `GroupModeScreen` (6-char code entry) is unreachable; Force-Update is a no-op; first-run intro starts audio/LIVE twice; alternate exit buttons trap `immersiveSticky`; `dispose()` locks `setLowRefreshRate()`; `inactive` tears down shows; 6 locales miss 15 keys.
- **Proposed solution:**
  1. Add explicit Solo vs. Group Host choice (or start Solo with instant "Share / Invite" upgrade without forcing Nearby permissions upfront).
  2. Wire manual 6-char invite code entry (restore/embed `GroupModeScreen` code join sheet) + Android App Links for `https://crowdapp.live/join/{CODE}`.
  3. Wire Force-Update CTA to Play Store URL (`url_launcher`) and block Home bypass when mandatory.
  4. Fix `_sessionStartHeldForIntro` order, restore `edgeToEdge` in `VisualizerScreen.dispose()`, replace `setLowRefreshRate()` with `DisplayMode.auto`, and ignore transient `AppLifecycleState.inactive` (only pause on `paused`/`hidden` or debounce).
  5. Guard `DeviceStatePlugin.kt` `setStreamVolume` with `try/catch(SecurityException)` and guard `DeviceStateChannel` against `MissingPluginException`.
  6. Complete the 15 missing l10n translations across `de/es/fr/id/it/pt`.
- **Expected outcome:** Predictable "Open → Connect → Enjoy" flow with zero lifecycle traps and 100% locale parity.
- **Dependencies:** P0.3 (permissions cleanup).
- **Testing requirements:** Widget/integration tests covering Solo start, code join, Force-Update block, intro single-start, exit bar restoration, and `flutter gen-l10n` parity check across all 9 ARBs.
- **Acceptance criteria:** All 9 ARB files have 0 missing keys; E2E widget tests pass for Solo, Join-by-Code, and Visualizer entry/exit; manual device test confirms 120 Hz preserved after exiting Visualizer.
- **Estimated complexity:** **L**
- **Risks:** Lifecycle changes (`inactive` vs `paused`) must be verified across Android camera/permission dialogs and incoming calls.

### P1.2 — Restore Real-Music Eval Corpus, Align Live Clock, and Harden Remote Config Governance
- **Problem:** `make eval` scores 0/13 real tracks (missing WAVs / SHA mismatches) and fails 51/65 synth tracks; live phones run wall-clock (`se_audio_clock=0`) and shared analyzer (`show_fresh_analyzer=0`); `cfg_write.sh` mutates row 10 in place with zero validation or rollback.
- **Proposed solution:**
  1. Restore or regenerate `corpus/real_*` audio/references so real music scores cleanly in `make eval` (store WAVs locally or in private test bucket if copyrighted).
  2. Enable `se_audio_clock=1` and `show_fresh_analyzer=1` in validated config; fix `run_eval.dart` to model `BrightnessBreathing` (`brt_decay_enabled`).
  3. Replace in-place `cfg_write.sh` writes with append-only `dsp_config` versions + pre-write bounds/conflict validation + `N-1` rollback command; gate `cfg_write.sh v2` in `.claude/settings.json`.
  4. Fix the highest-impact `calm` & `startup` gate failures in `eval/score.json` so `make eval` passes both synth and real tracks.
- **Expected outcome:** Reproducible offline eval matching live execution, ending blind tuning.
- **Dependencies:** Founder provides/approves local `corpus/real_*` audio sources.
- **Testing requirements:** `make eval` passing `0` gate failures (deterministic=true, real + synth tracks); `cfg_write.sh` validator unit tests.
- **Acceptance criteria:** `eval/score.json` scores ≥10 real tracks + 65 synth tracks with 0 calm/startup gate failures and total score ≥85/100; `cfg_write.sh` rejects out-of-range keys and creates audit history.
- **Estimated complexity:** **L**
- **Risks:** Fixing `calm` without hurting quiet-room live music requires careful testing against recorded field traces (`field_eval.py`).

### P1.3 — Execute Physical Multi-Phone Group Sync Baseline & Add `group_session_id`
- **Problem:** Zero empirical multi-phone click-test results exist (`work/issue-24.md` blank); `group_session_id` is missing across telemetry; `capEvents` drops `grid_swap`/`sync_sum`; no guest foreground keep-alive exists.
- **Proposed solution:**
  1. Add `group_session_id` (host-generated UUID carried in `joinAck`/session metadata) to `app_sessions` and `show_logs`; add `sync_sum`, `sync_ctx`, `grid_diag`, `grid_swap` to `_protectedEvents`; switch interval/gap metrics to monotonic `Stopwatch`.
  2. Execute `work/issue-24.md` M1 2-phone, then 5-phone, then 15-phone acoustic click tests (`tools/sync_clicks.py`) comparing `net_wifi_locks_enabled`, `ts2_enabled`, and `net_low_latency_enabled`.
  3. Promote winning sync flags and enforce realistic UI guest caps matching verified results; add optional guest notification/FGS or wake-lock keep-alive where allowed.
- **Expected outcome:** Empirically proven 2–20 phone sync latency and full 5-stage session reconstruction in `webapp`.
- **Dependencies:** Physical Android test devices (2–5+ phones) + P0.2/P0.4.
- **Testing requirements:** `tools/sync_clicks.py` physical recordings + webapp reconstruction test of a multi-phone session.
- **Acceptance criteria:** 2-phone & 5-phone click tests achieve lab p95 ≤20 ms (max ≤40 ms) on Wi-Fi LAN; 100% of group sessions share `group_session_id` in Supabase and reconstruct cleanly in `webapp`.
- **Estimated complexity:** **L**
- **Risks:** OEM Wi-Fi power-save quirks on diverse chipsets (Broadcom/Qualcomm/MediaTek) may require per-mode tuning.

### P1.4 — Live Legal Pages, Store Listing & 14-Day Closed Play Test
- **Problem:** Live `crowdapp.live/privacy` & `/terms` are unverified; Play Console requires 12+ testers for 14 consecutive days.
- **Proposed solution:** Publish accurate GDPR privacy policy, terms, and Data Safety disclosures matching actual telemetry on `C:\Crowd\landing`; complete store graphics/video; run 12+ tester 14-day Play Console closed test using crash/app-health monitoring.
- **Expected outcome:** Public Google Play production access.
- **Dependencies:** P0.1–P0.4, P1.1–P1.3.
- **Testing requirements:** Play Console pre-launch report + Firebase Test Lab matrix across ≥5 Android OEMs/API levels.
- **Acceptance criteria:** ≥99.5% crash-free closed beta across 14 days and Google Play production approval.
- **Estimated complexity:** **M**
- **Risks:** Google Play review delays if policy/permission disclosures mismatch APK behavior.

---

## P2 — Important Improvements (iOS Parity, Maintainability & Scale to ~30 Devices)

### P2.1 — Full iOS Stabilization & Parity Sprint (Required Before App Store Release)
- **Problem:** `BlePlugin.swift:114` compile error, `DeviceStatePlugin.swift` `MissingPluginException` crash spam, `AudioReactivePlugin.swift` tap truncation/RMS `+8 dB`/v1 bank/`setConfig` restart, broken `WifiAwareStub.swift` & `.tcp` mDNS, missing `multicast` & `HotspotConfiguration` entitlements, iPad `Info.plist` violation, broken AudioPage calibration button.
- **Proposed solution:** Fix `BlePlugin.swift` syntax; implement `muteForVisualizer` (no-op/safe) in `DeviceStatePlugin.swift`; rewrite `AudioReactivePlugin.swift` ring-buffer chunking at 512 samples, remove `2.5×` RMS gain, port v2 resonator bank + sample-hop timebase + whitening + `setConfig` lock-free update (no `restartAudio()`); implement missing `WifiAwareStub.swift` channels or cleanly fall back to UDP/BLE; add entitlements + `UIRequiresFullScreen=true` (or iPad orientations); hide Android-only latency calibration UI on iOS; add macOS GitHub Actions runner for `flutter build ios --no-codesign` CI verification.
- **Expected outcome:** Compiling, crash-free, DSP-consistent iOS app interoperable with Android over local Wi-Fi/hotspot.
- **Dependencies:** macOS/Xcode environment + Apple Developer account.
- **Testing requirements:** iOS CI build + Swift unit tests for audio chunking/RMS parity + 2-phone Android↔iOS click sync test.
- **Acceptance criteria:** Zero `MissingPluginException`s; iOS RMS/BPM matches Android within ±2% on same speaker test; 0 Xcode build warnings/errors; TestFlight internal build verified.
- **Estimated complexity:** **XL**
- **Risks:** Apple `com.apple.developer.networking.multicast` and `HotspotConfiguration` require explicit Apple entitlement approval.

### P2.2 — Incrementally Consolidate Audio/DSP Decision Pipeline
- **Problem:** 8–12 tempo overwrites, uncoupled PLL phase (`beat_f_raw` 0.228), and 5,003-line `SwapEffect` drive repeated regressions.
- **Proposed solution:** Couple `BeatClock`/PLL phase to the published tempo; replace sequential overwrites in `AudioAnalyzer` with a single scored tempo arbiter; consolidate `SwapEffect`'s 6 stride policies and 7 pulse gates behind one `PulseState` + `StridePolicy`; retire the 16 dead JSON keys and 54 dead legacy columns; delete dead `ScheduledCueEngine` and unused `BinaryPacket` v2 code (or promote v2 cleanly).
- **Expected outcome:** Simpler, inspectable DSP pipeline with higher `beat_f_raw` and fewer regression surfaces.
- **Dependencies:** P1.2 (restored real-music eval corpus as safety gate).
- **Testing requirements:** `make eval-compare` showing total score ≥ baseline and no >2 pt regression on any synth or real track; all 2,557+ Flutter tests green.
- **Acceptance criteria:** `beat_f_raw` median ≥0.60, `eval/score.json` ≥85/100 with 0 gate failures, reduced `SwapEffect` & `AudioAnalyzer` cyclomatic complexity.
- **Estimated complexity:** **XL**
- **Risks:** High regression risk if done in one big bang—must be decomposed into small eval-gated PRs.

### P2.3 — Webapp Refactoring, Server-Side Scale & AI Dev System Cleanup
- **Problem:** 335 KB/108 KB webapp monoliths, `GIN(events)` bloat, local-FS marketing APIs; `.agents/hooks.json` conflict, 15/18 Opus agents, ~100 MB dead workspace clutter, stale docs.
- **Proposed solution:** Split `analysis/page.tsx` & `sessions/[id]/page.tsx`; move fleet queries strictly to server-side RPCs and drop unused `GIN(events)` index; consolidate `.claude/` to ~8 tiered agents, delete `.agents/hooks.json` conflict, remove `.claude-flow/`, `.swarm/`, `ruvector.db`, `scratch/` bloat, fix `health.py` (`org_dash_screen.dart`), fix Windows hardcoded `gradle.properties`, and archive stale `docs/`.
- **Expected outcome:** Fast, maintainable codebase, lower AI token spend, portable CI builds.
- **Dependencies:** P0.4.
- **Testing requirements:** `vitest run`, `next build`, `python .claude/hooks/health.py` (0 FAIL), `flutter test`.
- **Acceptance criteria:** `health.py` 0 FAIL; Gradle builds without local Windows JBR override; `next build` succeeds cleanly.
- **Estimated complexity:** **M**
- **Risks:** Low.

---

## P3 — Future Opportunities (100–500+ Venue Scale & Commercial Monetization)

### P3.1 — Venue Scale Architecture (Dedicated Relay / Edge Server / Cloud-Assisted Sync)
- **Problem:** Single-phone star UDP + SoftAP + NAN collapses above ~20–30 phones and fails on client-isolated venue Wi-Fi.
- **Proposed solution:** Introduce an optional lightweight local/cloud relay mode (host publishes compact cue/grid stream once to a venue edge relay or WebSocket/QUIC broadcast server, or tiered Wi-Fi multicast router) for events >30 phones while keeping zero-internet P2P for 2–20 phones.
- **Expected outcome:** Reliable support for 100–500+ device clubs and festivals.
- **Dependencies:** P1 + P2 proven in field; commercial demand validated.
- **Testing requirements:** Synthetic 500-client network load test + venue AP field test.
- **Acceptance criteria:** <50 ms inter-device spread at 100+ concurrent connected clients with <1% packet loss.
- **Estimated complexity:** **XL**
- **Risks:** Infrastructure cost, venue internet/Wi-Fi dependency, operational complexity.

### P3.2 — Organizer Monetization & Optional AI Anomaly Investigator
- **Problem:** No paid organizer tier or billing exists yet; manual prompt export (`export/page.tsx`) isn't automated.
- **Proposed solution:** Implement free participant + paid organizer event pass / subscription (Play Billing / Stripe) with offline-cached signed event tokens; add an on-demand AI investigation button in `webapp` triggered only on deterministically flagged session anomalies + automated export of flagged sessions into eval regression fixtures.
- **Expected outcome:** Sustainable revenue model + closed-loop automated QA learning.
- **Dependencies:** P1 launch traction + P2 stability.
- **Testing requirements:** Billing sandbox tests + deterministic anomaly-to-fixture export tests.
- **Acceptance criteria:** Paid organizer unlock works offline at venue; anomalous field sessions convert into reproducible eval tests with 1 click.
- **Estimated complexity:** **L**
- **Risks:** Premature monetization before core reliability is proven hurts retention—keep strictly in P3 until V1.0 retention & sync reliability are verified.
