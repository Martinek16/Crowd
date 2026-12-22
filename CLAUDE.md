# CLAUDE.md — Crowd

Flutter audio-reactive light-show app (Android + iOS). Phones become synchronized concert
lights: the mic listens, the DSP pipeline finds the beat, effects fire on it. Group mode syncs
phones over Wi-Fi Aware, with no internet. Version: read `pubspec.yaml`.

Crowd is a deliberately simple utility: no tuning UI for users, the mic stores nothing, all
tuning is fleet-side (remote config + telemetry).

## Rules

- Talk to the owner in Slovenian, very short, in everyday words: what is done, what is running,
  what is needed from the owner.
- Merges into `main`, live config writes and anything that deletes data need the owner's yes.
  Commits and pushes to feature branches do not.
- No `flutter build` / `flutter run` unless the owner asks. Use `flutter analyze` / `flutter test`
  in Bash. The owner has no Android device (since 2026-12-19); the app still ships for Android.
- New runtime behaviour ships OFF behind a remote flag, so it can be switched back.
- [`docs/SPEC.md`](docs/SPEC.md) is the target for cadence, brightness and colour. Only the
  owner edits it.
- The visual never goes dark or static during music. In NO PULSE (SPEC R1) brightness carries
  this and the colour watchdog and forced swaps must not fire; in CONFIDENT PULSE they are the
  safety net, so do not weaken them there.
- A change to flash safety, the audio engine, group connection or data deletion gets a
  `qa-specialist` review before it is reported done.
- Audio/visual changes merge only if `make eval` total is at least main and no track drops more
  than 2 points. No new flag without an eval result that justifies it.
- Each change has a `work/issue-<n>.md`; structural changes update `docs/ARCHITECTURE.md` in the
  same commit.

## Commands

```bash
flutter analyze --no-pub        # must report no issues, infos included
flutter test                    # full suite (test/audio = DSP only)
python .claude/hooks/verify.py  # scoped checks for the changed files
flutter gen-l10n                # after editing lib/l10n/app_*.arb (9 locales)
make eval                       # corpus -> eval/score.json + report.html
make eval-compare BRANCH=x      # x vs main
scripts/new_worktree.sh <path> <branch>   # worktree that can build (copies dart_defines)
```

## Things the code does not tell you

- Live config is one table, `dsp_config` (JSONB `params`); `dsp_version_config` is frozen.
  Read with `tools/cfg_write.sh show` / `check` (run `check` before every version build), write
  with `set key=value`. New tables need a `supabase/*_migration.sql`.
- `remote_cfg n` does not prove a flag arrived: modules with their own key prefix (`opg_*`,
  `toa_*`) never move that count, so log such flags explicitly.
- `goff` is measured at the gated-onset rising edge against the grid, locked only. Positive =
  grid late, negative = grid early.
- `lib/styles/` is preview-only; runtime effects are in
  `lib/features/visualizer/visualizer_effects.dart`.
- Telemetry analysis lives in the webapp (`C:\Crowd\webapp`), not here.

## UI

`CrowdTokens` / `AppColors` colours, matte look: no purple gradients, glassmorphism or neon
glows. Sizes through `context.dp` / `context.sp`. Time-based smoothing `exp(-k * dt)`. Log with
`AppLogger`, never `print()`. All user-facing text through `lib/l10n`.

Domain procedures: skills `dsp-change`, `investigate-bug`, `crowd-native`, `crowd-networking`.
