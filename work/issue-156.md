# issue-156: check before build 1.0.0+185 (2026-12-22)

Run on the test build (51a4f7d). Synthetic or recorded Android features, not a phone.

## Passed
- Nothing keeps changing more than 5 s after a song ends (13 real tracks + 20 s of room noise,
  synthetic noise), Flash torch goes out (`whole_show_test`).
- Never more than 3 flashes a second (78 tracks).
- Mic off in background, back after return and after a refusal; torch out on leaving
  (`show_lifecycle_test`, `mic_recovery_test`).
- Breaking the code on purpose is caught: torch off on leave, Flash off on silence, 334 ms torch
  floor, 3-per-second limit, colour watchdog.
- Exit, force update unlock, wrong value types in config: covered by their tests.

## Failed
- Flash uneven with false drops: 22 % of steps are not two beats (bench, 78 tracks); on a steady
  100 BPM kick a 4.2 s hole. `fe_bc_drop_grid` = 1 removes it in the test (on d71r4c).
- Speech and ambient sound change the show as much as music (about 1 change a second).
- Flash screen is not always black: white above thermal level 2, brighter under the status overlay
  (read in code).

## Not covered by a test
- Rear torch switched off when the phone is hot (breaking it passes every test).

## Only a phone can show
Real call during a show, iOS mic and torch behaviour, two phones connecting, heat and battery,
room sound, what the eye sees as "on the beat".

## Bench against phones (builds 182-184)
Flash unevenness and changes per minute agree. Basic odd steps: bench 2 %, phone 7-15 %, so the
phone has a source the bench does not reproduce. "On beat" cannot be compared: the webapp
measures against the app's own onsets.

## Still to do
Run the same list on the final commit (`/mnt/project-files/prebuild/`, bench from
`claude/project-thread-oo5ufm`).
