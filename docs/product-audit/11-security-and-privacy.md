# 11 — Security, Privacy & Long-Term Maintenance Audit

## 1. Data Collection, Minimization & Raw Audio Handling

- **Raw Audio Privacy (VERIFIED POSITIVE):** Release APKs **never record, store, or upload raw microphone audio**. `AudioTrace.kt` (16 kHz WAV debug trace) lives strictly in `android/app/src/audioTrace/`, while `release` builds compile the no-op stub in `src/audioTraceOff/` (`android/app/build.gradle.kts:48-52`). `FieldTrace` (`field_trace.dart`) stores only derived numeric DSP features locally if a manual `trace_on` marker file is created on-device.
- **Identifiers & Telemetry Collected:**
  - `device_id`: random UUID v4 stored in SharedPreferences (`supabase_service.dart:194-203`) — **not** hardware `ANDROID_ID` or MAC, persists until app uninstall/clear.
  - `device_avatar_uuid`: separate UUID v4 hashed to 6 hex chars broadcast on LAN/BLE (`device_avatar.dart:16-92`).
  - Hardware metadata: `device_model`, `manufacturer`, `os_version`, `api_level`, `cpu_score`, `refresh_rate`, `wifi_aware`.
  - Optional user text: `feedback.contact` (email/handle), `feedback.message`, `beta_testers` metadata.
  - PostHog EU (`https://eu.i.posthog.com`): `session_id`, event counts, plus SDK GeoIP derived from client IP.

---

## 2. Critical Consent & GDPR Compliance Violations (P0)

1. **Supabase Telemetry Ignores User Opt-Out (`analytics_opt_in == false`):**
   - `VisualizerScreen` (`:1214`), `main.dart` (`:45`), `EventInfoScreen` (`:142`), and `ShowLog` upload `app_sessions`, `crash_reports`, `join_attempts`, and `show_logs` (tagged with persistent `device_id` + device model/OS) **unconditionally**, never checking `analyticsOptInProvider`.
   - Worse, `BetaTelemetryService.decideTier()` (`beta_telemetry_service.dart:36-38, 1189`) sets `heavy = _heavyEnabled && (anomalies.isNotEmpty || _sampled || _optIn)` with defaults `_heavyEnabled = true` and **`_samplePct = 100` (`_sampled = true`)** — uploading full `beta_dsp_log` + `beta_beat_events` for **100% of opted-out users**.
2. **`Analytics.setOptIn(bool)` Fails to Toggle PostHog SDK (`lib/core/analytics.dart:28-39`):**
   - `setOptIn(bool)` only updates Dart's `_optedIn` flag and **never calls `Posthog().optIn()` or `Posthog().optOut()`**.
   - Accepting telemetry on first launch leaves PostHog opted out for the entire first session; opting out later in Settings leaves PostHog lifecycle auto-capture running until process restart.
3. **No Automated GDPR Art. 17 Deletion & Zero Retention Policy:**
   - `home_pages.dart:865-877` acknowledges *"There is no server-side delete yet"* — tapping "Delete my data" only opens the Feedback form without exposing the user's `device_id` or wiping local identifiers.
   - `bootstrap.sql:1122-1148` only prunes ended sessions `<30 s` older than 1 hour. There is **no TTL/retention expiry** for `app_sessions`, `beta_dsp_log`, `beta_beat_events`, `crash_reports`, `feedback`, `join_attempts`, `show_logs`, or `show-logs` Storage objects.

---

## 3. Supabase Schema, RLS, Storage & Network Security Findings (P0)

*Note: Live database inspection via MCP failed with `Unauthorized` (`SUPABASE_ACCESS_TOKEN` unset). Findings below are verified directly from `supabase/*.sql` migrations and client/webapp source code.*

