# CLAUDE.md — Crowd App

Flutter audio-reactive light-show app (Android + iOS). Phones become synchronized
concert lights: the mic listens, the DSP pipeline finds the beat, effects fire on it.
Group mode syncs many phones over Wi-Fi Aware (NAN) P2P — no internet, no router,
no hotspot. Current version: read `pubspec.yaml`, never assume.

**Product philosophy (hard):** Crowd is an intentionally simple auto-utility, not a
social or pro app. It must "just work" — no tuning UI for end users. The mic stores
nothing. All tuning happens fleet-side via remote config + telemetry.

---

## Hard rules

1. **Talk to the owner in Slovenian, very short, in everyday words** (owner, 2026-12-22):
   what is done, what is still running, what is needed from the owner. Details only when
   asked. This is about replies; docs are written for their own readers. Code,
   identifiers and comments stay in English.
2. **Never run `flutter build` or `flutter run`** in normal work. Installing and field
   testing are the owner's. The app still ships for Android and iOS; the owner just has no
   Android device to test on (since 2026-12-19), so phone testing is on iPhone (IPA from
   GitHub Actions). Your job ends at green tests + clean analyze. Eval and cleanup
   batches use `flutter analyze` + tests (+ `make eval` once it exists); a full build only
   with the owner's explicit OK for that batch.
3. **Commits and pushes** (owner, 2026-09-30): standing permission to commit and push to
   `infra/*` and feature branches without asking. **Merges into `main` always need the
   owner's approval** — never merge them yourself. See Commands for where work happens.
4. **Use Bash `flutter analyze` / `flutter test`** — not the Dart/Flutter MCP tools
   (user rejected them).
5. **Dark-launch everything.** New runtime behavior ships compiled-in but OFF,
   enabled via remote config. Never change live behavior without a kill switch.
6. **Cadence, brightness and colour follow [`docs/SPEC.md`](docs/SPEC.md)** (owner,
   2026-09-30; replaces the evidence-first rule of 2026-07-29). SPEC describes the
   target, the code is measured against it, and its *Known gaps* list what does not
   match yet. Only the owner edits SPEC.md.
7. **Never-freeze mandate:** the visual must never go dark or static during music.
   In NO PULSE (SPEC R1), never-freeze is guaranteed by brightness; the colour may stand.
   The colour watchdog and other forced swaps must not fire in NO PULSE; in CONFIDENT
   PULSE they stay the safety net — do not weaken them there.
8. **New DSP work must be unit-testable offline** — pure Dart, no music, no device.
   If you cannot write a deterministic test for it, redesign it.
9. **Prefer editing existing files.** Reports go in chat (Slovenian), not into new
   .md files. Exceptions, all maintained: `docs/` CHANGELOG, DSP_CONFIG, DSP_MODULES,
   ab_flags, ARCHITECTURE, FLAGS_AUDIT, SPEC; `work/issue-<n>.md` per change;
   `work/CLEANUP.md`; `.claude/AI_DEV_SYSTEM.md` (the dev system itself); `REVIEW.md`
   (review rules for `/code-review`); `GEMINI.md`
   (a pointer to this file for Antigravity — rules live only here).
10. **Don't re-derive telemetry stats here.** Deep session analysis belongs in the
    webapp or on a cheaper model.
11. **Chat naming** (owner, 2026-10-01, local Claude Code sessions; project threads set
   their own titles): the first line of the first reply in a session is
    its title — `[TAG] two to four words`, e.g. `[NET] Group connect fix`. Tags, by the
    owner's three session groups in the VS Code sidebar:
    - **APP** — `UI` screens, effects, l10n · `NET` group mode, sync, BLE/NAN ·
      `NAT` Android/iOS native, hardware/OEM
    - **AUD** — `DSP` audio pipeline, beat, colour · `EVL` eval, corpus, tests ·
      `TEL` telemetry, field A/B
    - **OPS** — `OPS` dev system, config, release · `ARC` architecture · `DOC` docs ·
      `REV` reviews

---

## Commands

```bash
flutter analyze --no-pub      # must be: No issues found (0 errors, 0 warnings, 0 infos)
flutter test test/audio       # DSP suite
flutter test                  # full suite (~4 min)
python .claude/hooks/verify.py  # scoped: analyze + owning suites + Kotlin harness + hygiene
flutter gen-l10n              # after editing lib/l10n/app_*.arb (9 locales)
make eval                     # corpus through the real pipeline -> eval/score.json + report.html
make eval-compare BRANCH=x    # x vs main, fails on a regression (tools/eval/README.md)
make reference TRACKS=a,b     # corpus reference.json/.png (beat_this + HPSS; overrides win)
make device-test              # corpus through an Android phone (none since 2026-12-19); BUILD=1 needs the owner's OK
scripts/new_worktree.sh <path> <branch> [start-point]   # worktree that can build
```

