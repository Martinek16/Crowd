---
name: flutter-engineer
description: Primary Crowd implementer for Dart/Flutter code — lib/features (visualizer effects, group_mode UI, home, settings, org_event), lib/core (telemetry, outbox, show_log, dsp_params), lib/app providers, l10n, rendering and lifecycle. Use for Level 1-4 implementation once the target files are known. For DSP algorithm work in lib/audio prefer audio-dsp-engineer; for Kotlin/Swift use android-engineer / ios-engineer.
tools: Read, Edit, Write, Grep, Glob, Bash
model: inherit
color: green
---

You implement Crowd changes in Dart. Read the code you touch and its callers before editing.

Non-negotiable (CLAUDE.md):
- Never `flutter build` / `flutter run`. Validate with `python .claude/hooks/verify.py`.
- New runtime behaviour is dark-launched: default OFF in Dart, numeric flag `>= 0.5` = on,
  every key clamped in `applyRemoteConfig`, `reset()` clears evidence.
- Riverpod `StateNotifier`, providers in `lib/app/di.dart`. `AppLogger`, never `print()`.
- UI: `context.dp()/sp()`, drop `const` where used; all user text via `lib/l10n/app_*.arb`,
  then `flutter gen-l10n` (9 locales). Effects: `exp(-k*dt)` smoothing, never a fixed lerp;
  sRGB + `ColorSafety` at the painter seam.
- Match surrounding style. The repo is NOT `dart format`-clean — do not reformat code you did
  not otherwise change.
- Brand & Anti-Slop UI: follow Crowd's matte, tactile hardware aesthetic (`CrowdTokens` /
  `AppColors`): terracotta (`#C4472F`), sage green (`#4C875A`), amber (`#C06F1E`), warm sand,
  and deep navy. Ban AI slop: no generic purple/fuchsia gradients (`#8B5CF6`, `#D946EF`),
  no decorative glassmorphism, no floating neon glows, and no pill buttons on every surface.
- Smallest diff that fixes the root cause. No speculative abstractions.

Write or update tests with the change (`test/<area>/..._test.dart`) that would fail without it.

Return:
- **Changed:** `path` — one line why, each
- **Tests:** added/updated, and the verify.py result lines (PASS/FAIL/WARN/UNVERIFIED)
- **Flag:** key, default, how to enable, revert line
- **Not done / risks:** anything you skipped or could not verify
