# Issue 87 — Release Readiness Across Mobile (`1.0.0+151`), Live Config, Web & Control Center

- **Branch:** `feat/release-readiness` (branched off `release/v1.0.0` `a1f2b2c`, Play Store keystore/Console/AAB intentionally excluded)
- **Date:** 2026-12-04

---

## 1. Offline Eval Gate & Live `v1.0.0` `dsp_config` Activation

Live `dsp_config` row `10` carried `min_app_version = '1.6.7'` and left MS-07 flags unset (`null`). Before activating `1.0.0`, two arms were evaluated on the full 78-track corpus (`13 real + 65 synth`):

| Arm | Flags Over `1.7.3.json` | Total | Deterministic | Failing Gates | Min Track Delta vs Base (`64.77`) | Decision |
|---|---|---|---|---|---|---|
| **BASE** (`1.7.3.json`) | — | `64.77` | `True` | `65 / 78` | `0.00` | Reference |
| **MS07_CORE** | `mc_enabled=1, se_audio_clock=1, show_fresh_analyzer=1, fe_torch_sync=1, fe_no_pulse_off=1` | **`64.77`** | **`True`** | `65 / 78` | **`0.00`** | **SELECTED** |
| **MS07_DH** | `MS07_CORE + bl_dh_rate=1` | `65.84` | `True` | `65 / 78` | **`-9.29`** (`real_waltz_blue_danube`) | Rejected (`> 2.0` regression on 3 tracks) |

- **Field Trace Verification (`tools/eval/field_eval.py --name v100_release` on `tools/eval/config/1.0.0.json`):**
  - `field_2def`: `calm_share=0.0`, `holds_5s=0`, `longest_hold_s=0`, `swaps_min=72.1`, `on_grid=0.993`
  - `field_63f`: `calm_share=0.0`, `holds_5s=0`, `longest_hold_s=0`, `swaps_min=69.9`, `on_grid=0.996`
  - `field_c32`: `calm_share=0.0`, `holds_5s=0`, `longest_hold_s=0`, `swaps_min=62.1`, `on_grid=0.988`
- **Live Supabase `dsp_config`:** Appended active row `11` (`min_app_version = '1.0.0'`, `rollout_pct = 100`, `240` keys with `cfg_source_v2_only = 1` + MS-07 flags + MS-08 safety bounds) and deactivated row `10`.
- **Verification:** `python tools/eval/pull_config.py 1.0.0` -> `tools/eval/config/1.0.0.json: 0 row keys + v2 id 11 -> 240 keys (v2 only)`; `eval.py` refreshed `eval/score.json` (`TOTAL 64.77 FAIL 65/78 deterministic=True`).
- **Bundled Offline First-Install Fallback:** Added `assets/dsp_config_default.json` (exported from `1.0.0.json` `merged`), `DspConfigV2.parseParamsJson` + `resolveOfflineFallback`, and `_readOfflineDspConfigFallback()` in `SupabaseService.fetchDspConfigV2` so a brand-new offline install gets all 240 tuned parameters while honoring explicit HTTP-200 server rollbacks (`_dspConfigRollbackKey`).

---

## 2. Mobile Android, Manifest, Privacy & iOS Fixes

