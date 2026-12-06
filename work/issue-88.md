# Issue 88 — Continuation Batch: `eval-compare` Gate, GDPR Ownership Guard, iOS Native DSP v2 Parity & Webapp Production Build

- **Branch:** `feat/release-readiness`
- **Date:** 2026-12-06

---

## Scope

1. **GDPR `delete_device_data` Ownership Guard (`supabase/20261204_all_pending_release_migrations.sql`, `20261128_stage4_rls_and_gdpr.sql`, `bootstrap.sql`):**
   - Enforces `coalesce(public.crowd_request_device_id(), '') = v_clean` when `v_caller_role in ('anon', 'authenticated')` (resolved via `request.jwt.claim.role` / `request.jwt.claims` / `current_setting('role', true)`) under `SECURITY DEFINER`, plus `grant execute ... to anon, authenticated, service_role`, blocking cross-device anonymous erasure while preserving `postgres` / `service_role` admin execution.
2. **Official `make eval-compare` Gate (`feat/release-readiness` vs `main`):**
   - Verified via `tools/eval/compare.py --branch feat/release-readiness --base main` (`main@b751e7f` vs `feat/release-readiness@40856c2`): **`Total 64.77 → 64.77 (+0.00) · PASS`**, `78/78` tracks at `+0.00`, `regressed_tracks: []`, `branch_deterministic: true`, `new_failed_tracks: []`.
3. **Stage 6 iOS Native DSP v2 Parity & Thread Safety (`ios/Runner/`, `lib/platform/channels/device_state_channel.dart`):**
   - `AudioReactivePlugin.swift`: sample-hop timebase (`fftSize * 1000 / currentSampleRate`), spectral whitening (`native_whitening_enabled`) & SuperFlux (`native_superflux_enabled`), Resonator Bank v2 (`nb_v2`, 71 candidates 60–200 BPM in 2-BPM steps, 400-slot ring, fractional `nbDelayed` interpolation, 3-period comb, `1.25×` winner hysteresis, `nativeSalience`, `bankBpm`, `bankConf`, `pllKickPhase`), octave stickiness (`native_octave_fix_enabled`, `native_octave_sticky_frames`), peak-held `onset`, clean stream `onCancel` teardown.
   - `BlePlugin.swift`: dedicated `peripheralQueue` serializing `iosHostCharValue` and `peripheralManager` reads/writes.
   - `DeviceStatePlugin.swift` + `DeviceStateChannel`: fixed `[String: Any?]` double-optional equality in `stateMapsEqual`; caught `MissingPluginException` across `isBatteryOptimized`, `requestBatteryExemption`, `hasDndPermission`, `requestDndAccess`.
4. **Control Center (`C:\Crowd\webapp`) Production `next build` & Logout UX:**
   - Added Sign out button in `AnalyticsSidebar.tsx` and verified `npm test`, `npx tsc --noEmit`, and `npm run build`.

## Verification

- **`eval-compare` (`feat/release-readiness@40856c2` vs `main@b751e7f`):** `Total 64.77 → 64.77 (+0.00) · PASS`, `78/78` tracks `+0.00`, `regressed_tracks: []`, `branch_deterministic: true`, `new_failed_tracks: []`.
- **`python .claude/hooks/verify.py --full` (`C:\Crowd\crowd`):**
  - `flutter analyze --no-pub`: `No issues found!`
  - `flutter test test`: `+2677 ~2: All tests passed!` (`verify: OK in 525 s`)
- **`C:\Crowd\webapp` (`npm test` / `tsc` / `next build`):**
  - `npm test`: `Test Files  22 passed (22)`, `Tests  135 passed (135)`
  - `npx tsc --noEmit`: exit `0`
  - `npm run build` (`next build`): exit `0` (`✓ Generating static pages (26/26)`, `ƒ Middleware 32.5 kB`)
- **QA & Technical Architect Re-Audit (`90c96b4a-90c0-4084-8df4-5159908d7db3`):** `PASS` (`0` blockers, `0` minors).
- **Unverified on Windows:** `ios/Runner/AudioReactivePlugin.swift`, `ios/Runner/BlePlugin.swift`, and `ios/Runner/DeviceStatePlugin.swift` cannot be compiled on Windows (requires macOS + Xcode); structural, type, brace-balance, and concurrency parity audited by reading.
