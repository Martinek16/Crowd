# issue-177: one director, calm without a beat, wide brightness (milestone 2)

Behind `scg_enabled` and `ube_enabled` (default and live 0), meant to run with `smc_enabled`
(issue-175). All off = byte-identical to the code before (bench 78 of 78 tracks, eval 78 of 78).

## What was tried first and dropped
`ums_enabled` as the director, as the plan had it: its sections change 16.6 times a minute on the
recordings, its Basic path went around the master clock (Pulse 207 s over 3 changes a second), and
`make eval`'s score fell 74.55 -> 73.31. `stc`, `hmt` and `hcg` on their own change nothing
measurable. So `ShowState`, which is live, stays the one director and the others no longer reach the
effects or the light while it is on. With all four switched on beside it 76 of 78 tracks are the
same event for event (the rest: the analyzer's own drop / breath flags). Candidates for milestone 3.

## What it does
- `SpeechCalmGate`: evidence for a beat = mean of the beat model's confidence and `TempoSureness`,
  falling with 1 s, rising with 0.3 s. Under 0.50 for 2 s = hold, under 0.60 for 1.5 s = slow
  (a change every four beats). Open again at 0.90 for 0.6 s; from 0.70 for 1 s to the slow pace.
  Before any beat was heard it holds after 0.3 s.
- No speech model (owner 2026-12-23). `SpeechCalmGate.speechScore` is the place for one: it can only
  make the hold quicker, never stop music with a clear beat.
- Held: Basic stands, the torch is off, Pulse and Flow make nothing new, the brightness breathes
  (6.4 s). No watchdog, wake or texture change without a beat.
- The music's first hit opens it on the same frame; if the low end does not stay (0.6 s) it was a
  word and it closes.
- Brightness: three levels (quiet 0.43, usual 0.63, loud 0.82 = about 8, 25 and 55 % of the panel's
  light) and a peak (1.00; 6 s when the music steps up to loud or drops, at most one per 30 s; owner
  2026-12-24), no-beat breathing from 0.50, one glide between two and then still. At most 0.072 in 100 ms. The old wiring encoded the gain twice (0.5 looked
  like 0.8); fixed under the flag.

## Measured (computer only, not on a phone)
78 recordings, master clock on in both columns, gate off -> on:

| | Basic | Pulse | Flash | Flow |
|---|---|---|---|---|
| within 50 ms of the beat | 92 -> 92 % | 91 -> 91 % | 92 -> 92 % | 91 -> 91 % |
| even 10 s windows | 96 -> 95 % | 99 -> 98 % | 96 -> 96 % | 98 -> 97 % |
| changes a minute in speech | 58 -> 6 | 120 -> 10 | 59 -> 7 | |
| changes a minute, no beat labelled | 52 -> 31 | | 52 -> 32 | |
| seconds with more than 3 changes | 0 -> 0 | 0 -> 0 | 0 -> 0 | 0 -> 0 |

- The synthetic speech recording has 1 change at its start and then none. The 23 in the real one lie
  mostly at 34-41 s and 50-57 s, where the model is 99 % sure of 125-130 BPM (music under the voice).
- After a part without a beat the first change comes after 0.7 s (median of 51), over 3 s in 9.
- Brightness: 0 steps over 0.08 in 100 ms on all recordings; mean 0.79 with a beat, 0.61 without.
- `make eval`'s scoring with the model 74.55 -> 77.06 (calm 6 -> 17, brightness 98 -> 95, time to
  the beat after a break 67 -> 62); without the model 66.37 -> 67.69.

### Miha's hard shows on 188 (`tools/bench/phone_show.dart`)
The show logs through the real engine, effect and brightness; beats and onsets are rebuilt from the
log, so this says how often and why something changes, not whether it was on the beat. Phone ->
replay with 188's settings -> replay with the new code:

| | forced changes (wd, wk, tx) | brightness steps | changes a minute without a beat |
|---|---|---|---|
| 15fa1819 Basic | 8 -> 9 -> 1 | 0 -> 3 -> 0 | 46 -> 40 -> 5 |
| 88033e02 Basic | 9 -> 16 -> 0 | 6 -> 12 -> 0 | 44 -> 30 -> 12 |
| afea40ae Pulse | 0 -> 0 -> 0 | 6 -> 10 -> 0 | 49 -> 34 -> 9 |
| 662ceed1 Flash | 0 -> 0 -> 0 | 0 -> 21 -> 0 | 57 -> 50 -> 19 |

