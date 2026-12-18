# issue-138 — Pulse rings even in screen area (dark `pe_cr_area`)

## Owner ask (2026-12-18, set 4)
Ring count/width from tempo, a constant share of colour B on screen (against the 29 → 50 %
"bangs" seen from afar), and a new metric in effects_eval. Opacity stays 1.0 (no shade
mixing). No-pulse parts: a calm colour. No drop waves.

## Evidence
Clean rings (issue-134) move at constant radial speed with width 0.40 · spacing. A ring near the
centre is a small annulus, one near the edge a big one, so the B share of a 390×844 screen moves
with the ring phase. Field traces, arm A: B share p05–p95 31.5–48.1 %, mean swing within one ring
interval 10.5 points.

## Change
`PulseEffectV2` (`pe_cr_area`, `pe_cr_b_share`): ring centre in u = rectDiscShare(r) runs
−h → 1 + h at constant speed, h = share / 2n, centres 1/n apart (life = (1 + 2h) · n · interval).
A periodic pattern with a whole number of periods over u ∈ [0, 1] covers exactly `share` of it at
every phase, so the B share is constant. r(u) from an exact rectangle–disc area function, inverted
into a 257-point table per screen size. n stays 2 / 3 (95/105 BPM hysteresis): exact constancy
needs a whole n (a fractional n swings again, e.g. n = 2.5 → 32–48 %); rings in flight keep
their n. Not changed: opacity 1.0, spawn timing, no-pulse behaviour (no new rings, plain A).
`cleanBShare(Size)` for eval/tests.

## Tests
`test/features/visualizer/pulse_area_rings_test.dart` (11): rectDiscShare exact (πr², point
count, symmetric, monotone); off swings > 10 points; on constant at 90/128/160 BPM (±1 point);
share key + clamps; ±20 ms beat jitter within ±3 points. Breaking it (no 1 + 2h travel, or born
at c = 0): 5 tests fail.

## Eval (effects_eval, 6 Android field traces, live row 39 + pe_cr_area=1)
b_swing 0.105 → 0.027, b_sd 0.053 → 0.035, p05/p95 0.315/0.481 → 0.367/0.431, b_mean 0.398 →
0.399; rings per min, CV and whole-stride share identical. Basic corpus eval unaffected (Pulse is
not in run_eval).
