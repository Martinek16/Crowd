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

## Update 2026-12-22 19:00 UTC
- Heat: the rear-torch cut is now covered (`flash_heat_torch_test.dart`); it replaces the
  "Not covered" line about thermal above.

## Bench vs phone (paused to save usage)
- Phone (5 iPhone13,2 sessions, builds 171-184, 10 s windows): 9.5% of steps not 2 beats.
  Windows with no tempo jump or octave hold: 1.6%, same range as the bench. Tempo-jump windows
  carry 59% of odd steps, octave-hold windows 57% (they overlap). Frame rate, drops and heat
  show no link. Window-level association only; show-log JSONL not read.
- `legal_stride_share` counts 4 beats as legal. By that rule phone figures are 10.7, 2.4, 6.0,
  2.9, 3.4%.
- Trace perturbations (78 tracks): none realistic reaches 7-15%. Only -25 dB (15%, real phones
  are -11 to -26 dBFS) or missing native tempo (9%). Back-to-back songs without BeatThis: 4.8%.
- `scripts/ios_mac_install.sh` does not mention the BeatThis model (only `ios-ipa.yml`);
  unverified on a device.
- Next: read per-swap rows of those sessions, record one iPhone trace (`trace_on`) and replay it.

## Full check on 65ad72f (1.0.0+185), 2026-12-22 19:30 UTC
- analyze clean; full suite 3395 pass, 5 skipped (with the checks of this branch).
- Config = row 46 + sst, tempo_sure, fe_steady_pace, btl_half_fix, btl_bridge (migration NOT applied).
- Passed: whole show Basic/Flash/Pulse 100/128/170 (never frozen, never over 3 a second, torch
  out after the song), guest Flash within 3 a second, song end on 13 real tracks (last change
  0.9 s after), heat (critical cuts the torch; breaking it is caught), mic/torch on leaving.
- Bench (78 tracks), odd steps: Flash 0.219 -> 0.027, Pulse 0.205 -> 0.024, Basic 0.015 -> 0.028.
- Fail (old problem): speech still changes the show about once a second (145 changes in 149 s,
  156 without the switches; ambient 139 -> 107).
- Not checked: phone, two phones, video, look of soft/brightness changes, `make eval` (audio
  only on the owner's PC), screen tests run with default config.
