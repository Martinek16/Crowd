# issue-112 — Pulse / Flash shows are not measured (10/10 with nothing measured)

## Field (1.0.0+154, iPhone 12, 2026-12-12)
Session 82805145 (Pulse effect): the webapp showed "10/10 Excellent" while On the beat, Even
rhythm and Right speed were all "measured in 0 %". The rating was built from clock, continuity
and safety only. The app report had `pulses 0`, `cad_frac 0`, no swap / swap_quality rows,
although `lock.swaps_total` was 1778. Cause: the three viewer checks are built from
SwapEffect's hooks (`logSwap`, `logSwapPhase`, SwapQualityMonitor, SwapHearingProbe ->
`sgap`, `swap_interval_cv`, `sphase`, `hoffr50`). Pulse and Flash only call
`BetaTelemetryService.onColorSwap()`.

## Change (app, dark `efx_tel_enabled`)
- `VisualizerEffect.onVisualEvent(path, leadMs)`: Pulse reports each ring (`pu`), Flash each
  on/off change (`fx` beat, `fxk` keep-alive). Next to every existing `onColorSwap()` call.
  NO PULSE ambient rings are not events. Flow is left out (it is being replaced).
- `BeatAnticipator.lastFireAnticipated`: the event is placed on the beat it was fired for
  (now + lead), like SwapEffect's `noteSwap(now + fireLead)`.
- `lib/audio/effect_event_probe.dart`: own BeatPresence + SwapHearingProbe, fed by the screen
  each frame while a non-Basic effect is on screen -> `logSwapHearing` -> `hoffr*`.
- `visualizer_screen._onEffectVisualEvent`: `logSwap(path)`, `logSwapPhase`,
  `_swapQuality.recordSwap`, `probe.noteEvent`. Basic is untouched (the hook is never set on
  SwapEffect; the screen also skips while SwapEffect is current).
Off: no hook does anything, no state is touched (bit-exact).

## Change (webapp, crowd-webapp, RULES_VERSION 15)
- No rating and no lenient score when beat / rhythm / speed were measured in < 20 % of judged
  windows; the reason is shown instead of 10/10.
- `beat_sample.eff` decides the effect per window. Pulse / Flash: Right speed = at most 1.15
  events per beat (Basic keeps SPEC G1 stride rule); `fxk` is a forced change.
- `predicted` condition counts only `fw` / `co` hearing paths.

## A/B expectation
Not an A/B: telemetry only. With `efx_tel_enabled` = 1 a Pulse / Flash session gets
`sgap`, `swap_interval_cv`, `sphase`, `hoffr50` in beat_sample, and the webapp's three checks
read "measured in" > 0 %. Visual behaviour unchanged in both states.

## Tests
`test/audio/effect_event_probe_test.dart`, `test/features/visualizer/effect_visual_event_test.dart`,
2 new cases in `test/audio/beat_anticipator_test.dart`; webapp `lib/__tests__/effectScoring.test.ts`.

## Revert
`efx_tel_enabled` = 0 (or remove the key).
