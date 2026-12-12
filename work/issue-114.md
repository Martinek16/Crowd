# issue-114 — Flash goes dark on brief tempo uncertainty

## Field (1.0.0+154, iPhone 12, 2026-12-12)
Flash session ed76d48e (36 min, loud music, -13 dB): 19 `swap_drought` findings of 6-22 s
while the music played. Live `fe_no_pulse_off` = 1 turns the torch off on the first frame
without CONFIDENT PULSE (MusicalConductor) or without a trusted grid. Those frames come with
the tempo hopping between readings (bpm_jump findings in the same minutes: 131 -> 103 -> 86 ->
156 -> 200 at 837-843 s, 170 -> 125 -> 85 at 1079-1081 s).

## Change
`FlashEffect`: `fe_no_pulse_grace_ms` (default 0 = today, clamp 0-20000). Within the grace
after the last trusted beat a NO PULSE frame runs the slow keep-alive (>= `fe_untrusted_gap_ms`,
1.5 s) instead of forcing the torch off; a NO PULSE that outlasts the grace goes dark as before.
Silence is untouched (still off at once). No trusted beat yet = no grace.

## A/B expectation
Flash sessions: fewer `swap_drought` findings during music; no change in silence (torch off
within 1.5 s). Suggested value 8000.

## Tests
`test/features/visualizer/flash_no_pulse_grace_test.dart` (legacy at 0, keep-alive in grace,
dark after grace, toggle gap, silence, cold start, reset, clamps).

## Revert
`fe_no_pulse_grace_ms` = 0.

## Trade-off (QA)
Speech or vocals right after music now get the slow keep-alive (1.5 s on/off) for up to the
grace instead of a dark torch — the blinking `fe_no_pulse_off` was added to avoid. Watch it in
the field; lower the grace if it shows.
