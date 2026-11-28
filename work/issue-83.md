# Issue 83 — MS-09: P0 Privacy Consent Enforcement, GDPR Erasure & Supabase RLS Hardening

- **Branch:** `feat/ms-09-privacy-consent-gdpr-rls`
- **Spec:** [`docs/design-blueprint/stage-4/ms-09-privacy-consent-gdpr-and-rls.md`](../docs/design-blueprint/stage-4/ms-09-privacy-consent-gdpr-and-rls.md)
- **Stage 4 Sequence:** **`MS-09` (active)** -> `MS-10` -> `MS-11`

## 1. Delivered Scope
1. **Strict Telemetry Opt-In Parity:**
   - `Analytics.setOptIn(bool)` now calls PostHog SDK `optIn()` / `optOut()`, plus `Analytics.resetIdentity()` for GDPR erasure.
   - `SupabaseService.setTelemetryOptIn(bool)` defaults OFF (`false`), gates all background telemetry/session/crash/join/show-log uploads, disables offline `SupabaseOutbox.flush()`, and calls `SupabaseOutbox.clear()` on opt-out so queued offline telemetry never leaks.
   - `fetchDspConfigV2`, `fetchRemoteConfig`, `fetchEvent`, `validateOrgUsername`, `verifyEventPin`, and explicit user `sendFeedback` remain operational when opted out.
2. **Real GDPR Art. 17 Device Erasure:**
   - Added `public.delete_device_data(p_device_id text)` `SECURITY DEFINER` Postgres RPC in `supabase/20261128_stage4_rls_and_gdpr.sql` + `supabase/bootstrap.sql`.
   - Added `SupabaseService.deleteAllDeviceData()`: deletes server rows first, then wipes local `device_id`, clears `SupabaseOutbox`, resets `analytics_opt_in = false`, and resets PostHog identity. Offline/RPC failure returns `false` cleanly (never fakes deletion).
   - Wired destructive matte `CrowdConfirm` dialog directly in `SettingsPage._requestDeletion` (`lib/features/home/widgets/home_pages.dart`) + 9/9 ARB locales.
3. **Hardened RLS & Safe Public Event Lookup (`supabase/20261128_stage4_rls_and_gdpr.sql`):**
   - Revokes broad `anon SELECT using (true)` on `events`, `crash_reports`, `feedback`, `join_attempts`, `beta_session_ratings`.
   - Scopes `app_sessions`, `beta_testers`, `beta_dsp_log`, `beta_beat_events`, and `show_logs` read/update access to `x-crowd-device-id` header (`public.crowd_request_device_id()`).
   - Exposes `public.lookup_event_public(p_code text)` (omitting `events.pin`) and `public.verify_event_pin(p_code text, p_pin text)` while maintaining `PGRST202` compatibility fallback in `fetchEvent` until live SQL migration runs.
   - Caps `show-logs` bucket (`2 MB`, `application/gzip`).
4. **Append-Only Config Writes (`tools/cfg_write.sh`):**
   - `set` now appends a new active `dsp_config` row (`POST`) before deactivating the prior row (`PATCH`), validating MS-08 safety bounds (`fl_max_per_s <= 3`, `fl_delta_l <= 0.10`, `fe_min_toggle_gap_ms >= 334`), paired with atomic `rollback`.
