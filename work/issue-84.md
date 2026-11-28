# Issue 84 — MS-10: Play Store Release Guard, SDK-Accurate Permissions & Calm Error Surface

- **Stage / Milestone:** Stage 4 (`MS-10`, see [ms-10-play-store-release-crash-and-error-ux.md](../docs/design-blueprint/stage-4/ms-10-play-store-release-crash-and-error-ux.md))
- **Status:** In progress on `feat/ms-10-play-store-release-crash-error-ux`

## Scope
1. **Opt-in native crash & ANR capture (`lib/core/crash_reporter.dart`):**
   - Integrates `sentry_flutter` (EU DSN via `--dart-define=SENTRY_DSN=...`) gated on `analytics_opt_in == true && !kDebugMode`, with dynamic `setOptIn(false)` closing Sentry immediately and GDPR deletion parity.
   - Attaches non-PII `release`, `dist` (`git_sha`), `app_version`, `app_build`, `role`, and `session_id`; `sendDefaultPii = false`.
2. **Play Store Release Signing Guard & ProGuard (`android/app/build.gradle.kts`, `android/app/proguard-rules.pro`):**
   - Refuses `bundleRelease` (or `*Release` with `REQUIRE_RELEASE_SIGNING=true`) without a valid `android/key.properties` and keystore file, while keeping local sideload `assembleRelease` working.
   - Keeps explicit native plugin classes, `SourceFile`/`LineNumberTable`, and `io.sentry.**` rules for R8.
3. **SDK-Accurate JIT Permissions (`lib/core/permissions_service.dart`):**
   - API >= 33 requests `NEARBY_WIFI_DEVICES` + BLE without `ACCESS_FINE_LOCATION`; API 31–32 requests `ACCESS_FINE_LOCATION` + BLE; API <= 30 requests `ACCESS_FINE_LOCATION`. Solo mode requests neither camera nor Nearby/BLE.
4. **Warm Signal Calm Error Surface (`lib/common/crowd_error_surface.dart`, `lib/main.dart`, 9 locales):**
   - Replaces raw `Colors.red.shade900` `'An error occurred'` `ErrorWidget.builder` with matte `CrowdErrorSurface` using `CrowdTokens`, 9-locale copy, standalone fallback when built above `MaterialApp`, and release redaction of raw stack/exception details.