The one left (15fa1819 at 96.7 s) is the safety net in music: the evidence is 0.74-0.90, the model
jumps between 94 and 187 BPM and the clock gave no beat for 5 s. Kept on purpose.
"Without a beat" here is judged from the log (both measures under 0.6 for 2 s); most of what is left
are the seconds in which one of them is already sure again, and the 4 s after a loud hit.

## Open before the flags go on
- The eval gate (no track more than 2 points down) is NOT met: 13 tracks with the model, 12 without.
  mountain_king -10.0, song_20 -9.4, song_1 / fotf_edm / songwriter / waltz / song_16 / song_5 about
  -5, song_15 -4.1, song_22 -4.0, song_7 -3.4, ballad_72 -2.2. Two reasons: a labelled "no beat"
  part in which both measures still hear one, so the light is not dimmer there (50 points of that
  part), and a slower first beat after a break (song_1 0.5 -> 5.6 s).
- Solo piano and guitar still change with the beat the model follows. Asking also for drums (how
  much the lowest band moves) brought 31 -> 25 a minute, but Basic's even windows fell under 95 %
  and no iPhone recording exists to check that measure on. Taken out again.
- waltz_blue_danube stands 11.6 s, running_breakdown 8.8 s: both measures lose the beat there.
- The noisy-harmony rule (`chromaEntropy > 0.88`) is covered by unit tests only: the recordings have
  no chroma.
- `ube_enabled` acts for a host that opened the show without guests (the app has no solo start, so
  until 191 it never ran). Guests get one panel number; while they are in, the host paints that light.
  Not on a phone: whether the panel number is linear in light, heat, battery, the status overlay.
  Torch (`fe_torch_follow`): 12.5 / 25 / 50 %, peak 100 %. `make eval` not run (no corpus audio in the cloud).
- Flash is dark while held (torch off, black screen), as decided; where the hold is wrong (the
  waltz) that is 11.6 s of dark.
- Groups: fixed (kShowHoldFlag bit 6 on syncTick byte 74, backward compatible): while the host
  holds (`locked || holds || over`), host suppresses `isBeat`/downbeat and sets `kShowHoldFlag`
  (0x40), forcing an immediate syncTick; Pulse/Flow guests get zero beats and inverted Flash guests
  turn OFF at 0 ms instead of waiting 2.5 s.
- Leaving wide brightness (`_wideLed: true -> false`, e.g. switching into Flash or disabling
  `ube_enabled` mid-show) now resets `_contentGain = 1.0` and `_lastUnifiedOsCap = -1.0` so the
  screen can never stay dimmed. `_wideLightShow` also excludes `EffectStyle.flash`.
