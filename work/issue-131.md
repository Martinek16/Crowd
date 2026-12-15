# issue-131 — Pulse rings follow the music (redefines dark `pe_adapt`)

## Owner (2026-12-15)
Pulse is too fast and does not hit the music. One ring per beat, no spam. Nothing fixed: ring count,
thickness and travel time follow the music — fast = more, thinner rings; slow = fewer, thicker.
When a new ring is born in the centre, the previous one must still be visible towards the edge.
Must look the same on all phones in a group.

## Before
Live row 39: `pe_sharp=1`, `pe_adapt` off, `pe_v2=0`. Ring life = one beat clamped 300–800 ms,
ease 2.0, ≤ 2 rings: 128 BPM = 470 ms, one ring visible; 70 BPM = 800 ms then an empty screen.

## Change
`lib/features/visualizer/pulse_ring_plan.dart` rewritten; `PulseEffectV2._sharpBeat` passes
`MusicalFrame.section` (host-shared in group mode).
- stride 1, 2 when a beat < 400 ms (> 150 BPM); drop: accented rings for 4 beats;
- N (rings on screen) = slow + (fast − slow)·clamp((bpm−80)/60) + (section − 0.5), [2, 3.8],
  chosen on the bar line (or at once on a drop);
- life = N · spacing, 900–4200 ms (128 BPM normal: 1.39 s ≈ 3 rings; 70 BPM: 1.71 s, 2 rings);
- thickness = 2.2/N · (0.8 + 0.4·E) (× 1.25 accent), [0.4, 1.6]; E = energyLevel stretched
  0.40–0.60 → 0–1, smoothed 2 s; brightness 0.7 + 0.3·E (accent 1.0); ease 1 + 0.5·section;
- ≤ 4 rings; a ring is evicted only after 70 % of its life.
Timing (N, life, ease) never uses the phone's own loudness → group parity.

## Keys (clamped)
`pe_adapt` 0/1 (0), `pe_adapt_rings_slow` 2–3 (2.0), `pe_adapt_rings_fast` 2–3.8 (3.2).
Old `pe_adapt_quiet_gap_ms` / `pe_adapt_loud_gap_ms` are gone (never live).

## A/B expectation
Owner judges by eye (near + 5 m). Webapp Pulse score vs the sharp baseline; `pu` one per beat.

## Tests
`test/features/visualizer/pulse_ring_plan_test.dart` (16): ≥ 2 rings on screen at 50–175 BPM in
every section, previous ring alive at each birth (paint loop, 70–145 BPM), one ring per beat,
≥ 400 ms spawns, density only on the bar line, timing independent of local loudness, clamps,
reset, flag off = sharp trace identical. Eval: drawing only, DSP untouched; flag off identical.

## Revert
`pe_adapt=0`.
