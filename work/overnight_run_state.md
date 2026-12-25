# Overnight run 2026-12-25: shared state

Branch `claude/project-thread-21d8ys`, start point ed23b01 (1.0.0+192, already built and sent).
Code from tonight is for the build after it: no build and no build number change.

How to use: each agent edits only its own section, runs `git pull --rebase` before every push.
The repo is public: no show logs, device ids or keys in here. Shows are named by the first 4-8
characters of the session id only.

Hypotheses: at most 3 tries each. Drop one when the score does not improve or any track loses
more than 2 points, and write why.

## B: webapp and measures (`C:\Crowd\webapp`)

(Written by the webapp agent, added here by agent A: it cannot push to this repo.)

- STATUS: DONE, local only, branch `fix/archived-scores`, last commit 5bb3514. Not pushed, waits for
  Miha's yes.
- DOKAZ (the same 22 sessions, 188 / 190 / 191, before → after):
  - session rating unchanged: 8.53 / 6.8 / 8.34
  - old DSP score: 9.38→9.40 / 8.33→9.12 / 8.47→9.28
  - rejects per minute: 15.75→15.83 / 14.14→14.20 / 14.41→14.56
  - 303 tests and the build pass.
- SPREMEMBE: good_ratio kept apart on the new engine; window length from the median; duplicate `t_s`
  merged in processing (database untouched); a warning at 7200 beats; two scoring bugs fixed (the old
  score could exceed its maximum, a weak onset was not marked as not comparable); the new 192 log
  fields shown (tested on made-up rows only); both ratings in the overview and the version comparison
  (pages not viewed, a login is needed).
- ODPRTO: Q_total still counts on-beat, changes per second are about 1 % too high. Both left alone,
  because they would change stored results.

## A1: forensics of 12 shows, dsp_config candidate (read only)

- STATUS: DONE (2026-12-25 04:07Z). All 12 full phone logs read (build 191, row 58) and replayed
  on the computer (`tools/bench/phone_show.dart`); the replay gives nearly the same stops as the
  phone did (d0e5 18 vs 19, 4735 14 vs 14, d2f7 5 vs 5 stops of 4 s and more in audible sound).
- DOKAZ:
  1. Start 38 / 23 / 60 s is the time until the *named tempo* settles. The lights moved from
     6.5 s (7f5b), 1.7 s (1cfd) and the first second (4735).
     - 7f5b: the model named 158 (right) from second 2, the clock started on one weak reading of the
       half (81, confidence 0.25) and may only go up after 12 s without a doubtful reading: half
       tempo until 18 s. In the quiet part at 26-38 s the model named 107 and the clock went along.
     - 1cfd: the model was sure (0.92-0.97) of 167, the song runs at 124 (4:3). Halved to 83 until
       the model changed its mind at 18-22 s. Nothing in the log could have told it sooner.
     - 4735: the model went back and forth between 136 and 200 (2:3) for 70 s; even steps, but at
       136, then 100. Same cause: the model, not the clock.
     - Beside these: 9bb3 (Pulse) ran its first two minutes at 80 instead of 161. The start rule
       (`smc_start_fold_bpm` 150) halves everything above 150. Wrong doubles at a start were
       171-200 (b722, 751c, 1cfd), right fast songs 158-162 (9bb3, 7f5b, e855).
  2. 31 s standstill (4735, 6138-6169 s): "the music is over" (`ShowState.over`). Before it the
     sound was at full scale for minutes, so the end of the song at 0.035 rms (-29 dB) was under
     15 % of the usual level; the model heard no beat (confidence 0.0). But the room itself is at
     0.0002: the sound was about 150 times above silence. The rule knows only the music's own
     level, not the room's. Same in d0e5 (32 of 59 s audible), 9c86 (26 s), e855 (16 s), 9bb3 (12 s).
  3. 120 s to the automatic end (e855): one single noise of 0.1 s at 1605.4 s (rms 0.0031, limit
     0.003) started the count again; end at 1725.6 s = 120.2 s later. Before it one at 1562.4 s
     (0.2 s). Same in 3ba0 (last noise 3335.6 s, end 3455.8 s). Any one frame resets it.
  4. Tempo "Dart vs published": the shown tempo follows the beat model, the Dart number is the old
     onset counter, now only a fallback. It settles on a half, 2/3 or 3/4 (163 -> 82, 150 -> 99,
     134 -> 105). In 105 stretches of 20 s where both were steady and differed, the repeat of the
     low end fits the shown tempo better 57 times, the Dart one 19 times (10 of these exact halves,
     which always fit too), 29 undecided. Not a fault of the lights; the webapp should not count it.
