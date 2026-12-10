# issue-101 — Release blockers before 1.0.0 (org_* lock, Sentry DSN, dead onboarding strings)

## Problem
Backend readiness check (2026-12-10) found three blockers for the public release:
1. `org_*` tables in production: RLS on, but every policy is `using (true)` for anon and anon
   still holds all table privileges (`20260914_anon_privileges.sql` was never applied there).
   Anyone with the anon key (inside every APK) can read, change and delete them.
2. `dart_defines/prod.json` has no `SENTRY_DSN`, so `CrashReporter` never starts in release.
   No DSN exists in any local config (`dev.json`, `.env.local`, webapp `.env.local`).
3. Nine `onboarding*` ARB keys stayed behind after the first-launch screens were removed
   (issue-92 / PR #3). No code uses them.

## Who uses org_* (checked 2026-12-10)
- All five tables hold 0 rows; no view or public function reads them.
- Mobile app: only `SupabaseService.validateOrgUsername` (no caller) — fails closed.
- Webapp: no code path; it uses the service-role key anyway.

## Change
- `supabase/20261210_lock_org_tables.sql`: drop the permissive org policies, revoke all from
  anon/authenticated, keep RLS on, service_role keeps access. Rollback in the file.
  Applied to production 2026-12-10 with the owner's OK (verified: no anon/authenticated
  grant and no policy left on org_*).
- Sentry: no change. Crash reporting stays off on purpose for now (owner, 2026-12-10: no
  external services yet); `CrashReporter` is inert without `SENTRY_DSN`.
- `lib/l10n`: the nine `onboarding*` keys removed from all 9 ARBs and the generated
  `app_localizations*.dart` (same output as `flutter gen-l10n`).

## Owner to-do
- Later, if wanted: Sentry project (EU, Flutter), DSN from Project Settings > Client Keys
  into `dart_defines/prod.json` as `SENTRY_DSN`. Supabase Pro (backups) is paid; not now.

## Anon privilege audit (2026-12-10)
- Every telemetry table already has scoped RLS (stage-4) and no table has a DELETE policy, so
  the broad anon GRANTs are not reachable through PostgREST; all views are security_invoker.
- `20260928_anon_dsp_version_config_readonly.sql` was not applied: anyone could overwrite
  `dsp_version_config`. Applied 2026-12-10 with the owner's OK (anon: SELECT only).
- `20260914_anon_privileges.sql` must NOT be applied as written: it grants nothing on
  `show_logs` (show-log upload would stop) and revokes INSERT on `waitlist` (website signups).

## Not in scope, noted
- anon still holds INSERT/UPDATE/DELETE/TRUNCATE on every other public table in production;
  RLS policies (stage-4) are what limits it today. `20260914_anon_privileges.sql` would close
  that but must be re-audited against current write paths before it is applied.
