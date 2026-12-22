# issue-146 — music states: false drops, beatless colour change (dark)

Thread "Prepoznaj drope, tišino in govor". Everything is dark (default OFF).
Offline only (PC corpus and unit tests). Nothing is proven on a phone.

## Drops (full AudioAnalyzer replay, 80 traces)
35 labelled drops (starts of synth_song "drop" sections from the generator + 8 hand-known).
An earlier table with 8 drops recommended bdd_enabled=0; that is WITHDRAWN.

| arm | caught | false / 10 min |
|---|---|---|
| live (bdd + drop_rec + legacy) | 33/35 | 99 |
| bdd_strict=1 | 27/35 | 37 |
| bdd_enabled=0 | 11/35 | 26 |
| legacy detector alone | 7/35 | 2.8 |

Chance level (a random edge inside the 4 s window, 1-exp(-4*rate/600)): live ~48 %, strict
~22 %, bdd0 ~16 %, legacy ~2 %. Read "caught" against that. Events closer than 2 s are merged;
edges at re-entries after a breakdown are not counted as false (table above and prototype). Requiring legacy and
drop_rec to agree catches 0; a minimum gap or 12 s warm-up does not rescue bdd_enabled=0.

Prototype (not ported): small network on short-vs-long window ratios of bands/rms/flux,
2-fold held-out by track: 26/35 at 1.1 false/10 min, 27/35 at 1.8, delay about 0.3 s.
Trained on songs only and tested on the other generator + real tracks: 6/8, but 9-22 false
/10 min, so it does not generalise yet. It missed the one real labelled drop (edm_running).
Treat the 2-fold numbers as optimistic: one generator sits in both folds, the threshold was
picked after seeing them, and its refractory is 8 s (live 4 s). The honest figure is the
cross-generator one, with no real drop proven.
Needs real labelled drops and phone-mic traces. Script: project files dropwork/drop_model.

## Drops on real tracks (2026-12-22)
14 CC netlabel EDM tracks, 23 drops labelled by eye from spectrograms (about +-1 s), first
200 s each, 43 minutes, clean and through a simulated room + phone mic (which may be harsher
than a real phone). Window: -1 to +2.5 s.

| rule | clean caught / false | room + phone caught / false |
|---|---|---|
| live config (bdd on) | 18/23, 405 | 4/23, 48 |
| bdd_enabled=0 | 3/23, 50 | 2/23, 13 |
| legacy detector only | 1/23, 8 | 0/23, 2 |
| learned rule fitted on synthetic corpus, th .7 | 5/23, 1.2 per 10 min | 0/23 |
| learned rule with real tracks, held out, th .7 | 12/23, 7 per 10 min | 2/23, 3 per 10 min |
| low end gone >= 2 s then back (tuned on 7, tested on 7) | 5/11, 3 per 10 min | 2/11, 2 per 10 min |

None is good enough to switch on. Live fires about 9 false drops a minute on this music
(clean). Labels, scripts: project files dropwork/v11; audio on the PC (C:\Crowd\crowd_drop).

## "Beat gone, beat back" on the same tracks
17 of the 23 labelled drops have a beat gap before them (from the clean audio), 6 do not.
"Gone": low end under a share of its 30 s level for most of the last 1.5 s. "Back": low end
at that level again. Reference time = first strong low hit at the drop.

| variant | gap drops | other drops | false (clean + phone) | late, median / 90 % |
|---|---|---|---|---|
| fire on the first strong hit | 1/17 | 0-1/6 | 0-0.8 per min | about 0.05 s |
| wait for 0.6 s of low end, strict | 7/17 | 1/6 | 0.3 per min | 0.8 / 1.4 s |
| wait for 0.6 s of low end, loose | 10/17 | 4/6 | 0.8 per min | 0.6 / 1.5 s |

Parameters chosen on 7 tracks; the last two columns' split by test half is in the script
output (project files dropwork/v11/beat_gone_back.py). Firing on the first hit fails because
risers and stray hits inside the break look like the return. Not built into the app: the
target was under 0.1 s late. Beat This! was not tried (no model output in these traces).

## hcx (SwapEffect only, `hcx_enabled`)
No audible pulse (PulsePeriodicity clarity of the OSF < hcx_weak_clarity) and a live
harmonic branch: colour changes on HarmonicChangeGate's edge (>= hcx_min_gap_ms apart)
with a 1.8 s crossfade; otherwise it holds, also through short silences, for at most
hcx_weak_still_ms / hcx_max_still_ms, then the legacy paths and watchdog resume.
Pulse, Flow and Flash effects are not covered.

Arming: the path takes over only after 8 s without a clear pulse (also from start), and
hcx_weak_clarity default is 0.18.
Full 78-track eval off -> on: total 66.12 -> 66.30. FAILS the gate:
real_orch_mountain_king_accel -6.0, synth_song_7 -5.6, synth_song_21 -3.2.
Speech (real_speech_new_may_day from 28.75 s): 116 -> 36 changes; 20 of them before the
path takes over (31-48 s), 10 on harmonic edges from the voice, the rest still-cap.
Extra material (PC only, C:\Crowd\crowd_x; CC0 a cappella, CC BY-NC-SA rap from
archive.org pn031), changes after 10 s of 90 s, off -> on: a cappella 64->51, 77->31,
60->40; rap 103->103, 105->96, 66->66, 62->62 (longest hold 3.9 s).

Caveats: hcx thresholds and arming were chosen on the same 78 tracks, so +0.18 total is not an
improvement. Speech still changes (the goal is none). No large effect seen on rap. All inputs
are Android-harness features from clean files, not an iPhone.

## InterludeDetector (lib/audio, `interlude_enabled`, dark): song end, silence, talk
Pure detector; the show reaction belongs to the shared engine thread. Not wired into effects.
Clips and builder on the PC only (C:\Crowd\crowd_x, crowd_gig, crowd_gig2, crowd_gig3).
Built clips = song, applause, talk over PA, applause, song (half with simulated room + phone
mic), plus quiet songs with singing after a loud one.

Changes after the independent check: a second, fast path out of calm (owner: lights back in
2-3 s with a new song) and a silence threshold relative to how loud the recording has been.
The correction: the earlier "false calm in the corpus" figure used traces without chroma
entropy and was not valid. Below, corpus traces have chroma.

| fresh set 3 (16 clips, built after freezing) | value |
|---|---|
| out of calm after next song starts | 0-2.1 s |
| calm after the song ends | 2.2-8.6 s |
| share of talk held calm (from 6 s in) | 23-100 %, mean 68 % |
| false calm in songs around the talk | 6 clips 0 %, two 10-13 % |
| quiet female a cappella after a loud song | 6-57 % calm (still a miss) |

The fast path costs calm time during talk (mean 0.80-0.83 before, about 0.70 after, on the
earlier sets). Known misses: synth piano chords in a room 97 % calm (room chords 41 %; real
piano recordings 0 %), clean solo speech with low chroma entropy 0 % (real_speech_new_may_day),
a quiet solo voice can read as talk. Retraining the model on chroma traces did not beat the
kept weights. Calm must therefore mean "slow", never "stopped".
Android-harness features, no iPhone, no real concert.
