# issue-134 — Flash on Basic's cadence, clean Pulse rings (dark)

## Owner ask (2026-12-17, thread "Analiziraj Basic, Flash in Pulse")
Basic is the reference (9.3/10 on 165). Flash = the same logic as Basic, on the torch. Pulse =
simple rings, steady colours. One build, each change behind its own flag, default OFF.

## Evidence before the change (165 telemetry, webapp)
- Flash gaps: 2-beat 85 %, 4-beat 9.6 %, 3-beat 2.8 % (Basic 96 / 1 / 2). Cause: Flash's own
  1/2/4 stride (75/150 BPM thresholds), kick anchor, EffectBeatGrid fallback.
- Pulse: brightness from `brt_env` (0.65–1.0) + ring opacity from intensity = colour/brightness
  pumping; sharp mode evicts rings mid-screen.
- 165 A/B: `pe_adapt` + `fe_kick_anchor` worse → both stay OFF.

## Change
- `ShowClock.strideEdgeThisFrame`: true on the frame Basic's BarCadence would swap (tickBasic,
  tickFastStart, tickStandalone); false on silence/reset.
- `MusicalFrame.clockBeat` / `clockStrideEdge` / `clockLeading` (host frames: host beat / false).
- Flash `fe_basic_cadence`: toggle on `clockStrideEdge` only, floor `fe_bc_min_gap_ms` (600,
  334–1500) + safety seam; hold otherwise; OFF after 1.5 s real silence; pure ON/OFF. Host-driven
  frames (group client) keep the legacy path.
- Pulse `pe_clean_rings`: spawn on `clockBeat` only. Stride 1 → 2 above 150, back below 140.
  `n` 2 → 3 above 105, back below 95. Life = n × stride interval (600–6000 ms), constant speed,
  width = 0.40 · spacing (`cleanRingWidth`), opaque B over A, max 8 rings (skip spawn, never
  evict). Screen brightness steps to the ceiling (no `brt_env`); silence dim kept.
- Not done (on purpose): deleting legacy Pulse paths — with `pe_sharp=0` the legacy path is the
  default, so removing it would change default behaviour. Separate cleanup after the A/B.
- Tempo `tempo_bex_only` / `tempo_weak_guard`: NOT added. Offline (corpus, live config) BEX-only
  total 65.35 → 65.64 but real_waltz_blue_danube −3.1, synth_song_24 −3.6 (> 2-point gate).

## Tests
`test/audio/show_clock_test.dart` (stride edge = Basic's swaps, every 2nd beat at 72–175 BPM,
cleared by silence/reset); `test/features/visualizer/basic_cadence_clean_rings_test.dart` (22).

## Offline eval
`tools/eval/effects_eval.dart` (EFX_JOB) — A = config, B = A + flags. Results in the PR.

## A/B
Per session (`alt_per_session=1`), stop rule 4 sessions per arm ≥ 20 min, same effect.
Revert: `fe_basic_cadence=0`, `pe_clean_rings=0`.
