# CLEANUP — candidates

Built by the janitor agent (Phase 6). Nothing here is deleted before the archivist has the
`archive/pre-cleanup-<date>` tag on GitHub and the owner has approved the batch.

## Named by the owner before Phase 6 (2026-09-30)

| item | evidence | action |
|---|---|---|
| `C:\Crowd\crowd` worktree (branch `feat/lighting-phase3-prep`, 1.6.7+87) | stale; the app line is `crowd_merge` (+102) | ASK |
| `supabase/20260928_bph_v2.sql`, `supabase/20260926_nb_v2.sql` | files exist, never applied to prod (`bph_*`, `nat_salience_*` are not columns) — FLAGS_AUDIT finding 3 | ASK — owner: do not apply |
| `se_min_gap_ms` (live 550) | read by nothing; only echoed into telemetry (`visualizer_screen.dart:1307`) — FLAGS_AUDIT finding 1 | ASK |
| in-canvas pulse branch: `se_pulse_gain` (live 0), `se_hold_pulse`, `pulse_cap`, `se_pulse_saturate`, `se_pulse_warmup_floor`, `_commitUnifiedPulse` | paints nothing at gain 0 — FLAGS_AUDIT finding 5, SPEC G6 | ASK |
| Storage object `show-logs/_selftest/anon_insert_check.jsonl` (25 B) | permission self-test of 2026-09-30; SQL cannot delete Storage objects, needs the Storage API with the service key | DELETE (owner) |
| `beta_beat_events` + the 7200-entry buffer in `BetaTelemetryService` | the show log carries every grid beat, lossless and uncapped; keep until the show log has run in the field | ASK |
| `dsp_version_config` table (frozen 2026-09-30) and `tools/cfg_copy_row.py` | the live config is `dsp_config` row 10; never drop — archive or leave | ASK |
| `tools/replay_show.dart`, `tools/native_sim.dart` | superseded on the eval path by `tools/eval/run_eval.dart` + `tools/jvm-harness`; replay_show skips the screen's noise gate | ASK |
| Kept show-log parts on the test phone (`/sdcard/Android/data/com.crowd.lightshow/files/show_logs/*/*.uploaded`) | written by device-test (`showlog_keep_local`), already uploaded | DELETE after each device-test review |

## Done 2026-10-01 (after tag `archive/pre-cleanup-2026-10-01` on GitHub)

| item | why |
|---|---|
| local branches `feat/lighting-phase0-diagnostics`, `-phase1-analysis`, `-phase2-safety`, `-swap-regularity` | fully contained in `infra/eval-system`; tags `archive/2026-10-01/<branch>` on GitHub |
| worktree `C:\Crowd\crowd_night` (1.5 GB, clean) | branch `feat/lighting-night` is on GitHub and contained in `infra/eval-system`; the branch itself is kept |

## Done 2026-12-09 (work/issue-93.md; local tag `archive/pre-cleanup-2026-12-09` on main 4306849)

| item | why |
|---|---|
| group A, local only: 75 corpus-eval output dirs in `eval/` (before 2026-12, not referenced, no phone recordings), `.dart_tool/flutter_build`, `build/`, `android/app/build`, `scratch/`, root logs | regenerable; 23.3 GB freed. Phone recordings (`device_*`, `dev_*`, `dab*`, `big_*`, `owner_*`), `eval/out`, `eval/device*`, `field`, `compare_main` and December dirs kept |
| 17 local branches merged into `main` (`feat/issue-46…49`, `fix/issue-42…45`, `feat/ms-09…11`, `release/v1.0.0`, …) | `git branch -d`; their commits are in `main` |
| group B, git: `node_modules/` out of git, `fix.py`, `append_test.py`, session json `1657f4d2-….json`, unreferenced `tool/` and `scripts/` files, `lib/common/constants.dart`, the four `tools/` readers below | nothing references them — list in work/issue-93.md |

## Still open (owner)

| item | evidence | action |
|---|---|---|
| `tools/results/` (1.1 GB, gitignored) | KEEP — holds the field phone traces `field_*.golden.jsonl` that `tools/eval` and `scripts/test_day.js` read (checked 2026-12-09; the earlier "read only by four scripts" was stale) | KEEP |
| `lib/audio/scheduled_cue_engine.dart` + test | issue-33 group-sync cue engine, used only by its own test | ASK |
| `docs/product-audit/`, `docs/design-blueprint/` (~42 files, 2026-11-27/28) | 0–2 references each | ASK — move to `archive/` or keep |
| `feat/room-telemetry` | merged into `main`, but `git branch -d` refuses (not merged into its upstream) | ASK |
| `.claude/worktrees/reverent-wescoff`, `silly-jemison-3b4fc6` | March/April; 13 and 11 uncommitted files | ASK — uncommitted work would be lost |
| `feat/bc-phase-levers` | 1 commit not in `infra/eval-system` (pre-lock kick weight, half-beat guard, dark); tag `archive/2026-10-01/feat/bc-phase-levers` | ASK |
