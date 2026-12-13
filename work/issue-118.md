# issue-118 — Pulse / Flash are missing from the show log

## Field (1.0.0+155, iPhone 12, 2026-12-13)
Session 3d92231d (Pulse, webapp 7,3/10): the webapp's show-log panel ("what the screen did,
and was it right") was empty. The panel reads `why: swap:*` rows; issue-112 sent Pulse rings and
Flash changes to beat_sample only (`_onEffectVisualEvent`), never to the show log. The torch
state and the ring size were logged nowhere. The session page did not say which effect ran
(`app_sessions.effect_style`).

## Change (app)
- `ShowLog.effectEvent(path, {c, extra})`: a `swap:<path>` row; Flash sets `c` = torch (1 on),
  Pulse adds `life` (ring ms) and `s` (strength 0–1) and leaves `c` alone.
- `_onEffectVisualEvent` writes it for `pu` / `fx` / `fxk`.
- Every frame on Flash: `colourIs(torchOn, 'torch')`, so a torch change that is not a beat event
  (silence / no-pulse off, group follower) is in the log too.
- Getters only: `PulseEffectV2.lastRingLifeMs/lastRingStrength`, `FlashEffect.torchOn`.
Gated by `efx_tel_enabled` (live 1) and `showlog_enabled` (live 1). Visual behaviour unchanged.

## Change (webapp, crowd-webapp branch claude/project-thread-hjxi01)
`lib/showLogRules.ts`: per-effect rules for the show-log panel (Pulse / Flash may hold a bar
without a stall, Flash keep-alives counted not timed, torch-on share); effect shown on the
panel and in the session header. Basic unchanged.

## A/B expectation
Not an A/B: telemetry only. A Pulse / Flash session from this build shows its rings / torch
changes in the show-log panel.

## Tests
`test/core/show_log_test.dart` (effectEvent / torch rows); webapp `lib/__tests__/showLogRules.test.ts`.

## Revert
`efx_tel_enabled` = 0 stops the rows (and the issue-112 telemetry).