- CANDIDATE FOR 191 (prepared, NOT live): row 58 + `smc_start_fold_bpm` = 165 (now 150).
  - Corpus 74.31 -> 74.33, only one track moves (synth_song_2 +1.7), none down.
  - 14 phone shows: 9bb3 has the right tempo in its first two minutes (123 s corrected), all other
    shows the same, stops the same (72 / 72), b722 and 751c still start in the lower octave.
  - Way back: new row `active=false`.
  - Tried and not taken: `se_watchdog_max_hold_ms` 6000 / 7000 (corpus +0.4, but audible standstill
    on the phone shows 462 -> 503 / 517 s); `smc_start_fold_bpm` 0, 170, 172, 175 (waltz_90 -6 to -18);
    `smc_no_model_hold_ms` 2500, `bml_jump_dwell_ms` 1200 / 2500, `sst_wait_ms` 6000, `smc_r_phase` 0.002,
    `smc_sigma_w` 0.02, `se_wd_gap_hold` 1 (no gain or a track down by more than 2).
- DATOTEKE: none (read only).
- BLOKADE: none.

## A2: engine and telemetry (`lib/audio/*`, `visualizer_effects.dart`, `visualizer_screen.dart`, `lib/core/show_log*.dart`, `tools/eval/*`)

- STATUS: DONE on the computer (2026-12-25 04:50Z), in no build, no phone proof. No new key, live settings
  untouched. `flutter analyze` clean, `flutter test` 3629 passed, 6 skipped.
- DOKAZ (pred/po; "pred" = 192 with row 58):

  | | before | after |
  |---|---|---|
  | `make eval` total, 78 tracks (188 settings: 66.35) | 74.31 | 75.23 |
  | tracks down by more than 2 | | none (8 up) |
  | piano_s1_chords_room (188: 93.7) | 85.4 | 100.0 |
  | halftime_140 (188: 95.0) | 88.5 | 96.6 |
  | accel_break_decel (188: 82.4) | 78.2 | 98.2 |
  | song_20 (188: 64.4) | 60.6 | 60.6, open |
  | 14 phone shows: no colour change for 4 s and more in audible sound | 462 s | 435 s |
  | the same, 11 shows on the screen: neither colour nor light moves | 40 times, 238 s | 3 times, 12 s |
  | the longest of these | 30.8 s | 4.2 s |
  | changes without a reason (watchdog and the like) | 82 | 22 |
  | most changes in any one second | 3 | 3 |
  | end of a show after the music (e855 / 3ba0) | 1725 / 3455 s | 1563 / 3365 s |

  The 238 s are measured after the outro fix, so the real "before" is higher. The brightness turns
  about twice as often as before (1.6 → 3.4 times a minute), always as a slow glide. In one show (e855)
  the longest hold of one colour grew from 9 to 19 s; the light moves meanwhile.
- WHAT: five changes, in `work/issue-177.md` ("Night of 2026-12-25") and `docs/CHANGELOG.md`.
- REJECTED: double tempo by share instead of 12 s without a break (song_7 +18, song_15 +13, but
  guitar_strum_heart_on -20.5, x3_96_rolls -18.9): the model names the wrong double as plainly as the right
  one. song_20 therefore stays at half tempo for its first 28 s; its changes are still on the beat
  (on beat 74 → 87 against 188). Taking the start fold away would fix it and cost waltz_90 18 points.
- STILL TRUE: applause after a live song (d0e5, 1537-1564 s) holds the colours, the light breathes.
  For the Flash torch it is dark there, as in talk.
- REVIEW (`qa-specialist`): first a VETO: a beat doubted for a second every few seconds switched the
  colour watchdog off for good. Fixed together with seven smaller points, the second review passed.
  Known and left: a watchdog count that was nearly full when the doubt began fires right after it.
- DATOTEKE: `lib/audio/{show_state,master_clock_feed}.dart`, `lib/features/visualizer/
  {quiet_auto_close,unified_brightness_envelope,visualizer_effects,visualizer_screen}.dart`,
  `lib/core/show_log.dart`, `lib/platform/torch_service.dart`, `tools/eval/run_eval.dart`,
  `tools/bench/phone_show.dart`, tests beside them.
- BLOKADE: none. C can start.

## D: connection and sync (`lib/features/group_mode/*`, `lib/platform/channels/*`, `WifiAwareStub.swift`, `WifiAwarePlugin.kt`)

- STATUS: waits for A1
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## C: UI texts (`lib/l10n/*`, `home_pages.dart`, `settings_page.dart`, `home_screen.dart`)

- STATUS: waits for A2
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

## Waits for Miha's yes

(each agent adds its own lines)

- A1: new live settings row for 191 with `smc_start_fold_bpm` = 165 (fast songs of 150-165 BPM no longer start at half tempo).
- A2: the build after 192 with tonight's engine changes, then his phone test. The earlier end of a show
  after 120 s of quiet and the better first tempo have no switch, only the code as the way back.
