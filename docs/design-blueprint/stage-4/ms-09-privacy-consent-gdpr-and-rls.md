# MS-09 — P0 Privacy Consent Enforcement, GDPR Erasure & Supabase RLS Hardening

> **Status:** `APPROVED (2026-11-28) — Active Milestone`  
> **Stage & Domain:** Stage 4 (Stability, Privacy & Store Compliance) · P0 Security & Privacy

---

## 1. Current State & Exact Code Locations (Verified Facts)

1. **`Analytics.setOptIn(false)` does not update PostHog SDK (`lib/core/analytics.dart:39`):**
   - `init()` configures `..optOut = kDebugMode || !optIn` (`:35`), yet `setOptIn(bool value)` (`:39`) only mutates `_optedIn = value` without calling `await Posthog().optIn()` / `await Posthog().optOut()`.
   - When a user toggles opt-out in Settings (`lib/features/home/widgets/home_pages.dart:574-598`), `PosthogObserver` (`lib/app/app.dart:398`) and queued PostHog SDK lifecycle events lack explicit SDK-level `optOut()`.
2. **`SupabaseService` has zero opt-in gate (`lib/core/supabase_service.dart:60, 385, 450, 492, 635, 742, 763, 791, 832, 867, 1109`):**
   - `SupabaseService.init()` unconditionally calls `flushOutbox()` (`:60`).
   - Telemetry writers (`sendCrashReport`, `sendJoinAttempt`, `insertAppSession`, `updateAppSession`, `uploadShowLogPart`, `upsertShowLog`, `patchAppSessionProgress`, `patchSessionBattery`, `sendBetaDspBatch`, `sendBeatEvents`) upload device metadata, network timing, and crash traces regardless of `analytics_opt_in == false`.
   - Functional reads (`fetchRemoteConfig`, `fetchDspConfigV2`, `fetchEvent`, `validateOrgUsername`) and user-initiated feedback (`sendFeedback`) must still work while opted out.
3. **Settings "Delete my data" only opens Feedback (`lib/features/home/widgets/home_pages.dart:667-679`):**
   - `_requestDeletion()` shows a dialog and pushes `HomePage.feedback` instead of erasing device rows on the server and wiping local identifiers (`device_id`, `supabase_outbox`, cached org/beta state, PostHog identity).
4. **Overly permissive `anon` RLS policies (`supabase/bootstrap.sql:1050-1195`):**
   - `anon SELECT using (true)` is granted on sensitive tables (`crash_reports`, `feedback`, `join_attempts`, `events` including the `pin` column, `app_sessions`, `beta_dsp_log`, `beta_beat_events`, `beta_testers`, `beta_session_ratings`, `show_logs`).
   - `show-logs` Storage bucket allows arbitrary `anon` inserts (`bootstrap.sql:1191-1194`) with no object size limit or MIME check.
5. **`tools/cfg_write.sh set` mutates live `dsp_config` rows in place (`tools/cfg_write.sh:80-110`):**
   - `PATCH /rest/v1/dsp_config?id=eq.$id` overwrites `params` directly with no immutable audit trail or one-command rollback.

---

## 2. Target Architecture

1. **Strict Opt-In Gate Across ALL Telemetry Sinks:**
   - Extend `Analytics.setOptIn(bool value)` to call `Posthog().optIn()` / `Posthog().optOut()` (and flush/reset queued IDs cleanly on opt-out).
   - Add `SupabaseService.setTelemetryOptIn(bool value)` synchronized at bootstrap (`lib/main.dart`) and whenever `analytics_opt_in` changes in `home_screen.dart` / `home_pages.dart`.
   - When `_telemetryOptIn == false`:
     - All background telemetry uploads (`insertAppSession`, `updateAppSession`, `patch*`, `sendCrashReport`, `sendJoinAttempt`, `sendBetaDspBatch`, `sendBeatEvents`, `sendSessionRating`, `uploadShowLogPart`, `upsertShowLog`, `upsertBetaTester`) immediately return as no-ops and do **not** enqueue into `SupabaseOutbox`.
     - Remote DSP config reads (`fetchDspConfigV2`, `fetchRemoteConfig`), organizer authentication/lookup, and explicit user-submitted `sendFeedback` continue working uninterrupted.
     - Opting out also clears any queued telemetry files in `SupabaseOutbox`.
