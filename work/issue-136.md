# issue-136 — Flash basic-cadence guards: no 1-beat gaps, blocked edge on the next beat

Status: implemented, dark (`fe_bc_min_beats`, `fe_bc_defer` default OFF). Unverified on a phone.

## Motivation (166 field, thread "Popiši efekte in podatkovni sloj", 2026-12-18)
- `fe_basic_cadence` (issue-134) fixed most 4-beat gaps, but sessions with many tempo jumps got ONE-beat gaps: aeef3e58 s1 251/3093, c899492a s1 200/8002.
- An edge blocked by the 600 ms floor or the safety seam was dropped (visualizer_effects.dart `_basicCadenceFrame`), leaving a 4-beat gap and flipping ON/OFF against the bar.

## Change (FlashEffect, basic-cadence mode only)
- `fe_bc_min_beats` (0 = off, clamp 1.0–4.0): floor = max(`fe_bc_min_gap_ms`, N beats at the frame tempo, tempo clamped 40–240). `FlashEffect.bcFloorMs`.
- `fe_bc_defer` (>= 0.5): a blocked stride edge is kept and fires on the next clock beat that clears the floor; a new stride edge or silence drops it.
- After a late (deferred) fire, the next early stride edge is dropped, not deferred again, so Flash cannot stay a beat behind Basic (QA round 1).
- Logged in `remote_cfg` as `febcb` / `febcd`.
- Not done: removing the "dead" Flash keys (`fe_tempo_stride`, `fe_no_pulse_*`, trust gate). They are dead only while `fe_basic_cadence` = 1; the revert path (`fe_basic_cadence` = 0) still runs on them. Remove after phone proof.

## Offline result (tools/eval/effects_eval.dart, live row 39 as A, 6 Android field traces, 201 music min; after QA round 1)
| gaps | A (live) | B1 = min_beats 1.5 | B2 = min_beats 1.5 + defer |
|---|---|---|---|
| 1-beat | 1.9 % | 0.0 % | 0.0 % |
| 2-beat | 96.4 % | 97.9 % | 97.6 % |
| 3-beat | 1.0 % | 1.3 % | 2.2 % |
| 4+-beat | 0.7 % | 0.7 % | 0.3 % |
| gap CV | 0.215 | 0.217 | 0.217 |
Pulse identical in all arms. Basic / `make eval` untouched (FlashEffect only).
Recommendation: field A/B with B1 first; defer trades 4-beat holes for 3-beat steps and is not clearly better.

## A/B expectation
Flash sessions: stride_hist s1 → ~0, s4 down, swap_interval_cv down; on-beat unchanged or slightly up.

## Revert
`fe_bc_min_beats=0`, `fe_bc_defer=0`.
