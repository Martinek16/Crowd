# issue-15 — Repo cleanup: unused, empty and obsolete files (owner 2026-10-03)

**Status:** on `chore/cleanup` (branched from `fix/group-connect` f7d5f75, because that branch
edits `org_dash_screen.dart`). Merge after `fix/group-connect`. Archive tag
`archive/pre-cleanup-2026-10-03` (f7d5f75) is on GitHub.

## Request

Find and delete files that are unused, empty or obsolete. The owner approved group A (sure),
left group B to the lead's judgement after re-checking, and chose to delete the organizer
stack that the UI redesign had disconnected.

## Method

Three read-only explorers (lib+test import graph reachable from `lib/main*.dart` + tools;
tools/scripts/root via `git grep` of basenames; supabase/docs/work/assets/.claude/native/corpus).
Every deleted path was re-grepped on this branch before `git rm`.

## Deleted

- Organizer stack (unreachable since `ce7e987` / `37f32d1`): `org_event/{my_events_screen,
  edit_event_sheet,org_event_repository,org_event}.dart`, `group_mode/{org_dash_screen,
  org_interaction,org_env_test,org_dash_preset}.dart`, `core/org_session_logger.dart`,
  `group_mode/{group_mode_screen,room_search}.dart` and their only tests
  (`org_dash_preset_test`, `room_search_test`, `demo_room_test`). ~9 600 lines.
- `lib/common/constants.dart` (no importer).
- tools: `step2_eval.py`, `tally.py`, `probe_table.sh`, `true_beat.py` (owner OK in CLEANUP.md),
  `test_day_labels.example.json`. tool: `goldens_in_click120_48k.wav` (11.5 MB generated),
  `make_splash_mark.py`, `ablate_tempo_dwell.dart`, `measure_latency_phase.dart`.
- scripts: `analyze_last_sessions.js`, `archive_old_versions.js`, `delete_archived.js`,
  `loudness_score_analysis.js`, `session_digest.js` (no reference anywhere).
- Root `1657f4d2-….json` (one session's telemetry dump).
- assets: `icons/white/` (30), all turquoise/transparent sizes except the two `icon_*_1024.png`
  that flutter_launcher_icons reads and `android_launcher_round_192x192.png` (home_pages);
  the 96 px round icon was only used by the org dash (removed from pubspec `assets:` too);
  `ilustrations/welcome.svg`.
- `node_modules/` untracked (committed by accident in 3876e1f) and added to `.gitignore`.
  The files stay on disk; `npm install` restores them for `scripts/*.js`.

## Kept on purpose

`dev.bat`, `prod.bat`, `devtools_options.yaml` (Flutter recommends tracking it),
`.claude/proven-config.json` (ruflo plugin state), `assets/privacy_policy.html` and the two
brand-kit HTML files (owner documents, use outside the app unknown), `tool/measure_explanatory_power.dart`
(cited in docs/lighting), all of `supabase/`, `android/`, `ios/`, `corpus/`, `docs/`.

## Follow-ups (not in this batch)

- `_AudienceOverlay` in `visualizer_screen.dart` and the interaction-packet receive path:
  nothing sends interactions any more. Also ~218 `orgDash*` keys × 9 locales in the ARB files.
  Both touch files with uncommitted work on `fix/group-connect`, so they wait for that.
- `image_picker` in pubspec: only `org_dash_screen.dart` imported it. Removing the dependency
  changes the native build (owner builds), so separate batch.
- `SettingsCategory` (`models.dart`, doc points at the deleted `OrgEventRepository`),
  `PendingApproval` / `_pendingApprovals` in `group_repository.dart`: no reader left.
- `PERFORMANCE.md` still names `org_dash_screen` as a UI-isolate cost (historical doc).
- `home_screen.dart:39` comment still names `GroupModeScreen.dispose()` (file has uncommitted work).
- Worktrees `crowd_dyn` / `crowd_ramp` (2 commits not in main each, 14 / 2 dirty files) and
  `crowd-home-palette` (15 dirty files): not touched — owner decides.
- `supabase/20260926_nb_v2.sql`, `20260928_bph_v2.sql`: still ASK in CLEANUP.md.

## Revert

`git revert <cleanup commit>` or check out files from tag `archive/pre-cleanup-2026-10-03`.
