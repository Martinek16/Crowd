# CLEANUP — candidates

Built by the janitor agent (Phase 6). Nothing here is deleted before the archivist has the
`archive/pre-cleanup-<date>` tag on GitHub and the owner has approved the batch.

## Named by the owner before Phase 6 (2026-09-30)

| item | evidence | action |
|---|---|---|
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

## Done 2026-10-03 (issue-15, after tag `archive/pre-cleanup-2026-10-03` on GitHub)

| item | why |
|---|---|
| organizer stack, `GroupModeScreen`, `room_search` + 3 tests | unreachable since the UI redesign; owner: delete |
| `tools/step2_eval.py`, `tally.py`, `probe_table.sh`, `true_beat.py` | owner OK |
| other unreferenced tools/scripts, stray wav + session JSON, icon exports, `constants.dart` | zero references; list in `work/issue-15.md` |
| `node_modules/` | untracked (committed by accident in 3876e1f), now in `.gitignore` |
| `.claude/worktrees/reverent-wescoff` | already gone; `silly-jemison-3b4fc6` holds only `.claude-flow` metrics (no `.git`) — delete by hand |

## Still open (owner)

| item | evidence | action |
|---|---|---|
| `tools/results/` (1.1 GB, gitignored) | probe/golden outputs of 2026-09-22…28, read only by the four scripts above | DELETE (owner OK — local data, not in git) |
| `feat/bc-phase-levers` | 1 commit not in `infra/eval-system` (pre-lock kick weight, half-beat guard, dark); tag `archive/2026-10-01/feat/bc-phase-levers` | ASK |
| `_AudienceOverlay` + interaction receive path, ~218 `orgDash*` ARB keys × 9 | sender deleted in issue-15; files carry uncommitted work on `fix/group-connect` | DELETE after that lands |
| worktrees `C:/Crowd/crowd_dyn`, `crowd_ramp` (`feat/dynamics`, `feat/tempo-ramp`: 2 commits not in main each), `crowd-home-palette` (15 dirty files) | CLAUDE.md says one tree | ASK |