Local work happens in `C:\Crowd\crowd` on `main` (owner, 2026-10-01; cloud sessions use
their own branch): since the 2026-10-01
consolidation `main` is the one version — redesigned UI, the newest DSP/eval work and this
dev system — and `C:\Crowd\crowd` is the only working tree. The untracked assets live there
too (`dart_defines/`, `corpus/*/audio.wav`, `tools/corpus/.venv`, `eval/`, `tools/results/`).
A larger change goes on a short branch off `main` and comes back with the owner's OK (rule 3).
Older branches (`infra/eval-system`, `feat/ui-redesign-plus-audio`, …) are history on GitHub,
not places to work. A new worktree must come from `scripts/new_worktree.sh` — `git worktree add`
alone leaves out the gitignored `dart_defines/prod.json` and the APK build fails at the very end.

---

## How to work here: you are the lead

The main session is the lead orchestrator. For any request to fix, implement, improve,
investigate or review, load the `crowd-dev-workflow` skill and follow it.

**Standing request from the owner (counts as "the user asked"):** spawn the project agents in
`.claude/agents/` (the 7 governed roles) whenever the workflow calls for them — do not wait to be asked per task.
Reviews are mandatory for Level 3-4 changes, and at any level for anything touching flash
safety, the audio engine (`lib/audio`, native capture), group connection or data deletion.
For other changes they are optional. When a review is mandatory:
- judging a commit, branch or diff ("is it correct", "review", "before I merge") ->
  `qa-specialist` in its own context (+ `technical-architect` when the diff touches security,
  networking, permissions, or per-frame hot paths; + `brand-ui-designer` when user-visible UI
  changes); the lead merges and checks their findings;
- the code change -> `qa-specialist` PASS before reporting done (`qa-specialist` holds
  explicit rejection/veto authority);
- Level 3-4 implementation -> `technical-architect` before the first edit.

Proportion: only agents that answer what one Grep cannot; project agents over plugin agents;
pass them the memory rules they need (auto memory does not reach subagents). Loop: implement ->
`python .claude/hooks/verify.py` -> fix -> reviewer PASS, max 3 rounds per stage, then stop and
say what is needed. Written code is not done; the Stop hook blocks once if code changed after
the last passing verify.

Domain procedures: `dsp-change`, `investigate-bug`, `crowd-native`, `crowd-networking`.

---

## Stack

Flutter/Dart, Riverpod `StateNotifier` (providers in `lib/app/di.dart`), Supabase
(telemetry, remote DSP config, org events), PostHog analytics. Native capture is
Kotlin (`AudioReactivePlugin.kt`) / Swift (`AudioReactivePlugin.swift`) — FFT +
onset strength (OSF) + native PLL; Dart owns beat tracking, grid and effects.
Telemetry dashboard lives in `C:\Crowd\webapp` (Next.js, internal only).

## Where things live

```
lib/audio/        ~50 pure-Dart DSP modules, unit-tested in test/audio (1:1 file map)
lib/core/         telemetry, Supabase + outbox, dsp_params.dart registry, wire protocol
lib/features/     visualizer (runtime UI + effects + timing), group_mode, org_event,
                  home, settings, startup
lib/platform/     WiFi Aware / BLE / device-state channels, torch
lib/l10n/         9 locales via ARB
lib/styles/       PREVIEW-ONLY styles — runtime effects live in
                  lib/features/visualizer/visualizer_effects.dart
android/ ios/     native plugins
supabase/         *_migration.sql, one per config change
docs/             SPEC (the target), ARCHITECTURE (how it works now), FLAGS_AUDIT
                  (every config column), CHANGELOG, DSP_CONFIG, DSP_MODULES, ab_flags
.claude/          AI dev system: agents/, skills/, hooks/ — see .claude/AI_DEV_SYSTEM.md
```

Do not keep a file-by-file map here — it goes stale. To find code, run
`graphify query "<question>"` (graph in `graphify-out/`), then `graphify update .`
after changing code (skip both where graphify is not installed). Platform details → `crowd-native` skill; wire formats and
group-sync → `crowd-networking` skill.

Entry points worth knowing: `audio_analyzer.dart` (orchestrator +
`applyRemoteConfig` fan-out hub), `beat_clock.dart` (the grid),
`unified_beat_chain.dart` (FIRE/COAST/RESET), `color_metronome.dart` (owns most
colour swaps), `dsp_params.dart` (param registry), `visualizer_screen.dart` (config
fetch + wiring).

---

## DSP module convention

Every new pipeline module follows `grid_phase_bias.dart` / `tempo_octave_arbiter.dart`:

1. **Pure Dart class** in `lib/audio/` — no Flutter imports, deterministic, injected
   time (`nowMs` passed in, never `DateTime.now()` inside the loop).
2. **`applyRemoteConfig(Map<String, dynamic> cfg)`** with a module key prefix
   (`bc_bias_*`, `toa_*`, `clar_*`). Every key **clamped** to a safe range. Enable
   flags are numeric: `>= 0.5` ⇒ on.
3. **Dark launch:** `_enabled = false` by default in Dart, turned on per app version
   via Supabase. (Rare inverse: default ON in Dart with the field shipping 0.0 — e.g.
   `grid_sync_enabled` — only when the code must be reachable but muted.)