- Flow makes no new glow while held, but its colour tide keeps flowing at the tempo.
- Not on a phone: the take-over from panel to painted brightness (iOS' panel scale is not linear),
  the look of the breathing and of the wide range on an OLED, and heat.

## Review (qa-specialist, a750b698)
Merge switched off: go. Phone try with the flags on: no-go, four major points. Fixed after it, each
with a test: a doubtful beat with no grid stood still with nothing moving (the brightness now always
breathes there, and a calm part with a beat keeps the safety nets); a late frame could move a drop's
light by 0.18 (now at most 0.072); the panel went up before the paint came down at take-over. Not
changed: Flash dark while held. The phones send confidence 0 without a tempo where the recordings
have none: the screen now hands on "none", so the measurements hold for the phone. The fixes have not
been reviewed again: do that before the flags go on.

## Tools
`tools/bench/phone_show.dart` (show logs through engine, effect and light, before and after),
`tools/bench/director.dart` (engine rows per 100 ms), `tools/bench/phone_calm.py` (counts in a log).

## Audit 190: start and the no-beat gate (all off by default)

- `smc_no_model_hold_ms` (2500..5000): the iPhone's model first spoke after 3.2 s.
- `smc_start_fold_bpm` (0 = off, 140..200): a show does not start above it.
- `scg_first_hold_ms` (300..20000): how long before the first sure beat the gate waits.
- `scg_open_conf` (0 = off): the model alone this sure for 1 s ends a hold.

Bench (78 recordings, model on), gate off -> gate as in 190 -> gate with 8000 / 0.7:
speech changes a minute Basic 58 -> 7 -> 10, Pulse 120 -> 11 -> 17; tracks with no change
for over 5 s at the start Basic 1 -> 6 -> 2, Pulse 0 -> 5 -> 2; gaps of 6 s and more in
music Basic 0 -> 2 -> 2, Flash 0 -> 2 -> 1.

Replay of Miha's starts (`phone_show.dart`; beat ages are rebuilt, so only arms compare):
- start fold 150 + 5 s wait: b722 shows 86-96 from second 3 instead of 176-190 until second 14;
  751c shows about 86 instead of 174 in seconds 5-15.
- the gate with 8000 / 0.7 still stands 6.7 s and 11.1 s at 751c's start: it stays off (row 57).
- `fe_torch_follow` (off): Flash torch takes the brightness step when it turns on. Not on a phone.
- Paradise City: `fe_fast_double` (off) on the model's raw tempo never fired while it had to hold
  `fe_fast_in_s` (30 s); it now has its own 8 s. Piano doubling (November Rain): no signal, the
  model itself says double.
- `make eval` not run for these flags (needs the audio on Miha's PC): required before merge.
- Replay on b722 (e7b9e00c): every beat at 301-358 and 360-400 s (gaps 1.14 -> 0.56 s), never in
  the calm intro, 751c unchanged, no second with more than 3 changes.
- Bench, start flags (78 tracks, gate off): fold 150 alone leaves the start as it was; the longer
  model wait moves the first change later on 9 tracks (5000 ms: from 3-4 s to 6-7 s), 3500 ms on 1-2.

## The start and the stop after it (751c, b722)

- A start needs a second witness: besides two beats of the model, steady hits (`TempoSureness`
  at least 0.6). Until then the first colour stands and the brightness breathes, at most 10 s.
  On with `smc_start_fold_bpm`; 0 brings back the old start.
- The learned noise gates (Basic and the conductor) took even, quiet music for the room: 751c
  stood at 18-22 and 23-28 s. They stay open while the master clock hears its beat (`smcHeard`).
- 751c: eight changes at about 86 BPM until second 15 -> none; first change 9.8 s at 130 BPM (the song
  settles at 120-123 from second 37); longest stop 4.5 s -> under 3 s. Seconds 16-31 still run at
  100-108: the model names that tempo. b722 and four older shows: same start.
- Bench, 78 recordings: 74 start the same; four without drums (fingerpicked guitar, nocturne,
  waltz, single piano chords) start after 9-11 s instead of 6. On the beat 94 / 88 / 93 % in
  Basic / Flash / Pulse as before; changes without a beat 50 -> 50, 51 -> 51, 93 -> 95 a minute.
- Tried and dropped: `se_rms_gate_enabled` = 0 ends the stops too, but on the beat 94 -> 76 %.

## Evaluation sees the new engine (2026-12-24)

`make eval` now runs the bundled settings (row 58) with the beat model, scores Basic as before
and reports Flash, stops, changes without a beat, double tempo and the replay of shows 751c and
b722 (tools/eval/README.md, "Reported, not scored"). Score, weights and gates are unchanged.
No app code changed.

First measurement, 78 recorded traces (computer, Android DSP and model; not a phone).
"188" is build 188's own code (54077b5) with row 53; today's code with row 53 gives the same
numbers. "191" is dc3e5c1 with row 58.

| | 188 | 191 |
|---|---|---|
| total score | 66.35 | 74.37 |
| on the beat (Basic) | 69.0 | 90.5 |
| first stable change | 31.1 | 69.0 |
| double tempo, share of music | 6.5 % | 4.5 % |
| half tempo | 2.1 % | 3.4 % |
| Basic changes a minute without a beat | 52.8 | 52.5 |
| Flash switch-ons a minute without a beat | 26.3 | 26.1 |
| Flash switch-on asked before the beat (median) | 49 ms | 96 ms |
| Flash switch-ons within 70 ms of that | 84 % | 92 % |
| stops over 4 s in music | 0 | 0 |

55 tracks score more than 2 points higher, 4 lower: piano_s1_chords_room -8.3, halftime_140
-6.5, accel_break_decel -4.2, song_20 -3.7. The torch delay of the iPhone is not known, so
whether 96 ms early is right needs a slow-motion video.

A/B of real shows: `tools/eval/ab_sessions.sql` (read-only; README "Real shows, A/B").

## Softer hold in quiet playing: tried, not taken (2026-12-24)

Phone shows on 191: many long waits in audible playing are one grid change blocked by `bl_heard`
(no onset in 2 beats). Tried: an onset counts for 4 beats while the clock hears the beat and the
beat model is at least 0.6 sure. Not committed: separate review NO-GO.

- 78 tracks, row 58: waits of 4 beats and more 1.5/1.9 -> 1.4/1.7 % (Basic/Flash). Total
  74.37 -> 74.63 comes from one track (accel_break_decel +19.8), so no real gain.
- It loosens where it must not: most released changes fell in no-beat stretches of the
  references, among them speech (speech_new_may_day 32 s) and just after a beat stop. The model
  stays sure for a few seconds after the beat ends, so its confidence cannot guard this.
- edm_running_breakdown -2.7 (over the 2-point limit).

Basic beat source: nothing to change. In d2f7/e855 97 % of changes came from the one clock, and
it let go only around near silence. What the webapp shows as a source change is mostly the change
on the first hit after a quiet moment (97 of 5555).

## Bar move only where the sequence already broke: tried, not taken (2026-12-24)

Master clock, `BarCadence.onMaster`: instead of moving to the downbeat after 16 beats beside it,
move only after a change was not shown. No key, computer only, 78 tracks, row 58.

| | 191 | trial |
|---|---|---|
| 3-beat steps, Basic / Flash | 0.77 / 0.94 % | 0.25 / 1.13 % |
| changes on beat 2 or 4, Basic / Flash | 24 / 25 % | 47 / 51 % |
| total score | 74.37 | 74.35 (synth_song_23 -14) |

Speech and no-beat changes about the same. In steady music the sequence hardly ever breaks, so
the count stays where it started. Engine left as 191; not replayed on phone shows or reviewed,
since nothing is taken.

## Show log: numbers that were missing (2026-12-24, logging only)

`tick` rows: `rf` / `sl` = usual loudness and loudness now, what "the music is over" (`ov`)
compares; `ps` = beat source of the last grid or hit change, also for Flash (`bl_ps` had it for
Basic only); `bi` = beat in the bar (0 = first), `bs` = 1 when the first beat is sure. `swap:*`
rows carry `bi` too. No behaviour, key or database change.
`tl` / `th` = lamp level sent last / highest since the row before (0-1), once the lamp is used.
Screen brightness needed nothing: `b` is already on every `tick` row (10 Hz).

## Night of 2026-12-25: standstills, the start, Flash numbers (for the build after 192)

Numbers before and after are in `work/overnight_run_state.md`, section A2. No new key.

- **End of a show.** A noise under a second in all no longer starts the 120 s of quiet again
  (`quiet_auto_close.dart`).
- **"Music over" (`ov`).** Under `sst_quiet_enabled`: unbroken sound with at least 40 % of the
  music's share of low end, 20 dB above the quietest the room has been, is still music, however far
  under the loud part. Before, an outro at 7 % of the level stood still for 31 s.
- **NO PULSE (SPEC R1, gap G11).** Under `sst_quiet_enabled`, with a model on the phone: 0.8 s
  under confidence 0.3 = the light breathes on its step and the count of the colour watchdog stands
  still (`se_wd_respect_hold`). It does not start again from zero: the review showed that a doubt of
  a second every few seconds then switched the net off for good. Flash keeps the watchdog. On
  a critically hot phone nothing changes.
- **A start on weak readings is a guess**, for 5 s. The first reading of 0.5 and surer replaces its
  tempo when it is more than 6 % away. One corpus track of 78 starts better (halftime_140), no phone
  show starts differently.
- **Rejected: the double tempo by share.** Counting the readings that name the double, instead of
  asking for 12 s without a break, freed two tracks (+18, +13) and broke two that are at the right
  tempo (-20, -19). The model names the double there just as plainly. Dropped after one try;
  song_20 stays at 86 for 171 BPM (-3.7 against 188, its changes are on the beat).
- **Flash numbers in the show log.** `swap:fx` rows: `dl` = ms the torch gap held the change back.
  `held:lost` = a change that never came because the light was wanted as it was before the gap was
  over, `dl` = how long it waited; both left out in Comfort mode, whose longer gap they would show.
  `tick` rows: `tw` = longest time the phone took to switch the
  lamp on since the row before (ms, call to answer), `tx` = refusals. Why Basic inside Flash held a
  change was there already (`held:*`), and so were the lamp's own times for a whole show
  (`torch_sum`: `t_lat_p50` / `t_lat_p95`). What the eye sees after the answer needs a camera.

## 1.0.0+192, second build (2026-12-25)

The owner wants tonight's work as 192, not 193. A first 192 (ed23b01: brightness and logging only) was
sent on 2026-12-24; the database has no show of it. If one turns up, `show_logs.git_sha` tells them
apart. This build (f033caf, run 51732180447) also drops the setting "Brightness follows the music" (always on now) and tells a
Flash guest that its host is gone, in the words the other effects already had, on black.
Corpus 75.26 with live row 59, the bundled config is the same row.

- 2026-12-26 torch punch (no new key, part of `fe_torch_follow`): a sudden hit (`ShowState.punch`) raises a lit
  torch to full until it goes off; rise only, so no added flash. Replay b722 (Flash, 190 log): flashes at full
  9 -> 73 of 623. A hit must also beat the loudest of the last 4 s, so a slow steady kick is none (review finding). Screen loud level following loudness was tried (4 thresholds on 751c/b722) and left out: no
  rule made the loudest parts brightest without lighting most of the show. Not on a phone, `make eval` not run.

## Three tracks lower on 192 than on main (2026-12-25, after 192)

- **synth_song_23 (70 BPM, 66.4 → 41.7).** Shown as 140 all along, on main too. New since main is the fast
  pace: loud, sure and "fast" for 30 s, so from 37 s every 140-beat changed, twice per real beat, also in the
  break. The model does name 70 for half a second at 34.6 s and often later; `fast_pace.dart` looked for a slow
  tempo only in the shown one. Now also in the model's own: 64.7. Tries: evidence only blocks a new start (no
  gain, the request was already running); it also ends the request (this one); 1 s of evidence instead of one
  sure reading (no gain on this track). No fourth. What the limit costs: on the phone shows 1cfd, d0e5, e855 the
  model names the half again and again; in 3ba0 and 4735 two to three short readings slow the pace for
  2-3.5 minutes (4 % and 1.5 % fewer changes in the show).
- **synth_song_20 (170 BPM, 72.6 → 60.6): no change.** Starts at 86 for 28 s. The model says 167-176 from 4.5 to
  8 s and then 86 from 9 to 18 s; above 165 a start is halved. Both ways out were tried before and rejected
  (they break waltz_90, guitar_strum, x3_96). Its changes in that time come on every fourth real beat.
- **mountain_king (67.4 → 65.3): not a fault.** The metric wants the part without a beat darker than the rest.
  Here that is the loud ending (134-150 s, ten times the level of the first 80 s), and the brightness
  follows the loudness: 0.82 there, 0.63 at the quiet start.

- 2026-12-26 screen punch (no new key, part of `ube_enabled`, host alone, Basic/Pulse): a sudden hit glides the
  painted light to full at the drop's rate (0.72/s), for 0.5 s including the rise, falls at 0.12/s; it takes a place in the 3 per second budget and needs the master clock (smc_enabled). Not in Comfort mode, on a
  group's panel number, or while the beat or music is gone. Replay 751c (Basic): hits reaching 90 % of the
  range 1 -> 68 of 68, time near the top 1 -> 9 %. Not on a phone, `make eval` not run.

## Combined check for 193 (2026-12-25)

- A spoken word could still lift a lit torch to full (no beat, or music gone). The torch now follows a
  hit only where the screen does (`ShowState.litPunch`).
- Eval 75.63 (192: 75.26, main: 65.58). Against 192 one track is down more than 2,
  songwriter_slow_lane_drums_enter 53.3 -> 48.3: the screen's hit rise, counted as beat-locked
  brightness. Kept, it is what was asked for.
- Seen in code, older than 193, not changed: a guest that slept through the host's "live" messages can
  stay on "Paused" after it reconnects.

- 2026-12-26 punch delay: the 0.3 s loudness smoothing made the jump late. The punch now reads the frame itself
  (2.0x the last seconds, 1.5x the music, 1.15x the loudest frame of the last 4 s). Replay, tick to punch median /
  p90: 751c 209/628 -> 0/220 ms (68 -> 49 punches), b722 174/543 -> 0/377 ms (121 -> 117). New `punch` row in the
  show log.

- 2026-12-26 show 35552e63 (193 Basic) at 51:34: the 3 per second limit held (colour changes are painted by the
  limiter, not at the logged decision), but the hit rise took the last free place and colours were painted up to
  0.17 s late for some beats. `chargeGlide` now needs two free places, so a rise leaves room for the next colour change and
  with a change on every beat there is no rise. Test in `one_clock_test.dart` replays the moment.
  Whole show replay of the budget: paints over 50 ms late 22 -> 0, rises 141 -> 119 of 144.
- 2026-12-26 Pulse rings: since acc4561 (which removed the per-frame gate, that blinked rings out) no ring was in
  the flash budget. Rings alone stayed at 3 per second or under, with the hit rise 4 in one second happened once on
  show 7726a69d. Every ring now takes a place (`chargeRing`, no gap, master clock only), so the rise only comes when
  rings are over 0.5 s apart. Replay of 751c, b722 and 100-190 BPM synthetic input: 0 rings refused.
- 2026-12-26 follow-up (review): `pe_v2`, introCalm and adapt rings are booked too; in Comfort mode (2 per second)
  clean rings come every second beat above 115 BPM, so none drop out unevenly. Review PASS. `make eval` not run.
