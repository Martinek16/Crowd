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

- STATUS: running since 04:07Z
- DOKAZ (pred/po):
- DATOTEKE:
- BLOKADE:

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