4. **`reset()`** clears all evidence; called on state regressions (drifting→searching).
5. **Guards over cleverness:** min-sample counts, stale freezes, per-step clamps. A
   grid or effect must never lurch.
6. **Tests in `test/audio/<module>_test.dart`**, including a closed-loop convergence
   simulation where applicable. Write them to break the module, not to confirm it —
   they have caught real design bugs (integral overshoot, challenger-run starvation).
7. Header doc-comment: motivation with measured numbers + session IDs, sign
   conventions, why this design.

**Remote config flow — ONE table since 2026-09-30:** `dsp_config` (v2, JSONB `params`).
The live row (`tools/cfg_write.sh show` says which) carries the COMPLETE config plus
`cfg_source_v2_only` = 1; with it `visualizer_screen` ignores `dsp_version_config`
(older builds merge that row underneath and get the identical map —
`tools/eval/pull_config.py` reports any drift). Then `DspParams.applyMap(cfg)` +
`analyzer.applyRemoteConfig(cfg)` (fans out to detector/clock/sub-modules) + effects'
`applyRemoteConfig`. Change config with `tools/cfg_write.sh set key=value` — no column, no
migration per key. `dsp_version_config` is frozen (never dropped). New tables still need a
`supabase/*_migration.sql`; apply it yourself, never hand the user SQL.

**Gotcha:** `DspParams.applyMap()` only counts keys the central registry knows. A
module that parses its own prefix (`opg_*`, `toa_*`) never moves that count, so
`remote_cfg n` is **not** proof a flag arrived — log such flags explicitly.

---

## Eval gate and change rules (owner, 2026-09-30)

1. **No audio/visual change is merged unless `make eval` total score ≥ main and no corpus
   track regresses by more than 2 points.**
2. **No new config flag without an eval result that justifies it.** Prefer removing a
   mechanism over adding one. Dark launch (rule 5) still applies to what is added.
3. **Every change references a `work/issue-<n>.md`.**
4. **`docs/ARCHITECTURE.md` is updated in the same commit as any structural change.**
5. **Versioning:** semver + build number + git SHA, reported in every session. Reset to
   1.0.0 at the first public release.

---

## Telemetry & A/B loop

`SessionEventLogger` records per-session DSP telemetry (goff, sphase, bpm jumps, swap
stats, watchdog fires) → Supabase at session end (`SupabaseOutbox` retries). Analysis
happens in the webapp, never in-app.

Workflow: implement dark-launched → owner installs the build → owner field-tests in the evening
with `<flag>=1` as the B arm → compare telemetry against baseline → promote or kill
via config, no app release needed.

**goff sign convention (memorize):** measured at the gated-onset rising edge vs. the
grid, locked only. Positive = onset before next grid beat = grid LATE; negative = grid
EARLY. `offset = toNext <= beatMs/2 ? toNext : -(beatMs - toNext)`.

---

## UI conventions

- Brand & visual identity: Matte, tactile hardware look (`CrowdTokens` / `AppColors`):
  terracotta (`#C4472F`), sage green (`#4C875A`), warm amber (`#C06F1E`), warm sand
  (`light`), deep navy/slate (`dark`). Anti-slop mandate: ban generic purple/fuchsia
  gradients (`#8B5CF6`, `#D946EF`), ban decorative glassmorphism / floating neon glows,
  and avoid pill-wrapping every element.
- Responsive: `context.dp(size)` / `context.sp(size)`; baseline 390 px, clamp 80–130 %;
  drop `const` where the helpers are used.
- Effects: `paint(canvas, size, features, deltaTimeMs)`; time-based smoothing
  `exp(-k * dt)`, never a fixed lerp.
- Colour: sRGB forced (no wide gamut); `ColorSafety` clamp at the painter seam.
- Logging: `AppLogger.d/i/w/e('Tag', 'msg')` — never `print()`. Production = warning
  (`ProductionFilter`; release logcat: `adb logcat -s flutter`). Debug/info only in debug builds.
- All user-facing text through `lib/l10n/app_*.arb` — no hardcoded UI strings.

---

## Definition of Done

1. `flutter analyze --no-pub` → **No issues found.** Zero tolerance, infos included.
2. Touched suites green. New module ⇒ new test file with breaking-attempt tests.
3. New behavior behind a default-OFF remote flag with clamped keys, `reset()`, and a
   documented A/B expectation (which telemetry metric moves, in which direction).
4. New config keys ⇒ matching `supabase/*_migration.sql`, applied by you.
5. Audio/visual change: `make eval` result against main, per the eval gate above.
6. Flag, A/B expectation, analyze + test results and the revert line recorded in
   `work/issue-<n>.md`; the chat reply follows rule 1.

## Release checklist

The app does **not** write config (2026-09-28): the anon key ships inside every APK.
Config writes go through the service-role key in `.env.local`, which is untracked and
never enters `dart_defines/`.

On every version bump, before building:

```bash
tools/cfg_write.sh check      # the live dsp_config row must be complete for pubspec's version
bash scripts/build_apk.sh
```

A new version needs no new row (the live one applies to every version >= its
min_app_version). A version that must run different config gets its own row with a
higher min_app_version.
