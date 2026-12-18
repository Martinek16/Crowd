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

## Governed 7-Role Agents (`.claude/agents/`)

Consolidated from 18 legacy roles on 2026-11-27 (`work/issue-74.md`) under the 6 Founder Guardrails:
1. Strict scope & out-of-scope limits per role.
2. Zero autonomous edits to `docs/SPEC.md` or locked Blueprint decisions.
3. `product-lead` guards product vision & Blueprint alignment.
4. `qa-specialist` holds explicit **VETO / `CHANGES_REQUIRED`** rejection authority.
5. Cost-optimal model routing (`sonnet` default for UI/Mobile/QA/Business; `opus` for DSP/Architecture/Lead)
   plus per-role `effort` frontmatter (2026-12-08): `high` where depth pays (review, DSP, architecture),
   `low`/`medium` for mechanical or coordinating roles. The Agent call's `effort` parameter overrides it.
6. Legacy domain rules, hardware quirks, and telemetry traps preserved cleanly across the 7 roles.

| Role | Model / effort | Edits? | Owns |
|---|---|---|---|
| `product-lead` | `opus` / medium | docs / coord | Vision compliance, Blueprint gates, code mapping, `docs/`, Slovenian reports |
| `brand-ui-designer` | `sonnet` / low | no | Warm Signal tokens, `CrowdSubpage`, preview honesty, 9-locale parity, product consistency |
| `mobile-ux-specialist` | `sonnet` / medium | `lib/`, `android/`, `ios/` | Flutter UI/flows/l10n, Kotlin Android, Swift iOS parity, OEM/hardware quirks |
| `visual-experience-specialist` | `opus` / high | `lib/audio/`, effects | `Basic`/`Pulse`/`Flow`/`Flash`, `MusicalConductor`, NO PULSE, corpus & phone-trace DSP |
| `technical-architect` | `opus` / high | `lib/`, `test/` | Level 3-4 ownership, UDP/NAN/BLE protocol & sync, security/robustness, hot paths, research |
| `qa-specialist` | `sonnet` / high | `test/` only | Adversarial review (**VETO**), break-it tests, real OS font scale, eval gate, 240 fps bench |
| `business-strategist` | `sonnet` / medium | no | Telemetry contracts & traps (`Rule 10`), Control Center metrics, `crowdapp.live`, store copy |

## Skills (`.claude/skills/`)

Auto-loaded by Claude when the task matches:
- `crowd-dev-workflow` — the orchestration procedure (levels, team choice, loop, done).
- `dsp-change` — evidence -> design -> break-it tests -> eval gate -> config/docs -> hand-off.
- `investigate-bug` — known false leads, offline repro, competing hypotheses, bisect.
- `crowd-native`, `crowd-networking` — platform and wire facts + change procedure.
- UI design (third-party, text-only copies, scripts/hooks/network calls removed, 2026-12-18):
  `flutter-ui-essentials` (everyday Flutter UI details), `flutter-improve-design` (review ->
  plan, writes no code), `impeccable` (design audit/critique/polish, anti-slop; brief = CLAUDE.md
  UI conventions), `apple-design` (springs, gestures, interruptible motion; written for web),
  `review-animations` (strict motion review, manual `/review-animations` only).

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

## Review rules (`REVIEW.md`)

`REVIEW.md` at the repo root tells the built-in `/code-review` (Claude Code 2.1.333+) what is
Important here, what to skip and what to check per area (`lib/audio`, group sync, native). It is
read from `origin/main` as of the last fetch, so edits apply only after a push. One root file on
purpose: folder-level REVIEW.md files are ignored for PR-number and path targets.
`qa-specialist` stays the gate with VETO; `/code-review` is an extra pass, not a replacement.

## Permissions (`.claude/settings.json`)

Your user settings already allow tools in auto mode. The project adds:
- **ask:** `flutter build/run/install`, `scripts/build_apk.sh`, `make device-test BUILD=1`,
  `tools/cfg_write.sh set` and `tools/cfg_write.sh v2` (live fleet config), `adb install/uninstall`,
  `git merge/rebase/tag`, pushes to `main`, `gh pr merge`, `gh release`.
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

- Terminal `claude` is a global npm install (2.1.337 on 2026-12-08); the Desktop app ships its own.
  Update with `claude update` or `npm install -g @anthropic-ai/claude-code@latest`.
- Swift never compiles here; non-DSP Kotlin compiles only in an app build (owner).
- The eval gate needs committed refs (`make eval-compare`); verify.py only reminds.
- `make` is not on the Git Bash PATH (winget install); skills call the eval python directly.
- The Stop gate sees files by mtime: an IDE edit by you during a session also asks for verify.
- Hooks call `python` (Python 3.12 + PyYAML for health.py) and `graphify hook-guard search` on PATH.
- CI runs `.github/workflows/ci.yml` on pushes and PRs (`flutter analyze --no-pub`, `flutter test`, `flutter gen-l10n` check).
