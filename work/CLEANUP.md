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
