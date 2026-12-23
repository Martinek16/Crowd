# issue-178: build 1.0.0+190 with the new engine on

Owner's task, 2026-12-23: one iOS build with everything of issue-174 to issue-177 switched on, and a
way back without a new build.

## What went in
- `claude/project-thread-x0nwa7` (issue-176, iPhone microphone) merged. `native_audio_fast_restart`
  stays 0: its Swift had never been compiled and it is not proven on a phone. It is not in the row;
  add it there to switch it on.
- Bundled config = the new row (below), minus logging and A/B keys.
- Milestone 3 (removing old code) is not part of this: the old engine is the way back.

## One row per build
`min_app_version` could not tell builds apart: every build is `1.0.0`, and the app dropped what
follows the plus. Build 188 knows `smc_enabled` and `ube_enabled` too, with the code of row 45 that was
taken back, so the new values must not reach it.

- From 190 on the app compares its build as a fourth number.
- The new row says `1.0.0.190`. Older builds compare that with `1.0.0`, find it higher and skip it
  (checked against the code of 54077b5, build 188).
- Settings saved by another build are ignored at the start. An update without internet would
  otherwise have run on row 53.
- `supabase/dsp_config_2026_12_23_build190_migration.sql`. Way back: the row off, 190 reads row 53.

- The review found one hole: a config write from an older checkout copies row 53 and appends it with a
  higher id, and 190 would have taken that. The app now prefers the row with the highest
  `min_app_version`, then the newest.
- Live since 2026-12-23: row 54, equal to the bundled config apart from the logging and A/B keys. Then row 55 (`native_audio_fast_restart` 1,
  issue-176) and row 56 (`fe_gap_keep_tempo` 1, issue-172; bench 78 of 78 tracks identical, so no
  proof of gain without a real dropout). Bundled config and fixture equal row 56. Way back:
  `active=false` on the newest row. Neither is proven on a phone.

## Native names (issue-174) checked
Model file, class name, config keys, event keys and method names agree between Dart, Swift, Kotlin,
the workflow and `pubspec.yaml`. The workflow only listed the compiled model before; it now also opens
the finished `.ipa` and fails if the model Swift asks for, or this commit's config, is not in it.

## Known when switched on
- The eval rule "no track more than 2 points down" is not met (see issue-175 and issue-177). The owner
  decided on the phone try.
- `workflow_dispatch` adds 4 pretend shows unless `demo_shows=false` is given.

## Checked (computer only)
Review by qa-specialist: PASS, its major point fixed as above (that fix has a test, no second review).
`tools/bench/phone_show.dart` on the four hard 188 shows with the shipped settings: forced changes
1 / 0 / 0 / 0 (15fa1819, 88033e02, afea40ae, 662ceed1), no brightness step in any.

## Fixed: no model reading lost the fast start
With `smc_enabled` the master clock's held start marked the fast start as done on the first frame.
If the master then gave up without a beat (no model reading), Basic had neither and blended at a
slow tempo, where build 188 cuts (`basic_blend_rule_test.dart`, 70 BPM, was red). Now the fast start
is only set aside and comes back. Bench: 77 of 78 tracks identical; `synth_song_9` changes its
phase from 4.2 s, one change more.
