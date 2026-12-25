# Overnight run 2026-12-25: shared state

Branch `claude/project-thread-21d8ys`, start point ed23b01 (1.0.0+192, already built and sent).
Code from tonight is for the build after it: no build and no build number change.

How to use: each agent edits only its own section, runs `git pull --rebase` before every push.
The repo is public: no show logs, device ids or keys in here. Shows are named by the first 4-8
characters of the session id only.

Hypotheses: at most 3 tries each. Drop one when the score does not improve or any track loses
more than 2 points, and write why.

## B: webapp and measures (`C:\Crowd\webapp`)

- STATUS: running
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## A1: forensics of 12 shows, dsp_config candidate (read only)

- STATUS: running
- DOKAZ:
- DATOTEKE:
- BLOKADE:

## A2: engine and telemetry (`lib/audio/*`, `visualizer_effects.dart`, `visualizer_screen.dart`, `lib/core/show_log*.dart`, `tools/eval/*`)

- STATUS: waits for A1
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## D: connection and sync (`lib/features/group_mode/*`, `lib/platform/channels/*`, `WifiAwareStub.swift`, `WifiAwarePlugin.kt`)

- STATUS: waits for A1
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## C: UI texts (`lib/l10n/*`, `home_pages.dart`, `settings_page.dart`, `home_screen.dart`)

- STATUS: waits for A2
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## Waits for Miha's yes

(each agent adds its own lines)
