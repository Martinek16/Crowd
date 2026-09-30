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

1. **Talk to the user in Slovenian.** Short, plain explanations. Code, identifiers
   and comments stay in English.
2. **Never run `flutter build` or `flutter run`** in normal work. The user builds and
   field-tests APKs himself. Your job ends at green tests + clean analyze. Eval and cleanup
   batches use `flutter analyze` + tests (+ `make eval` once it exists); a full build only
   with the owner's explicit OK for that batch.
3. **Commits and pushes** (owner, 2026-09-30): standing permission to commit and push to
   `infra/*` and feature branches without asking. **Merges into `main` and into
   `feat/ui-redesign-plus-audio` always need the owner's approval** — never merge them
   yourself. Work happens on the branches named under Commands, not on `main`.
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
   `work/CLEANUP.md`.
10. **Don't re-derive telemetry stats here.** Deep session analysis belongs in the
    webapp or on a cheaper model.

---

## Commands

```bash
flutter analyze --no-pub      # must be: No issues found (0 errors, 0 warnings, 0 infos)
flutter test test/audio       # DSP suite — 645 tests green, 2026-09-12
flutter test                  # full suite — 957 tests green, 2026-09-12
flutter gen-l10n              # after editing lib/l10n/app_*.arb (9 locales)
make eval                     # corpus through the real pipeline -> eval/score.json + report.html
make eval-compare BRANCH=x    # x vs main, fails on a regression (tools/eval/README.md)
make reference TRACKS=a,b     # corpus reference.json/.png (beat_this + HPSS; overrides win)
scripts/new_worktree.sh <path> <branch> [start-point]   # worktree that can build
```

Work happens in `C:\Crowd\crowd_merge` (owner, 2026-09-28): it is the only tree that carries
both the UI redesign and the night audio work. Branch `feat/ui-redesign-plus-audio` holds the
app; the eval-system work (phases 1+, 2026-09-30) is on `infra/eval-system`, branched from
it. Do not build or install out of `C:\Crowd\crowd` or `C:\Crowd\crowd_night` unless the owner asks. A new
worktree must come from `scripts/new_worktree.sh` — `git worktree add` alone leaves out the
gitignored `dart_defines/prod.json` and the APK build fails at the very end.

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
```

Do not keep a file-by-file map here — it goes stale. To find code, run
`graphify query "<question>"` (graph in `graphify-out/`), then `graphify update .`
after changing code. Platform details → `crowd-native` skill; wire formats and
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

**Remote config flow:** Supabase per-version row → `fetchDspVersionConfig(AppInfo.version)`
**merged with the newest matching `dsp_config` v2 row (v2 wins)** in `visualizer_screen` →
`DspParams.applyMap(cfg)` + `analyzer.applyRemoteConfig(cfg)`
(fans out to detector/clock/sub-modules) + effects' `applyRemoteConfig`. New columns
need a `supabase/*_migration.sql`; apply it yourself via MCP, never hand the user SQL.

**Two tables are live today** (2026-09-30: `dsp_version_config` row + `dsp_config` row 8,
which alone switches `bl_heard`, `bl_phase_live`, `tc_consensus`, `tc_period`). Read both
before concluding what runs. Phase 3 makes one table the single source of truth.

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

Workflow: implement dark-launched → user builds APK → user field-tests in the evening
with `<flag>=1` as the B arm → compare telemetry against baseline → promote or kill
via config, no app release needed.

**goff sign convention (memorize):** measured at the gated-onset rising edge vs. the
grid, locked only. Positive = onset before next grid beat = grid LATE; negative = grid
EARLY. `offset = toNext <= beatMs/2 ? toNext : -(beatMs - toNext)`.

---

## UI conventions

- Responsive: `context.dp(size)` / `context.sp(size)`; baseline 390 px, clamp 80–130 %;
  drop `const` where the helpers are used.
- Effects: `paint(canvas, size, features, deltaTimeMs)`; time-based smoothing
  `exp(-k * dt)`, never a fixed lerp.
- Colour: sRGB forced (no wide gamut); `ColorSafety` clamp at the painter seam.
- Logging: `AppLogger.d/i/w/e('Tag', 'msg')` — never `print()`. Production = warning.
- All user-facing text through `lib/l10n/app_*.arb` — no hardcoded UI strings.

---

## Definition of Done

1. `flutter analyze --no-pub` → **No issues found.** Zero tolerance, infos included.
2. Touched suites green. New module ⇒ new test file with breaking-attempt tests.
3. New behavior behind a default-OFF remote flag with clamped keys, `reset()`, and a
   documented A/B expectation (which telemetry metric moves, in which direction).
4. New config keys ⇒ matching `supabase/*_migration.sql`, applied by you.
5. Audio/visual change: `make eval` result against main, per the eval gate above.
6. Short Slovenian report in chat: what changed, which flag enables it, what to expect
   in the A/B, analyze + test results, and the revert line.

## Release checklist

The app does **not** write its own config row any more (2026-09-28): the anon key ships
inside every APK, so `dsp_version_config` is read-only for it
(`supabase/20260928_anon_dsp_version_config_readonly.sql`). Config writes go through the
service-role key in `.env.local`, which is untracked and never enters `dart_defines/`.

On every version bump, before building:

```bash
tools/cfg_write.sh check      # fails loudly if pubspec's version has no config row
tools/cfg_write.sh release    # creates it by COPYING the newest row (flags stay as they run)
bash scripts/build_apk.sh
```

A missing row is not a visible error on the phone — the build simply runs on Dart defaults
with every flag off, which reads as a DSP regression and is not one.