- **Android DND Guard (`android/app/src/main/kotlin/com/crowd/lightshow/DeviceStatePlugin.kt`):** Wrapped `AudioManager` stream volume calls and `NotificationManager.setInterruptionFilter` in `muteForVisualizer` / `unmuteForVisualizer` with `try/catch (SecurityException / Throwable)` so devices already in Do Not Disturb without `ACCESS_NOTIFICATION_POLICY` do not crash on Visualizer entry/exit.
- **Android Manifest & Dependencies (`android/app/src/main/AndroidManifest.xml`, `pubspec.yaml`):** Marked `android.hardware.camera` and `android.hardware.camera.flash` `required="false"`, capped legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` at `android:maxSdkVersion="30"`, and removed unused `image_picker: ^1.1.2`.
- **In-App Privacy Policy (`assets/privacy_policy.html`):** Updated to Warm Signal styling and accurate v1.0.0 disclosures (Solo/Host mic processing in memory only; Guests join without mic; opt-in PostHog EU / Sentry EU / Supabase telemetry OFF by default; instant GDPR Art. 17 **Settings → Delete my data**).
- **iOS Native Fixes (`ios/Runner/` + `lib/platform/channels/device_state_channel.dart`):**
  - Removed premature `}` closing `class BlePlugin` in `BlePlugin.swift:114`.
  - Handled `muteForVisualizer`, `unmuteForVisualizer`, `isBatteryOptimized`, `requestBatteryExemption`, `hasDndPermission`, `requestDndAccess` in `DeviceStatePlugin.swift` + caught `MissingPluginException` in `DeviceStateChannel.getSnapshot` / `startListening`.
  - Fixed `AudioReactivePlugin.swift`: removed `restartAudio()` inside `setConfig` (calling `applyInputGain` only when running), added 512-sample `pcmHopBuf` chunking across multi-buffer callbacks, latched `peakOsfSinceEmit` across hops, reset `pendingBeatCount = 0` on tap setup, and removed the `+8 dB` (`* 2.5`) RMS boost for Android parity.
  - Added `UISupportedInterfaceOrientations~ipad` to `ios/Runner/Info.plist` and `com.apple.developer.networking.multicast` + `HotspotConfiguration` to `ios/Runner/Runner.entitlements`.

---

## 3. Public Website (`C:\Crowd\landing`) & Consolidated SQL

- Added `/join/[code]` fallback (`C:\Crowd\landing\join\index.html`) using Warm Signal tokens with safe `textContent` room-code parsing, copy button, and join steps.
- Added `.well-known/assetlinks.json` (Play App Signing SHA-256 placeholder until Play Console setup) and `.well-known/apple-app-site-association`, wired in `vercel.json` and `_redirects`.
- Created consolidated idempotent DDL migration `supabase/20261204_all_pending_release_migrations.sql` combining MS-09 RLS/GDPR, MS-11 `group_session_id`, landing `waitlist` RLS/counter RPC, and `SECURITY DEFINER` hardening for the 5 webapp scale RPCs.

---

## 4. Internal Control Center (`C:\Crowd\webapp`)

- Removed all hardcoded fake Mesh fallback numbers/histograms via `lib/meshMetrics.ts` (wired into `MeshClockTab.tsx`, `MeshGridTab.tsx`, `MeshNetworkTab.tsx`), fixing `packet_loss` to compute `(packet_loss / total_packets) * 100`.
- Added fail-closed HMAC cookie authentication (`lib/serverAuth.ts`, `middleware.ts`, `/login`, `/api/auth/*`), guarded `/api/show-log/[sessionId]` (`401`), `/api/params`, `/api/manifest`, `/api/social-stats` (`401` + `EROFS` `501` guards), and added RLS-safe `/api/db/[source]/[...path]` service-role proxy wired into `lib/supabase.ts`.
- Wired `group_session_id` into `lib/types.ts`, `lib/groupSessions.ts`, `analytics/groups/page.tsx`, and `sessions/[id]/page.tsx`.
- Replaced `C:\Crowd\webapp\CLAUDE.md` and added `lib/__tests__/stage5Readiness.test.ts`.

---

## 5. Verification

- `C:\Crowd\crowd`: `python .claude/hooks/verify.py --full` PASS (`flutter analyze`: 0 issues; `flutter test`: `+2677 ~2: All tests passed!`).
- `C:\Crowd\webapp`: `npm test` PASS (`22` test files, `135/135` tests); `npx tsc --noEmit` PASS (`0` errors).
- `C:\Crowd\landing`: `vercel.json`, `assetlinks.json`, `apple-app-site-association` valid JSON; `/join/index.html` XSS-safe (`textContent` only).
- **Still external / manual:**
  1. Execute `supabase/20261204_all_pending_release_migrations.sql` once in Supabase SQL Editor (`postgres` role).
  2. Physical `2 -> 5` phone click/sync validation (`work/issue-85.md`) once local APK is built.
  3. Play Store items intentionally deferred by owner (keystore, `.aab`, Play App Signing SHA-256 in `assetlinks.json`, closed beta).
