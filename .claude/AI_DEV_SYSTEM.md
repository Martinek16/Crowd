# Crowd AI dev system

How Claude Code works in this repo. Built 2026-10-01 (Phase 4 of the eval-system plan).
Everything here is tracked in git except `.claude/settings.local.json`, `.claude/state/`
and `.claude/worktrees/`.

## Daily use

```
cd C:\Crowd\crowd
claude
> Improve the audio silence handling.
```

That is all. The main session is the lead: CLAUDE.md tells it to load `crowd-dev-workflow`,
which classifies the task (Level 0-4), picks only the agents that add something, runs
implement -> verify -> review, and reports in Slovenian. You never start agents by hand.

Run `claude` in `C:\Crowd\crowd` on `main` — since the 2026-10-01 consolidation it is the
only working tree and carries this system and the current CLAUDE.md. Auto memory is shared
across worktrees of the repo.

## Agents (`.claude/agents/`)

| agent | edits? | used when |
|---|---|---|
| codebase-explorer (sonnet) | no | location/data flow unknown before a Level 2+ change |
| research-engineer | no | a decision needs an external fact (platform, API, algorithm) |
| software-architect | no | Level 3-4: new module, state ownership, protocol, concurrency |
| flutter-engineer | yes | Dart outside the DSP core: features, core, UI, l10n |
| audio-dsp-engineer | yes | lib/audio, swap/brightness logic, native OSF/PLL — evidence first |
| realtime-network-engineer | yes | group mode, wire protocol, UDP/NAN/BLE, clock sync |
| android-engineer | yes | Kotlin, manifest, Gradle |
| ios-engineer | yes | Swift, Info.plist (always UNVERIFIED on this Windows machine) |
| test-engineer | test/ only | Level 2+ with thin tests; bug needs a failing test first |
| adversarial-reviewer | no | every Level 2+ change; `VERDICT: PASS / CHANGES_REQUIRED` |
| security-robustness-reviewer | no | network input, permissions, storage, config parsing, deps, secrets |
| performance-engineer | no | per-frame / per-packet / painter paths, jank, battery |
| hardware-oem-specialist | yes | OEM quirks, audio/display hardware latency, battery/throttling |
| telemetry-analyst | no | fleet telemetry, session logs, clock spread, dropouts, A/B analysis |
| eval-benchmark-specialist | no | offline corpus evaluation gate (make eval), regressions, ground truth |
| field-test-director | no | physical multi-device test protocols, slow-mo 240 fps sync verification |
| product-consistency-reviewer (sonnet) | no | user-visible behaviour, new knobs, SPEC conflicts — sparingly |
| documentation-maintainer (sonnet) | docs | behaviour/config/protocol/structure changed; never SPEC.md |

## Skills (`.claude/skills/`)

Auto-loaded by Claude when the task matches:
- `crowd-dev-workflow` — the orchestration procedure (levels, team choice, loop, done).
- `dsp-change` — evidence -> design -> break-it tests -> eval gate -> config/docs -> hand-off.
- `investigate-bug` — known false leads, offline repro, competing hypotheses, bisect.
- `crowd-native`, `crowd-networking` — platform and wire facts + change procedure.

Your shortcuts (never auto-run): `/verify [--full] [--base ref]`, `/deep-review [ref]`,
`/dev-health [project]`.

## Hooks and gates (`.claude/settings.json`, `.claude/hooks/`)

- **SessionStart** — `hooks.py session-start`: stamps the session start, prints
  version @ branch sha, dirty count, last verify result.
- **PreToolUse Bash** — the existing graphify guard (unchanged).
- **Stop** — `hooks.py stop`: if code files (lib, test, android, ios, tools, scripts, supabase,
  .claude/hooks, pubspec) changed *after the session started* and there is no passing
  `verify.py` run newer than the last edit, it blocks once with the reason. `stop_hook_active`
  always passes, so it cannot loop; pre-existing dirty files from before the session are ignored.
- **verify.py** (run by Claude, not by a hook — analyze alone is ~90 s): picks checks from the
  changed files. Dart -> `flutter analyze`; tests -> owning suite (`lib/audio` -> `test/audio`,
  `lib/core` -> `test/core`, `lib/features/<x>` -> `test/features/<x>`) + every test importing a
  changed file; DSP Kotlin -> `tools/jvm-harness` compile (~10 s); other Kotlin + Swift ->
  UNVERIFIED; `.py` / `.sh` -> syntax; diff hygiene (keys/tokens, secrets paths, `print()` in lib,
  `DateTime.now()` in lib/audio, new TODOs, >5 MB files, ARB without gen-l10n); audio/visual
  paths -> REQUIRED eval gate line. `--full` runs all tests; `--base main` adds committed work.
  No `dart format` gate: 279 of 354 files are not formatted; enforcing it would be noise.

## Permissions (`.claude/settings.json`)

Your user settings already allow tools in auto mode. The project adds:
- **ask:** `flutter build/run/install`, `scripts/build_apk.sh`, `make device-test BUILD=1`,
  `tools/cfg_write.sh set` (live fleet config), `adb install/uninstall`, `git merge/rebase/tag`,
  pushes to `main`, `gh pr merge`, `gh release`.
- **deny:** reading or editing (Edit covers every write tool) `dart_defines/`, reading `.env.local`, keystores,
  `android/key.properties`; editing `docs/SPEC.md`; force push, `reset --hard`, `git clean`.

## Agent Teams

`CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` (was already set). Experimental: a named Agent call
becomes a teammate. The workflow only names agents for debates/competing hypotheses/multi-lens
review; everything else runs as plain subagents, so the system works with teams off
(set the variable to `0` in `.claude/settings.json` to force that).

## Health check

`python .claude/hooks/health.py` (or `/dev-health`): agent/skill frontmatter, hook scripts
exist and behave (incl. the no-loop guard), every path named in CLAUDE.md/skills/agents exists,
tools on PATH, git tracking of `.claude/`.

## Known limitations

- Terminal `claude` on this machine is 2.1.114 (VS Code extension 2.1.285). Update it:
  `npm install -g @anthropic-ai/claude-code@latest`.
- Swift never compiles here; non-DSP Kotlin compiles only in an app build (owner).
- The eval gate needs committed refs (`make eval-compare`); verify.py only reminds.
- `make` is not on the Git Bash PATH (winget install); skills call the eval python directly.
- The Stop gate sees files by mtime: an IDE edit by you during a session also asks for verify.
- Hooks call `python` (Python 3.12 + PyYAML for health.py) and the graphify guard uses an
  absolute path on this PC.
- No CI: `.github/` does not exist. See the recommendation in the setup report.
