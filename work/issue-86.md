# issue-86 — v1.0.0+151 Play Store Release & Startup Remote-Config Governance

- **Branch:** `release/v1.0.0` (branched off `main` after MS-11 `b751e7f`)
- **App Version:** `1.0.0+151` (semver reset to `1.0.0` for first public release per `GEMINI.md`; monotonic `versionCode = 151` > `150` for Android upgrades)

---

## 1. Critical Catch Solved Before Shipping `v1.0.0`

Live `dsp_config` row `10` in Supabase carried `min_app_version = '1.6.7'`.
Because `DspConfigV2.selectParams` checks `compareSemver(appVersion, minVer) >= 0`, a `1.0.0` APK would treat `1.0.0 < 1.6.7`, skip row `10`, and silently fall back to compile-time Dart defaults!

**Resolved (`2026-12-04`, see [issue-87.md](issue-87.md)):** Appended active row `11` (`min_app_version = '1.0.0'`, `240` keys, verified MS-07 runtime flags, MS-08 safety bounds) and deactivated row `10`. `python tools/eval/pull_config.py 1.0.0` verified `240 keys (v2 only)`. Also added bundled `assets/dsp_config_default.json` offline first-install fallback.

---

## 2. Supabase SQL Migrations (Run Once Before Release)

Paste and run the single consolidated idempotent SQL file in Supabase SQL Editor (`postgres` role):

- `supabase/20261204_all_pending_release_migrations.sql` (combines `20261128_stage4_rls_and_gdpr.sql`, `20261129_stage4_group_session_id.sql`, `landing/supabase-setup.sql`, and `SECURITY DEFINER` hardening for the webapp scale RPCs)

Then verify from repo root:
```bash
python tools/eval/pull_config.py 1.0.0
```
Expected: `v2 only` with complete params (`cfg_source_v2_only = 1`).

---

## 3. What Can Be Updated Live From Supabase (`dsp_config`) Without a New APK/AAB

On app cold start (`StartupCoordinator.refreshRemoteConfig`) and session start (`VisualizerScreen._fetchAndApplyRemoteConfig`), the app fetches `dsp_config` and persists `dsp_config_lkg_v1` locally:

| Area | Remote Keys (examples) | Reversible via `dsp_config`? |
|---|---|---|
| MusicalConductor & effects parity | `mc_enabled`, `se_audio_clock`, `show_fresh_analyzer`, `fe_torch_sync`, `fe_no_pulse_off` | Yes (flip `0 <-> 1` per flag) |
| Beat detection, silence, speech & cadence thresholds | `bd_*`, `bc_*`, `se_*`, `bl_*`, `cm_*`, `aa_*`, `dtn_*`, `brt_*`, `opg_*`, `toa_*`, `clar_*` (~235 keys) | Yes |
| Local WCAG safety bounds (within safe caps) | `fl_max_per_s` (`<= 3`), `fl_delta_l` (`<= 0.10`), `fe_min_toggle_gap_ms` (`>= 334`) | Can only tighten; `VisualSafetySeam` cannot be disabled remotely |
| Group clock sync & telemetry | `grid_sync_enabled`, `ts2_enabled`, `gs_state_sync`, `hgs_enabled`, `sync_tel_enabled`, `swq_enabled` | Yes |
| Health circuit breakers & discovery | `app_radio_breaker_enabled`, `app_radio_stall_ms`, `app_radio_breaker_cooldown_ms`, `app_radio_trip_threshold`, `app_home_anim_jank_guard`, `net_fast_discovery_enabled` | Yes |

**What still requires a Play Store app update:** new Dart/Kotlin/Swift code fixes, UI layout/screen changes, permission changes, or new assets.

---

## 4. Play Store Upload Keystore & `.aab` Build Checklist (Founder Local Machine)

1. Generate upload keystore once (keep outside repo, e.g. `C:\Users\<user>\crowd-upload-key.jks`, back it up safely):
   ```powershell
   keytool -genkey -v -keystore $HOME\crowd-upload-key.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create gitignored `android/key.properties`:
   ```properties
   storePassword=<YOUR_STORE_PASSWORD>
   keyPassword=<YOUR_KEY_PASSWORD>
   keyAlias=upload
   storeFile=C:\\Users\\<USER>\\crowd-upload-key.jks
   ```
3. Ensure `https://crowdapp.live/privacy` and `https://crowdapp.live/terms` are deployed live (`C:\Crowd\landing`) before Play Console submission.
4. Ensure `SENTRY_DSN` (MS-10 crash capture) is present in `dart_defines/prod.json` (or passed via `--dart-define=SENTRY_DSN=...`) if crash reporting is wanted in production (`build.gradle.kts` checks `SUPABASE_URL`, `SUPABASE_KEY`, `GIT_SHA`).
5. Build the signed Play Store bundle (`android/app/build.gradle.kts` enforces `key.properties` + `SUPABASE_URL`/`SUPABASE_KEY`/`GIT_SHA`):
   ```powershell
   $sha = (git rev-parse --short HEAD).Trim()
   flutter build appbundle --release --dart-define-from-file=dart_defines/prod.json --dart-define=GIT_SHA=$sha
   ```
