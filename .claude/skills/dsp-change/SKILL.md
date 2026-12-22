---
name: dsp-change
description: Procedure for any change to Crowd's audio analysis or show behaviour — lib/audio modules, swap/colour/brightness decisions in the visualizer, silence/speech/noise gates, tempo/phase/grid, calm/pulse, drop handling, native OSF/PLL, or a DSP config value. Use whenever a task says improve/fix/tune the audio, beat, tempo, colour cadence, freeze, silence or reaction behaviour. Covers evidence first, the eval gate, dark launch, config keys, tests and docs.
---

# Changing Crowd's DSP / show behaviour

Order matters. Skipping step 1 is how the memory's "read before blaming the DSP" list was built.

## 1. Evidence before code

- Check `docs/ab_flags.md` Retired table and recent `docs/CHANGELOG.md` entries.
- Find or open `work/issue-<n>.md` (next free number; format: Status, Symptom, Evidence, Root
  cause, Change, Result — copy `work/issue-1.md`).
- Reproduce offline: pick corpus tracks (`corpus/*/`, list in `corpus/README.md`) that show it,
  `make eval TRACKS=a,b` -> `eval/score.json`, `eval/out/<track>/events.run1.jsonl`,
  `tools/eval/replay.html`. `make` is not on the Bash PATH here; use
  `tools/corpus/.venv/Scripts/python.exe tools/eval/eval.py --tracks a,b` (same thing).
- Compare the trace with `docs/SPEC.md` (the target, rule ids R*/G*). Name the rule violated.

## 2. Design

- Smallest change at the root cause. Prefer extending or removing a mechanism over adding one.
- New behaviour follows the DSP module convention at the end of this file.

## 3. Tests that try to break it

`test/audio/<module>_test.dart`: flag off = old behaviour; clamps at both ends; `reset()`;
silence, speech-like, drop/break, tempo ramp inputs; closed-loop simulation where there is
feedback. For a bug: the test fails without the fix.

## 4. Gates

1. `python .claude/hooks/verify.py` — analyze + `test/audio` (+ importers) must be green.
2. Eval, working tree: run the affected tracks with the flag at its default (must match
   baseline) and as an arm with the flag on:
   `tools/corpus/.venv/Scripts/python.exe tools/eval/eval.py --tracks a,b --set key=1 --out eval/arm_<name>`
   (`--set` repeatable; compare `eval/arm_<name>/score.json` with `eval/score.json`).
3. Commit on the branch, then `make eval-compare BRANCH=<branch>` — total >= main and no
   track down more than 2 points (`eval/compare.md`). Without this the change is not mergeable.
4. `qa-specialist` (adversarial review), including per-frame cost if per-frame work was added.

## 5. Config and docs

- Config values change live via `tools/cfg_write.sh set key=value` — this writes PRODUCTION
  config for every phone: only with the owner's explicit OK (permission rule asks).
  `tools/cfg_write.sh show` / `check` are read-only.
- `docs/CHANGELOG.md` entry (What / Why with numbers / Flag / A/B expectation / Revert / Outcome),
  `docs/DSP_CONFIG.md` + `docs/FLAGS_AUDIT.md` for keys, `docs/DSP_MODULES.md` for modules,
  `docs/ab_flags.md` for the arm, `docs/ARCHITECTURE.md` if structure changed.

## 6. Owner hand-off

APK build and phone test are the owner's. State: branch + sha, the flag(s) for arm B, which
telemetry metric should move which way, what to watch in the show log, the revert line.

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
