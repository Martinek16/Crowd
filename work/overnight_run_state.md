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

- STATUS: DONE, branch `fix/archived-scores`, last commit 5bb3514. Pushed on 2026-12-25 on Miha's yes,
  not merged.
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
- LIVE since 2026-12-25 04:52Z, on Miha's yes of 04:51Z: **row 59** = row 58 + `smc_start_fold_bpm` 165
  (was 150). Read back: the only difference; `min_app_version` 1.0.0.191, so 191 and 192 take it, older
  builds do not. Row 58 stays active below it. The bundled config and its fixture follow row 59.
  - Corpus 74.31 -> 74.33, only one track moves (synth_song_2 +1.7), none down.
  - 14 phone shows: 9bb3 has the right tempo in its first two minutes (123 s corrected), all other
    shows the same, stops the same (72 / 72), b722 and 751c still start in the lower octave.
  - Way back: `active=false` on row 59, row 58 takes over. Never `cfg_write.sh rollback`.
  - With tonight's engine: corpus 75.23 -> 75.26 (again only synth_song_2 +1.7), the 14 shows the same.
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

- STATUS: DONE on the computer (2026-12-25), in no build. **No phone proof**: no two phones, and the logs hold
  161 iPhone shows as host and not one as guest. No new key, live settings untouched. `flutter analyze` clean,
  `flutter test` 3665 passed, 6 skipped, together with A2.
- FOUND (code and tests on the computer):
  1. An iPhone guest could not find a room: its browser asked Bonjour without the text in which the room's id,
     name and address are (`.bonjour` instead of `.bonjourWithTXTRecord`; Apple forum 656570, 793555).
  2. Dart closes the whole socket after one refused packet. An iPhone with a free Apple ID refuses every broadcast,
     and the app broadcasts every second, so the working way was shut for about 2 s each time, again and again.
  3. The "Wi-Fi Aware" of the iPhone (DTLS) had no key and could never connect, but its sightings replaced the good
     address. The last sighting won over the better one, on Android too.
  4. Switching apps ended a hosted room ("show ended" to every guest) and made a guest forget its host.
  5. A join from a link that starts the app went out on a closed socket.
  6. One join was counted and answered up to three times; with more than 12 guests each got only a quarter of the
     messages, beats and colour changes included.
- DOKAZ (pred/po). `star_room_test.dart` runs the real group code for one host and up to 40 guests over a **made-up**
  Wi-Fi (2-6 ms plus a random queue, 1 % lost, broadcast up to 100 ms and 8 % lost). The numbers compare before and
  after, they are not measurements of a real network:

  | | before | after |
  |---|---|---|
  | colour change, 9 guests, 95 % within | 27 ms | 27 ms |
  | colour change, 30 guests, 95 % within | 114 ms | 28 ms |
  | the slowest single one, 30 guests | 311 ms | 178 ms |
  | shared clock, 9 phones, 95 % apart by less than | 5.6 ms | 5.5 ms |
  | 40 guests join at once: answers sent / most in 50 ms | 237 / 108 | 44 / 26 |
  | host back on another address, 20 guests: returned in 20 s | 0 | 20 |
  | the same: requests in the busiest 50 ms | 40 | 9-18 |
  | real sockets: packets through after a refused broadcast | none for 2 s | all |

  30 guests cost the host 400 messages a second instead of 242.
  The shared clock (Cristian/NTP, `ts2_enabled`) and the shared beat grid (`grid_sync_enabled`) are still off, as
  before: guests change when the host's message arrives. Under 50 ms on paper either way.
- ANDROID COMPILE (191/192, after the BeatML rename): all Kotlin of 192 (ed23b01) compiles with kotlinc 2.2.20,
  debug and release sources, 0 errors, 11 warnings. `WifiAwarePlugin.kt` has not changed since. Not checked: a full
  Gradle build and APK (its server is blocked here), and the Swift file only against hand-written Apple
  signatures; the first real check is the next iOS build.
- REVIEW (`qa-specialist`): no blockers, three points to fix (broadcast socket kept the old network after a network
  change, two starts at once made two sockets, docs) and seven notes; the three and three of the notes are fixed. A second,
  short review of those fixes passed.
- DATOTEKE: `lib/features/group_mode/{discovered_room,event_info_screen,group_controller,group_repository,
  guest_roster}.dart`, `lib/platform/channels/wifi_aware_channel.dart` (comments), `ios/Runner/WifiAwareStub.swift`,
  tests beside them, `docs/ARCHITECTURE.md`, `docs/DSP_CONFIG.md`.
  **Outside D's list:** `lib/core/udp_transport.dart` (finding 2), `lib/app/di.dart` (an iPhone always takes the
  Bonjour way), `lib/features/home/home_screen.dart` (one line, finding 4; agreed with the coordinator, tests in
  `test/features/home/home_background_test.dart`).
- ADDED BY A in `visualizer_screen.dart`: a Flash guest whose host vanishes while the light is on goes dark after
  5 s; the light that comes back with the host keeps the flash gap. The review found the same fault when the host
  leaves the show but keeps the room (its heartbeat goes on, the light stayed on without end): now dark at once,
  and the host sends no beat after "paused". Tests in
  `flash_black_screen_test.dart`, screen still black. `flutter analyze` clean, `flutter test` 3668 passed, 6 skipped.
  Two short reviews passed. Known and left: a guest that misses all three "paused" packets keeps the light on while
  the room lives.
- NOT DONE, waits for Miha: the same guest sees only black, no word that the host is gone (the overlay is held back
  for Flash).
- BLOKADE: none for C.

## C: UI texts (`lib/l10n/*`, `home_pages.dart`, `settings_page.dart`, `home_screen.dart`)

- STATUS: DONE on the computer (2026-12-25), in no build, no phone proof. No new switch, no new text key.
- DONE: Comfort mode says the local Flash name (sl, de, hr, id); with no network the join card says to turn
  on Wi-Fi; "Advanced" and the learning reset show in debug builds only ("Delete my data" stays in Settings).
- DOKAZ (pred/po, whole branch, C + A2 + D): `flutter analyze` clean; `flutter test` 3606 -> 3670 passed, 6
  skipped; `make eval` (78 recorded traces) 74.31 -> 75.26, no track down by more than 2, 8 up.
- DATOTEKE: `lib/l10n/app_{de,hr,id,sl}*`, `home_pages.dart`, `home_screen.dart` (one line), tests beside them.
- BLOKADE: none.

## Waits for Miha's yes

(each agent adds its own lines)

Answered 2026-12-25 05:20Z: a build with all of this as 1.0.0+192 (second build of that number, see the end of
`work/issue-177.md`), the switch "Brightness follows the music" goes, a Flash guest is told that its host is gone.
Not yet: the merge into main (after his phone test) and the direct link between iPhones.

- A2: his phone test. The earlier end of a show after 120 s of quiet and the better first tempo have no switch,
  only the code as the way back.
- D: one test with two iPhones, or an iPhone and any Android, on the same Wi-Fi with the new 192: join by
  code, switch apps on the host, turn the host's Wi-Fi off and on.
- D: iPhones without any Wi-Fi between them (Apple's direct link): possible with a free Apple ID, a bigger change.
