# docs/ — what lives where

Maintained documents plus the active lighting work. Nothing else belongs here: one-off
reports go in chat, and plans that have been executed go into `CHANGELOG.md` as an entry, not
into a file of their own.

## Maintained — keep these current

| File | What it answers | Trust it for |
|---|---|---|
| [SPEC.md](SPEC.md) | what the show must do, as measurable rules, and the *Known gaps* where the code differs | the target every change is judged against. Owner-authored |
| [ARCHITECTURE.md](ARCHITECTURE.md) | every audio/visual module, and the decision chain behind a colour swap and a brightness change | how the pipeline works now |
| [FLAGS_AUDIT.md](FLAGS_AUDIT.md) | every `dsp_version_config` column: active / default / never enabled / dead, plus duplicate mechanisms | which config does anything (snapshot 2026-09-30) |
| [CHANGELOG.md](CHANGELOG.md) | what changed, when, why, and whether it was kept | history and the reasoning behind a decision |
| [DSP_CONFIG.md](DSP_CONFIG.md) | every remote key, its clamp, and the schema state | what a key means and where its default lives |
| [DSP_MODULES.md](DSP_MODULES.md) | every pipeline module and whether it runs | which module owns a behaviour |
| [ab_flags.md](ab_flags.md) | dark-launch register, live arms, retired arms | **what has already been tried and failed** |

**Read the database, not these files, for a live value.** Every one of them is a snapshot and
every one of them has been wrong at least once — `se_phase_guard_enabled` was documented as 1
while prod said 0 for three releases. `ab_flags.md` and `DSP_CONFIG.md` both carry the query to
run instead.

The one section to read before starting any investigation is **ab_flags.md → Retired**.
`native_superflux_enabled` was killed three times because nobody did.

## Active work — `lighting/`

The metronome rework: turning the basic effect from a reactive gauntlet into a grid that ticks
on its own. Read in this order.

| File | What it is |
|---|---|
| [lighting/svetlobna-pravila.md](lighting/svetlobna-pravila.md) | the lighting-design specification (layers, colour, safety). Owner-authored |
| [lighting/osnovni-efekt.md](lighting/osnovni-efekt.md) | the `GridEngine` specification. Owner-authored, supersedes the basic-effect parts of the above |
| [lighting/ANALIZA.md](lighting/ANALIZA.md) | the code audited against both specs: 26 checklist answers, the threshold table with a spec column, the gap list G-1…G-20, and the change plan |
| [lighting/FAZA0.md](lighting/FAZA0.md) | the three measurements taken before any code changed. A snapshot of that moment, not current state |
| [lighting/QUERIES.md](lighting/QUERIES.md) | every telemetry query with its baseline value, to be re-run after the rework and compared |

`QUERIES.md` is the one that has to survive: without those baselines there is nothing to
compare the rework against.

## Not in git

`Diploma_*.docx` is personal and gitignored (`docs/*.docx`). Generated golden audio lives in
`test/assets/` and is gitignored too — run `dart run tool/generate_golden_audio.dart`.

`dart_defines/prod.json` holds the Supabase keys and is gitignored, which means **a fresh
`git worktree add` cannot build** — `scripts/build_apk.sh` dies on
`Did not find the file passed to "--dart-define-from-file"` after a full Gradle run. Make
worktrees with the script instead, which adds the worktree and copies that file across:

```bash
scripts/new_worktree.sh ../crowd_merge feat/ui-redesign-plus-audio          # existing branch
scripts/new_worktree.sh ../crowd_x feat/new-thing feat/ui-redesign-plus-audio  # new branch
```

## Related, but elsewhere

* Platform detail (Kotlin/Swift capture, FFT, native PLL) → the `crowd-native` skill.
* Wire formats and group sync → the `crowd-networking` skill.
* Project rules, commands, definition of done → `CLAUDE.md` at the repo root.
* Migrations → `supabase/*_migration.sql`, one per config change.
