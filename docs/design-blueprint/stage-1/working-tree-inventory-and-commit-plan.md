# Crowd — Working-Tree Inventory & Proposed Commit Plan

> **Status:** `READ-ONLY AUDIT COMPLETE — ZERO GIT STAGING OR COMMITS EXECUTED (Awaiting Founder Approval)`  
> **Audit Date:** `2026-11-26`  
> **Scope:** Complete classification of all pre-existing dirty/untracked files prior to opening any Stage 2 implementation branch or edits.

---

## 1. Executive Summary

- **Pre-existing dirty tracked files:** **37** (`git diff --numstat`)
- **Pre-existing untracked files:** **4** (`work/issue-72.md`, `work/issue-73.md`, `test/common/device_compatibility_test.dart`, `tools/eval/config/1.7.3.json`)
- **Session documentation artifacts (outside product source code):**
  - `docs/product-audit/` (`17` markdown files)
  - `docs/design-blueprint/` (`7` core markdown files + `docs/design-blueprint/stage-1/` files)
- **Hygiene & secret scan (`git diff`):** Passed — **0 secret patterns** (`phc_|eyJ|sbp_|sk-|postgres://`), **0 `TODO` / `FIXME`**, **0 `print(`** calls introduced. (Note: 3 existing files — `values-night/styles.xml`, `values/styles.xml`, and `join_shell.dart` — show CRLF-to-LF warnings in `git diff`.)
- **`BatteryOptimizationPrompt` check:** Verified across `lib/` and `android/` that `BatteryOptimizationPrompt` (`lib/features/visualizer/battery_optimization_prompt.dart` + `visualizer_screen.dart`) and `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (`AndroidManifest.xml:42`) have no runtime dependency from `AudioCaptureService` (`FOREGROUND_SERVICE_MICROPHONE`) or `WakelockPlus.enable()`, so removing them in Stage 2 (`MS-03`) is safe and reduces Play Store permission friction.

---

## 2. Classification of the 37 Modified + 4 Untracked Files

### Group A — Issue 72: Nearby/BLE Fast Discovery & Host Radio Warnings (`13` tracked + `1` untracked + shared hunks)

Verification recorded in `work/issue-72.md`: `verify.py OK 105s`, `+1117` tests, APK built (`1.7.3+150` `f250cf1-dirty`, `75.8 MB`), `BlePlugin.kt` compiled, `adversarial-reviewer` Round 2 `VERDICT: PASS`.

| Delta (`+ / -`) | Path | Role |
|---:|---|---|
| `+40 / -6` | `android/app/src/main/kotlin/com/crowd/lightshow/BlePlugin.kt` | Native BLE discovery/advertising adjustment |
| `+4 / -0` | `docs/ARCHITECTURE.md` | Architecture doc update |
| `+12 / -0` | `docs/CHANGELOG.md` | Changelog entry |
| `+1 / -0` | `docs/DSP_CONFIG.md` | Config doc update (`nfd`) |
| `+1 / -0` | `docs/FLAGS_AUDIT.md` | Flags audit entry |
| `+8 / -0` | `lib/core/app_health_diagnostics.dart` | Radio/health diagnostic fields |
| `+18 / -0` | `lib/features/group_mode/group_controller.dart` | Host radio warning state |
| `+40 / -1` | `lib/features/group_mode/group_repository.dart` | Discovery/radio handling |
| `+48 / -0` | `lib/features/home/home_nearby_controller.dart` | Fast discovery rescan scheduling |
| `+12 / -0` | `test/core/app_health_diagnostics_test.dart` | Diagnostics unit tests |
| `+97 / -0` | `test/features/group_mode/group_repository_test.dart` | Group repository unit tests |
| `+30 / -0` | `test/features/home/home_nearby_controller_test.dart` | Nearby controller unit tests |
| `+40 / -0` | `test/features/settings/setup_screen_test.dart` | `host radio warnings (issue-72)` test coverage |
| *(untracked)* | `work/issue-72.md` | Issue 72 worklog & verification record |

---

### Group B — Issue 73: Device Compatibility, Responsive Layout & Cutout Hardening (`20` tracked + `2` untracked + shared hunks)

Verification recorded in `work/issue-73.md`: `flutter analyze` 0 issues, `240` UI layout tests passed across `360x640..768x1024`, `adversarial-reviewer` `VERDICT: PASS`.

| Delta (`+ / -`) | Path | Role |
|---:|---|---|
| `+2 / -0` | `android/app/src/main/res/values-night-v31/styles.xml` | Edge-to-edge / cutout theme flag |
| `+2 / -0` | `android/app/src/main/res/values-night/styles.xml` | Edge-to-edge / cutout theme flag *(CRLF->LF warning)* |
| `+2 / -0` | `android/app/src/main/res/values-v31/styles.xml` | Edge-to-edge / cutout theme flag |
| `+2 / -0` | `android/app/src/main/res/values/styles.xml` | Edge-to-edge / cutout theme flag *(CRLF->LF warning)* |
| `+24 / -14` | `lib/app/app.dart` | Responsive text/viewport wrapper |
| `+4 / -1` | `lib/common/crowd_confirm.dart` | Scrollable/bounded confirm dialog |
| `+12 / -0` | `lib/common/crowd_tokens.dart` | Content/sheet max-width helpers |
| `+13 / -5` | `lib/features/group_mode/group_mode_screen.dart` | Width caps & safe inset spacing |
| `+79 / -60` | `lib/features/group_mode/join_shell.dart` | Responsive join modal layout *(CRLF->LF warning)* |
| `+12 / -5` | `lib/features/home/widgets/home_hero.dart` | Hero spacing/text scaling bounds |
| `+120 / -100` | `lib/features/home/widgets/home_pages.dart` | Responsive home pages & `homeMetrics` |
| `+119 / -94` | `lib/features/home/widgets/home_tiles.dart` | Responsive tiles & height guards |
| `+3 / -1` | `lib/features/settings/setup_cards.dart` | Card overflow guards |
| `+30 / -14` | `lib/features/startup/onboarding_sheet.dart` | Scrollable onboarding sheet bounds |
| `+3 / -1` | `lib/features/startup/startup_screen.dart` | Safe inset/height handling |
| `+57 / -35` | `lib/features/visualizer/audio_status_banner.dart` | Banner cutout & compact layout |
| `+3 / -1` | `lib/features/visualizer/battery_optimization_prompt.dart` | Sheet width/scroll guard |
| `+62 / -34` | `lib/features/visualizer/microphone_permission_view.dart` | Scrollable width-capped perm view |
| `+38 / -23` | `lib/features/visualizer/visualizer_intro_overlay.dart` | Intro overlay scroll/width bounds |
| `+44 / -0` | `test/features/home/home_metrics_test.dart` | Home responsive metrics tests |
| *(untracked)* | `test/common/device_compatibility_test.dart` | Cross-size device compatibility suite |
| *(untracked)* | `work/issue-73.md` | Issue 73 worklog & verification record |

---

### Group C — Shared Tracked Files (`3` files carrying distinct Issue 72 + Issue 73 hunks)

| Delta (`+ / -`) | Path | Issue 72 Hunks | Issue 73 Hunks |
|---:|---|---|---|
| `+195 / -63` | `lib/features/home/home_screen.dart` | `_rescanSchedule`, `_scheduleRescan`, `_refreshDiscovery`, tap-to-refresh discovery | `maxSheetWidth`, `maxContentWidth`, `homeMetrics`, safe insets |
| `+82 / -32` | `lib/features/settings/setup_screen.dart` | `networkWarnings` listener & footer warning card | `LayoutBuilder` bottom bar, scrollable width-capped sheets, QR cap |
| `+108 / -80` | `lib/features/visualizer/visualizer_screen.dart` | `remote_cfg.nfd` / `fastDiscoveryEnabled` wiring | Cutout `max(padding, viewPadding)` & overlay scroll/width caps |

---

### Group D — Release 1.7.3+150 Tracking (`1` tracked + `1` untracked)

| Delta (`+ / -`) | Path | Role |
|---:|---|---|
| `+1 / -1` | `pubspec.yaml` | Version bump `1.7.3+149 -> 1.7.3+150` |
| *(untracked)* | `tools/eval/config/1.7.3.json` | Eval snapshot for `1.7.3` config |

---

## 3. Baseline Test & Verification Status

Verified during this audit (before any Stage 2 edits):
- `flutter analyze --no-pub`: **No issues found!** (`0` errors, `0` warnings, `0` infos)
- Flutter test suites: **2,557 passed** (`1,157` in `test/common+core+features`, `1,400` passed with `2` pre-existing skips in `test/audio+app+domain+platform+timing+tool`)
- Webapp (`C:\Crowd\webapp`) Vitest: **21 files, 132/132 passed**

---

## 4. Proposed Commit Plan (Pending Founder Selection)

> **Rule:** `git add` and `git commit` will **not** run until the founder explicitly picks Option A or Option B (or requests an alternative).

### Option A — 4 Clean Logical Commits *(Recommended if clean `git bisect` between Issue 72 and Issue 73 matters)*

1. **Commit 1 — `fix(group-mode): issue-72 fast nearby/BLE discovery and host radio warnings`**
   - Files: all 13 Issue-72 tracked files + `work/issue-72.md` + Issue-72 hunks staged selectively via `git add -p` on `home_screen.dart`, `setup_screen.dart`, `visualizer_screen.dart`.
2. **Commit 2 — `fix(ui): issue-73 responsive layout, device compatibility and cutout safe areas`**
   - Files: all 20 Issue-73 tracked files + remaining Issue-73 hunks on the 3 shared files + `test/common/device_compatibility_test.dart` + `work/issue-73.md`.
3. **Commit 3 — `chore(release): bump build version to 1.7.3+150 and archive 1.7.3 eval config`**
   - Files: `pubspec.yaml`, `tools/eval/config/1.7.3.json`.
4. **Commit 4 — `docs(blueprint): add full product audit, design blueprint and stage-1 approved specs`**
   - Files: `docs/product-audit/`, `docs/design-blueprint/` (including `stage-1/`).

### Option B — 3 Commits *(Simpler, zero `git add -p` hunk splitting)*

1. **Commit 1 — `fix(mobile): issue-72 discovery/radio warnings, issue-73 responsive UI & 1.7.3+150 bump`**
   - Files: all 37 modified tracked files + 4 pre-existing untracked files (`work/issue-72.md`, `work/issue-73.md`, `device_compatibility_test.dart`, `tools/eval/config/1.7.3.json`).
2. **Commit 2 — `docs(audit): add Crowd ecosystem and technical product audit (00..16)`**
   - Files: `docs/product-audit/`.
3. **Commit 3 — `docs(blueprint): add product design blueprint and approved stage-1 package`**
   - Files: `docs/design-blueprint/`.

*(Note: Option B can also collapse Commits 2 & 3 into one `docs` commit if preferred. Option A keeps runtime history cleanly separated by issue.)*
