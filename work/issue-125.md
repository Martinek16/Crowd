# issue-125 — Pulse: two rings, never empty; Flash: loudness-shaped fade; per-effect sensitivity

## Owner (2026-12-13 16:20, build 159)
- Pulse: "the screen must never be empty; the beat spacing / tempo sets the speed; always about
  two visible — one closing while the next opens."
- Flash: "flash on the beat, then slowly close; brightness should follow the music, not just on
  and off like Basic." (`fe_fade`, issue-119, already does flash + fade but is OFF live.)
- Both: per-effect sensitivity, "not too much, not too little".

## Change (both dark, on top of ShowClock — beat edges come from `MusicalFrame.beatEdge`)
- `PulseRingPlanner` (`pe_adapt`, redefined; never enabled live): a ring every beat (every 2nd
  above 150 BPM, chosen on the bar line), life = 2 × spacing (600–3000 ms) ⇒ two rings on screen,
  speed = tempo. Energy shapes only alpha / thickness / ease. `fill()` keeps the screen from
  emptying: missed beat after 1.25 × spacing, NO PULSE at the last spacing (alpha × 0.5),
  silence every 2 s (× 0.3); when the last ring is about to leave, only the 400 ms floor applies.
  Removed: `pe_adapt_quiet_gap_ms`, `pe_adapt_loud_gap_ms` (energy-picked density).
- `FlashFade`: fade × 1.3 (quiet) … × 0.8 (loud), mid unchanged (1.5 beats).
- Sensitivity keys (clamped 0–2, default 1 = today's swing): `pe_adapt_energy_gain`,
  `fe_fade_energy_gain` — how strongly loudness moves the look around mid (0 = one look).

## A/B expectation
Owner judges by eye on 160 with `pe_sharp=1, pe_adapt=1`, `fe_fade=1`. Webapp Pulse panel:
one ring per beat, no "held" rows in music. Sensitivity is tuned from the owner's eye, then fixed.

## Tests
`test/features/visualizer/pulse_ring_plan_test.dart` (incl. 40 s run through beats, missed beats,
NO PULSE and silence: never 0 rings, ≥ 95 % of beat frames show ≥ 2), `flash_fade_test.dart`
(energy fade, gain 0 = one flash).

## Revert
`pe_adapt` = 0, `fe_fade` = 0.