| # | Vulnerability / Gap | Exact Evidence | Risk & Impact |
|---|---|---|---|
| **S1** | **Unscoped `anon` writes (`USING (true)`)** | `20260914_anon_privileges.sql:67-88` | Every APK ships the `anon` key (`supabase_service.dart:24-25`) with no Supabase Auth. `anon` has `INSERT` + `UPDATE USING (true) WITH CHECK (true)` on `app_sessions`, `beta_dsp_log`, `beta_beat_events`, `beta_testers`, `show_logs` — any client can overwrite or corrupt any other user's session data. |
| **S2** | **`anon SELECT` exposes sensitive data & plaintext PINs** | `bootstrap.sql:416,1068-1079`, `20260914_anon_privileges.sql:52-53,124` | `anon` can `SELECT *` from `events` (exposing **plaintext `events.pin`**), `crash_reports` (stack traces + `device_id` + OS/model), `app_sessions`, `join_attempts`, `show_logs`, and all `org_*` tables. |
| **S3** | **Public `waitlist` email exposure (`landing/`)** | `landing/supabase-setup.sql` | Grants `anon` `FOR SELECT TO anon USING (true)` on `waitlist`, allowing anyone to dump every waitlist registrant's email address! |
| **S4** | **Unbounded `show-logs` Storage uploads** | `20260930_show_logs.sql:37-44` | Grants `anon` `INSERT` on `storage.objects` (`bucket_id = 'show-logs'`) with **no file-size limit, no MIME restriction, no path ownership check, and no rate limit** (DoS / storage cost abuse vector). Also omits explicit `GRANT INSERT, UPDATE ON public.show_logs TO anon`. |
| **S5** | **Unauthenticated Webapp `service_role` API** | `C:\Crowd\webapp\app\api\show-log\[sessionId]\route.ts:72-149` | Reads `show_logs` and Storage using `SUPABASE_SERVICE_ROLE_KEY` with zero auth/session check (only safe while strictly on localhost). |
| **S6** | **`bootstrap.sql` security regression drift** | `bootstrap.sql:1043-1106` | Still contains pre-hardening `app delete sessions`, `app select feedback`, `anon insert/update dsp_version_config` policies. Re-running `bootstrap.sql` on a fresh environment recreates patched vulnerabilities. |
| **S7** | **Privilege mismatch breaks `beta_testers` & `get_overview_stats`** | `20260914_anon_privileges.sql:99`, `supabase_service.dart:344-360`, `webapp_scale_show_quality_migration.sql:37` | Revoking `anon SELECT` on `beta_testers` breaks `ON CONFLICT DO UPDATE` upserts from the app and causes `SECURITY INVOKER` `get_overview_stats()` to fail with Postgres `42501`. |
| **S8** | **`exec_sql_audit` writable-CTE bypass risk** | `bootstrap.sql:72-86,111` | `SECURITY DEFINER` function checks only `like 'select%' or 'with%'` (writable CTE `WITH d AS (DELETE ...) SELECT` could mutate if ever granted). Currently mitigated by `REVOKE EXECUTE FROM public`. |
| **S9** | **Unauthenticated plaintext LAN UDP** | `binary_protocol.dart:103-114`, `visualizer_screen.dart:3560-3584` | All live packets use unauthenticated 7 B v1 framing (v2 `eventHash` framing is unused). Client pins `_allowedHostAddress` IP, but any device on the same venue Wi-Fi can spoof host IP and inject flashes/commands. |

---

## 4. Secrets Hygiene & Dependency Maintenance

- **Secrets verified protected in git:** `.env.local`, `dart_defines/`, `android/key.properties`, and keystores are gitignored and never audited for values.
- **Findings to remediate:**
  1. Untracked root file `posthog-setup-report.md` (line 17) contains a partial PostHog token prefix — remove this stale wizard file from disk.
  2. `tools/eval/pull_config.py:26` hardcodes the prod Supabase URL; `scripts/analyze_last_sessions.js`, `archive_old_versions.js`, `delete_archived.js` hardcode the paused old beta Supabase URL.
  3. **Unused dependency:** `image_picker: ^1.1.2` (`pubspec.yaml:52`) has 0 imports in `lib/`, adding unnecessary native permissions/Apple review risk and supply-chain surface.
  4. **Native crash blind spot:** Absence of Firebase Crashlytics / Sentry means native crashes and dependency-induced JNI/Swift faults go undetected until store reviews.
