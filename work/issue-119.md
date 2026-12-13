# issue-119 — Flash: beat flash with a slow fade (dark `fe_fade`)

## Field / owner
Owner 2026-12-13: the tempo hold (`fe_tempo_stride`) "is odd, it depends on the music again";
wanted: on every main beat the light comes on and slowly goes out. First Flash score 7,7/10
(session 5df6b18a), uneven rhythm in most windows. Screen stays black (`fe_screen_black`).

## Change
- `lib/features/visualizer/flash_fade.dart` (pure): main beat = every beat ≤ 150 BPM, every 2nd
  above (from the downbeat); attack 0.55 + 0.45·energy (+0.15 downbeat, drop 1.0); level
  peak·(1 − age/fade)², fade = 1.5 beats·stride, 450–1600 ms; attacks ≥ 400 ms apart
  (≤ 2.5 rises/s, WCAG 2.3.1 < 3); every attack also passes `VisualSafetySeam.admitTorchToggle`.
- `FlashEffect`: fade mode = `fe_fade` AND a dimmable torch. Beat edges go to the fade
  (both the MusicalFrame and the AnalyzedAudio path); keep-alive = soft 0.45 glow ≥ 1.5 s apart;
  silence / no-pulse-off end the fade; group follower starts a local fade on the host's rising edge.
- Torch dimming: `TorchService.levelSteps()` / `setLevel()`; Android `torchLevelSteps` /
  `setTorchLevel` (Android 13+ `turnOnTorchWithStrengthLevel`, >1 strength level), iOS
  `setTorchModeOn(level:)`. Levels quantised to ≤ 8 steps (≈ 8 native calls per fade).
  Without dimming Flash keeps its on/off behaviour.

## Keys (all clamped)
`fe_fade` (0/1, default 0), `fe_fade_beats` 0.75–3 (1.5), `fe_fade_min_ms` 300–1000 (450),
`fe_fade_max_ms` 800–3000 (1600), `fe_fade_gap_ms` 334–1000 (400).

## A/B expectation
Field test, not an alternating A/B (owner judges by eye): with `fe_fade=1` the webapp's Flash
show-log panel shows one `fx` per beat (≤ 150 BPM), "too fast" 0, torch-on share ≈ 60–80 %;
Even rhythm should move up because every beat is used (no 1/2/4 hold switching).

## Unverified
Native code not build-checked here (no Mac / Android SDK in the cloud). iOS torch level calls
need `lockForConfiguration` per step — latency on the phone unmeasured.

## Tests
`test/features/visualizer/flash_fade_test.dart` (14, incl. ≤ 2.5 rises/s at 60–240 BPM, flag
off = identical trace, no dimmable torch = legacy).

## Revert
`fe_fade` = 0.
