# issue-120 — Pulse: rings shaped by tempo and energy (dark `pe_adapt`)

## Field / owner
Owner 2026-12-13: Pulse looks wooden on the beat and jumpy; opening speed, time on screen and
number of rings should follow the music. First Pulse scores 7,3–7,6/10 (3d92231d, e9a6b5b0,
5a4a69c0). Sharp mode (`pe_sharp`) today: ring life = one beat capped at 800 ms, ≤ 2 rings,
full alpha, fixed ease 2.0 — at 70 BPM a ring darts out in 800 ms and the screen sits empty.

## Change
`lib/features/visualizer/pulse_ring_plan.dart` (pure) + `PulseEffectV2._sharpBeat` uses it when
`pe_sharp` AND `pe_adapt`:
- energy smoothed over ~2 s on the injected clock;
- spacing = fewest of 1 / 2 / 4 beats ≥ 0.9 · target (1100 ms quiet … 380 ms loud) and ≥ the
  400 ms spawn floor; chosen on the bar line only; a drop rings every beat for 4 beats;
- life = spacing · (2.2 quiet … 1.4 loud), 600–2600 ms ⇒ 1–3 rings overlap on screen;
- ease 2.6 … 1.4, alpha 0.6 … 1.0, thickness 0.6 … 1.0 (× 1.3 downbeat / drop); ≤ 3 rings.
Beat edges are unchanged (the beat source fix is a separate thread).

## Keys (clamped)
`pe_adapt` (0/1, default 0), `pe_adapt_quiet_gap_ms` 700–2000 (1100), `pe_adapt_loud_gap_ms`
400–700 (380 default sits below the clamp only as the built-in value; remote values are clamped).

## A/B expectation
Owner judges by eye. Webapp Pulse show-log panel: ring gaps of 1 / 2 / 4 beats with stride
changes only at bar lines (fewer "uneven" pairs); "too fast" 0.

## Tests
`test/features/visualizer/pulse_ring_plan_test.dart` (9: density only on the bar line, ≥ 400 ms
spawns at 180–240 BPM, overlap 1–3 at 60–175 BPM, flag off = identical sharp trace).

## Revert
`pe_adapt` = 0.
