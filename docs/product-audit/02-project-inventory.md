# 02 — Project Inventory & Documentation Index

## 1. Ecosystem Component Inventory

| Component / Path | Purpose | Current Status | Main Technologies | Key Dependencies | Relationship to Ecosystem | Execution / Deploy Env | Importance |
|---|---|---|---|---|---|---|---|
| **`C:\Crowd\crowd`** | Core mobile app (Android + iOS) + eval + scripts | Active (`1.7.3+150`, dirty tree for Issues 72–73) | Flutter, Dart `^3.10.7`, Riverpod, Kotlin, Swift | `supabase_flutter`, `posthog_flutter`, `mobile_scanner`, `wakelock_plus`, `screen_brightness`, `flutter_displaymode`, `permission_handler`, unused `image_picker` | Produces shows, hosts/joins P2P sync, consumes `dsp_config`, uploads telemetry | Android APK/AAB (local `build_apk.sh`), iOS Xcode (unverified on Windows) | **Critical (Core Product)** |
| **`C:\Crowd\webapp`** | Internal observability, session timeline & DSP diagnostics platform | Active (13 commits, 12 ahead of origin, `132/132` Vitest green) | Next.js 15.1, React 19, TypeScript, Tailwind, Recharts, Vitest | `@supabase/supabase-js`, `@dnd-kit/*`, Node `zlib` (`gunzipSync`) | Reads Prod/Beta Supabase + `show-logs` Storage; writes `../params.json` for marketing studio | Localhost (`next dev` / `next start`); **no prod deploy or auth** | **Critical (QA & Ops Backbone)** |
| **`C:\Crowd\crowd\tools\eval` & `tools\jvm-harness`** | Offline DSP evaluation pipeline & Kotlin-on-JVM harness | Active (core loop works; **0/13 real tracks currently score**) | Python 3.12, Dart CLI, Kotlin/Gradle JVM, `beat_this` + HPSS reference | `tools/corpus/.venv`, Android Studio JBR, `corpus/` WAVs | Validates DSP/visual changes against `docs/SPEC.md` | Local Windows dev machine (not in GitHub CI) | **Critical (DSP Quality Gate)** |
| **`C:\Crowd\crowd\supabase`** | Database schema, RLS policies, RPCs & migrations | Active (`144` SQL files; live DB unreachable via MCP without token) | PostgreSQL, Supabase Storage, `pg_cron` | Supabase Prod (`imnamasuyayjhpnujrdj`) + paused old Beta project | Stores sessions, telemetry, `show-logs`, crash reports, `dsp_config` | Supabase Cloud | **Critical (Backend & Config)** |
| **`C:\Crowd\landing`** | Public marketing landing page & organizer waitlist | Static prototype (`index.html`, `waitlist.html`, `style.css`, `script.js`, `video.mp4`, `supabase-setup.sql`) | HTML/CSS/JS, Supabase JS CDN | Supabase `waitlist` table (`supabase-setup.sql`) | Linked from app (`crowdapp.live`), QR fallback URL (`crowdapp.live/join/...`), waitlist capture | Static web hosting (deployment target not in repo) | **High (Launch & Legal URLs)** |
| **`C:\Crowd\marketing`** | Social media content studio instructions (`CLAUDE.md`, `Crowd Brand Kit.html`) | Auxiliary / partial (`remotion/` and `skills/canvas_image.py` referenced in doc are not present in `C:\Crowd\`) | Remotion (referenced), HTML Brand Kit | Webapp local API routes (`/api/params`, `/api/manifest`, `/api/social-stats`) | Content workflow for `@crowdapp.live` | Local manual workflow | **Low (Marketing Ops)** |
| **`C:\Crowd\data`** | Archived historical beta DB dumps (`pre_1.0.3`, `upto_1.1.6`) + export tool | Static archive (~230 MB unzipped JSON + ZIPs) | Node `pg`, JSON dumps | None at runtime | Historical baseline data | Local disk archive | **Low (Reference Archive)** |
| **`C:\Crowd\crowd_merge`** | Temporary consolidation directory from 2026-10-01 | **Empty directory** | N/A | N/A | Legacy artifact of Oct 1 repo merge | Local disk | **None (Obsolete)** |
| **`C:\Crowd\crowd\.claude` & `.github`** | AI dev system (18 agents, 9 skills, 3 hooks) + PR CI workflow | Active (`health.py`: 1 fail, 1 warn; `ci.yml` on PR) | Python 3.12, Bash, GitHub Actions (`flutter-action@v2`) | `graphify`, PyYAML, Dart/Flutter SDK | Guides AI coding + runs PR `analyze` & `test` | Local dev + GitHub Actions | **Medium (Dev Productivity)** |

---

## 2. Obsolete, Duplicated, Experimental & Cluttered Assets (Do Not Delete Yet — Audit List)

*Per audit rule 4, nothing was deleted. The following items add noise, confusion, or security/repo bloat and are candidates for staged cleanup:*

### A. Dead or Unreachable Application Code (`C:\Crowd\crowd`)
- `lib/features/startup/startup_screen.dart:218-329` (`StartupScreen` widget has 0 callers; only `StartupCoordinator` & `CrowdMarkPainter` are used).
- `lib/features/group_mode/group_mode_screen.dart` (0 callers — broke manual 6-char code join).
- `lib/audio/scheduled_cue_engine.dart` (207 lines, 0 production imports; only unit-tested).
- `lib/performance/` (all 4 files: `device_profiler.dart`, `performance_manager.dart`, `performance_metrics.dart`, `runtime_monitor.dart` — 0 callers).
- `org_event` remnants: `lib/core/supabase_service.dart` (`org_events`, `org_sessions`, `org_session_logs`, `org_users`, `getOrgUsername`, `fetchEvent`), `lib/core/analytics.dart` (6 dead methods: `identifyUser`, `screen`, `ad*`, `orgEvent*`), and **206 orphan ARB keys** across 8 of 9 locale files.
- `pubspec.yaml:52`: `image_picker: ^1.1.2` (0 imports anywhere in `lib/`).
- `lib/audio/grid_engine.dart` (1,932 L) + `grid_shadow.dart` + `grid_trace.dart`: experimental shadow-only engine (`draws nothing`).
- `BinaryPacket` v2 16-byte `'CRWD'` framing (`binary_protocol.dart`): tested, 0 callers pass `v2Framing: true`.

### B. Workspace & Repo Clutter
- **Tracked stray root files in `crowd/`:** `append_test.py` (2.9 KB), `fix.py` (3.7 KB), `1657f4d2-121b-4cde-b199-f35994db6b97.json` (187 KB raw session dump), `PERFORMANCE.md` (30 KB stale 1.6.3 doc referencing deleted `org_dash_screen.dart`).
- **Untracked disk bloat in `crowd/`:** `scratch/` (220 files, **71.55 MB**), `tools/results/` (111+ trace/jsonl files), `.claude-flow/` (1,252 files, **10.97 MB**), `.swarm/` (**13.22 MB**), `ruvector.db` (1.59 MB), `.agents/plugins/egm/` (611 KB), `.claude/worktrees/silly-jemison-3b4fc6/`, `archive/claude_config_backup_2026-08-14.tar.gz` (7.58 MB), `flutter_01.log`, `grep.exe.stackdump`, `posthog-setup-report.md` (exposes partial PostHog key prefix at line 17), `.posthog-events.json`.
- **Legacy scripts in `crowd/scripts/`:** `analyze_last_sessions.js`, `archive_old_versions.js`, `delete_archived.js` (hardcode paused old beta URL `opgnspbhyatctxbtwpkx.supabase.co` and missing path).
- **Legacy tools in `crowd/tools/` & `tool/`:** `native_sim.dart`, `replay_show.dart`, `replay_clock.dart`, `run_golden.sh`, `run_field_trace.sh`, `run_probe.sh`, `probe_table.sh`, `cfg_copy_row.py`, `pull_live_cfg.sh`, and one-off scripts in `tool/`.
- **Webapp / Landing remnants:** `webapp/.claude/` + `.claude-flow/` + `.swarm/` (generic Ruflo template agents unrelated to Crowd); `webapp/app/api/params|manifest|social-stats` (for `marketing/` studio); `landing/script.js` (line 2 still says `Surf & Turf - Landing Page JavaScript`!).

---

## 3. Documentation Index & Contradiction Analysis

| Document | Location | Last Version / Date | Status | Verified Contradictions & Gaps |
|---|---|---|---|---|
| `CLAUDE.md` / `GEMINI.md` | `C:\Crowd\crowd\` | `2026-10-01` / `2026-11-11` | **Current (with minor drift)** | Says `lib/audio/` has `~50` modules (actual: **80**) and `flutter test` has `2087` tests (actual: **2,557** passed, 2 skipped). |
| `docs/SPEC.md` | `crowd/docs/` | `2026-09-30` (`1.6.7+102`) | **Current Target Spec** | Owner-frozen target rules R1–R7. Known Gaps table (G1–G11) still lists `1.6.7+102`; live `1.7.3` still fails G1, G3/G11, G4, G5, G8, G9, G10. |
| `docs/ARCHITECTURE.md` | `crowd/docs/` | Modified `2026-11-25`, header says `1.6.7+102` | **Partially Stale** | Claims `ScheduledCueEngine` times group mode (0 callers); claims BarCadence stride is BPM-based (live `bl_prefer_stride_2=1` overrides); line 102 text is corrupted; omits 27 of 80 `lib/audio/` files; §8 claims `org_dash` exists. |
| `docs/CHANGELOG.md` | `crowd/docs/` | `2026-11-25` (`1.7.3+150`) | **Current (bloated 421 KB)** | Line 27 claims `prod.bat` is never committed, yet `prod.bat` exists in repo root. |
| `docs/ab_flags.md` | `crowd/docs/` | `2026-11-25` (128 KB) | **Current (bloated)** | Intro/SQL tail still references frozen `dsp_version_config`. |
| `docs/DSP_CONFIG.md` | `crowd/docs/` | `2026-11-25`, header `1.6.7` | **Partially Stale** | Line 28 states `dsp_frame_ms` is "Not implemented yet" while `dsp_only_ms` already ships on Android & uploads in `supabase_service.dart:955`. |
| `docs/FLAGS_AUDIT.md` | `crowd/docs/` | `2026-11-25`, header `1.6.7+102` | **Partially Stale** | Marks `bank_veto` NEVER-ENABLED (live ON in `1.7.3.json`); omits 1.6.8–1.7.3 keys; §"What live means" describes old 2-table merge. |
| `docs/DSP_MODULES.md` | `crowd/docs/` | `2026-11-09` (`1.4.7`) | **Stale** | Header admits missing 13+ modules; marks Sector 3 (`acr`/`mmc`/`drop_rec`) dark (now live ON); claims `test/audio/` has 44 files (actual: 92). |
| `docs/UI_INVENTORY.md` | `crowd/docs/` | `2026-10-11` (`1.6.7+81`) | **Stale** | Pre-2026-10 UI redesign; references deleted `SettingsScreen`, `GroupSettingsScreen`. |
| `docs/README.md` | `crowd/docs/` | `2026-10-01` | **Partially Stale** | Omits `UI_INVENTORY.md` and `test_day.md`. |
| `docs/lighting/*` (6 files) | `crowd/docs/lighting/` | `2026-10-01` (`1.5.x`) | **Historical Archive** | 409 KB of pre-1.6 specs occupying 35% of `docs/`. |
| `.claude/AI_DEV_SYSTEM.md` | `crowd/.claude/` | `2026-10-01` | **Partially Stale** | Line 107 falsely states *"No CI: `.github/` does not exist"* (`.github/workflows/ci.yml` exists); omits `test-campaign` skill. |
| `work/CLEANUP.md` & `issue-1..73` | `crowd/work/` | `2026-10-01` / `2026-11-25` | **Active Log** | Almost none of `CLEANUP.md`'s 14 backlog items have been executed; `issue-72.md` & `issue-73.md` are uncommitted. |
| `CROWD.md`, `NACRT_LANSIRANJE.md`, `SISTEM_VODENJA.md` | `C:\Crowd\` | `2026-04` / `2026-07` | **Outdated Strategy Docs** | Written in July 2026 pre-redesign (references August 2026 Play launch deadline and `Cowork`/Remotion pipeline); goals remain relevant, timeline superseded. |
| `C:\Crowd\webapp\CLAUDE.md` | `C:\Crowd\webapp\` | Unknown | **Misleading / Template** | Generic `Ruflo` boilerplate referencing non-existent `/src`, `/tests`, `npm run build && npm test`. |

### Undocumented Critical Areas
No documentation currently exists for:
1. **Production Deployment & Rollback Runbook** (Supabase prod/beta promotion, webapp hosting, DNS/SSL for `crowdapp.live`).
2. **Incident Response & On-Call Triage** (handling fleet config regressions, Supabase outages, PostHog/crash spikes).
3. **GDPR Data Map & Retention Policy** (table-by-table PII/device-ID inventory, deletion workflow, Data Safety form mapping).
4. **iOS Parity & Release Build Procedure** (signing, entitlements, CoreAudio tap differences, TestFlight checklist).
5. **Verified Group Scale Envelope** (empirical multi-device capacity limits across Wi-Fi/NAN/Hotspot).