2. **Real GDPR Art. 17 Device Erasure (`delete_device_data` RPC + Local Wipe):**
   - New migration `supabase/20261128_stage4_rls_and_gdpr.sql`:
     - `public.delete_device_data(p_device_id text) returns jsonb` (`SECURITY DEFINER`, `GRANT EXECUTE TO anon`, validated non-empty UUID format) deletes rows owned by `p_device_id` across `beta_testers`, `beta_session_ratings`, `beta_beat_events`, `beta_dsp_log`, `join_attempts`, `feedback`, `crash_reports`, `app_sessions`, and nulls/deletes matching `show_logs` session indices.
   - `SupabaseService.deleteAllDeviceData()`: invokes `rpc('delete_device_data', params: {'p_device_id': deviceId})`, clears `SupabaseOutbox`, rotates/removes `device_id` in `SharedPreferences`, clears `_deviceId`, resets opt-in to `false`, calls `Posthog().reset()` + `Posthog().optOut()`.
   - UI (`lib/features/home/widgets/home_pages.dart`): keep one concise matte `CrowdConfirm` destructive sheet (one clear sentence explaining permanent erasure of local ID + anonymous session/crash logs; zero AI filler text; error snackbar on offline failure with retry).
3. **Hardened RLS & Safe Public Event Lookup (`supabase/20261128_stage4_rls_and_gdpr.sql`):**
   - Replace `anon SELECT using (true)` on `crash_reports`, `feedback`, `join_attempts`, `events`, `beta_testers`, `beta_session_ratings`, `beta_dsp_log`, `beta_beat_events`, `app_sessions`, `show_logs` with least-privilege policies:
     - `crash_reports`, `feedback`, `join_attempts`, `beta_session_ratings`: `INSERT` only for `anon`; **no `anon SELECT`** (admin dashboards query via `service_role` or authenticated internal role).
     - `app_sessions`, `beta_dsp_log`, `beta_beat_events`, `show_logs`: remove broad public `SELECT`; scoped write policies (or `SECURITY DEFINER` upsert RPCs for `app_sessions` / `show_logs` so clients never need broad `SELECT` to satisfy `Prefer: resolution=merge-duplicates`).
     - `events`: revoke direct `anon SELECT` so `events.pin` is never queryable; expose `public.lookup_event_public(p_code text)` `SECURITY DEFINER` RPC returning only `(code, name, scheduled_start, palette, effect, holding_style, is_active)` without `pin`, plus `public.verify_event_pin(p_code text, p_pin text) returns boolean` for organizer check.
     - `storage.objects` (`show-logs`): enforce `bucket_id = 'show-logs'`, path length bounds, max file size (`<= 2 MB`), and gzip MIME / extension check.
   - Update `SupabaseService.fetchEvent` and client telemetry writers to match hardened RPC/upsert contracts cleanly.
4. **Append-Only Config Writes (`tools/cfg_write.sh`):**
   - Update `cfg_write.sh set` to insert a new versioned row (copying active params, bumping/recording lineage) instead of mutating in place, and add `cfg_write.sh rollback` to reactivate the prior row cleanly.

---

## 3. Android & iOS Impact (D2 Check)

- 100% shared Dart privacy state (`SupabaseService`, `Analytics`, `SettingsPage`) and server-side Postgres/RLS (`supabase/*`). Zero Android/iOS native drift.
- Keeping `Posthog().optOut()` guarantees IDFV/session suppression on iOS just as cleanly as AdvertisingId suppression on Android.

---

## 4. Invariants & Acceptance Criteria

- **Invariants:**
  - When `analytics_opt_in == false`, **zero** outbound telemetry or crash/session packets leave the device across `Analytics`, `SupabaseService`, and `SupabaseOutbox`.
  - `events.pin`, `crash_reports`, `feedback`, and arbitrary session rows return `0 rows` or `permission denied` to unauthenticated `anon` `SELECT` queries.
  - GDPR deletion never fails silently: server RPC failure leaves an honest error banner instead of faking success.
- **Exit Criteria:**
  1. Unit tests verify `Analytics` + `SupabaseService` + `SupabaseOutbox` drop/skip all telemetry when opted out while preserving `fetchDspConfigV2`, `fetchEvent`, and `sendFeedback`.
  2. Unit test verifies `deleteAllDeviceData()` clears local `device_id`, `analytics_opt_in`, and outbox files on RPC success and preserves local retry state on RPC failure.
  3. Live Supabase verification (post-migration) proves `anon SELECT` returns `401/403/empty` on `events`, `crash_reports`, `feedback`, `app_sessions`; `lookup_event_public` omits `pin`; `delete_device_data` removes test device records cleanly.
  4. `python .claude/hooks/verify.py` and `flutter analyze --no-pub` pass with `0` issues.
