# issue-112 — Flash: black screen, torch only

## Ask (owner, 2026-12-12)
"pri flash effektu mora biti zaslon izklopljen ... čisto črn brez da se spreminja". Seen with
`fe_tempo_stride=1` live (row 21): the white screen flash (alpha 0.40-0.85 + afterglow) still
shows even with OS brightness pinned low.

## Change
`FlashEffect` reads `fe_screen_black` (dark, `>= 0.5` on, NaN / non-number ignored). When on,
`paint()` draws only the black base and clears the afterglow. Torch logic, stride, trust gate
and telemetry are untouched, so solo, host and group followers (all paint through FlashEffect)
get a black screen. No config key could do this before: the white rect was unconditional.

## Tests
`test/features/visualizer/effects_v104_test.dart`, group "Flash black screen": renders every
frame of 4 bars at 128 BPM and checks every pixel is 0 with the flag on (torch still toggles),
white still painted with it off, config parsing.

## Revert
`fe_screen_black=0`.
