# Issue 97 — Repository cleanup, group B

_Renumbered from issue-93 on 2026-12-10 (consolidation): issue-93 is the dev-system issue. Commit 27bbb19 still says issue-93._

## Context
Cleanup analysis of 2026-12-09 (owner asked to drop empty, stale and unneeded files). Group A
(untracked, local only) was done the same day: 75 regenerable corpus-eval output dirs in `eval/`,
`.dart_tool/flutter_build`, `build/`, `android/app/build`, `scratch/`, root logs — 23.3 GB freed;
17 local branches already merged into `main` deleted with `git branch -d`. Phone recordings in
`eval/` (`device_*`, `dev_*`, `dab*`, `big_*`, `owner_*`) and `tools/results/` were kept.

Group B removes tracked files that nothing references.

## Changes
1. `node_modules/` (139 files of the `pg` package) out of git, added to `.gitignore`. The files
   stay on disk; `scripts/db.js`, `baseline.js`, `test_day.js` still work (`npm install` restores
   them from `package.json` / `package-lock.json`).
2. One-off patch scripts `fix.py`, `append_test.py` (2026-10-10, `bc_phase_anchor`; their edits
   are in `beat_clock.dart` and its test).
3. `1657f4d2-121b-4cde-b199-f35994db6b97.json` — one session export committed by accident
   with 168db03.
4. `tool/ablate_tempo_dwell.dart`, `tool/measure_latency_phase.dart`,
   `tool/goldens_in_click120_48k.wav` (11 MB) — unreferenced one-off measurements.
5. `scripts/loudness_score_analysis.js`, `scripts/session_digest.js` — July, unreferenced.
6. `lib/common/constants.dart` (`AppConstants`) — imported by nothing in `lib/` or `test/`.
7. `tools/step2_eval.py`, `tools/tally.py`, `tools/probe_table.sh`, `tools/true_beat.py` —
   owner OK in `work/CLEANUP.md`.

Kept on purpose: `dev.bat` / `prod.bat` (owner's `flutter run` helpers), `tool/make_splash_mark.py`
(regenerates the splash assets), `lib/audio/scheduled_cue_engine.dart` (issue-33 group-sync code,
only its test uses it — owner decision), `docs/product-audit/`, `docs/design-blueprint/`.
`tools/results/` is NOT deleted: it holds the field phone traces `field_*.golden.jsonl` that
`tools/eval` (README) and `scripts/test_day.js` read — the CLEANUP.md note was stale.

No app behaviour, config or DSP change. Eval gate not applicable.

## Revert
`git revert <commit>` restores every file, `node_modules/` included.
