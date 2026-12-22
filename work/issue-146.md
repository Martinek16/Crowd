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
Model weights fitted offline (half of the 20 built clips + half the corpus); variants were then
chosen on the other half, so the honest test is the fresh set below (new songs, talkers,
applause; built after freezing). Built clips = song, applause, talk over PA, applause, song
(half with simulated room + phone mic), plus quiet songs with singing after a loud one.
Clips and builder on the PC only (C:\Crowd\crowd_x, crowd_gig, crowd_gig2).

| | first set + 80 corpus tracks | fresh set (8 + 8 clips) |
|---|---|---|
| calm after the song ends | 3.4-8.3 s | -0.9 (during fade)-7.8 s |
| share of talk held calm (from 6 s in) | 81 % | 80 % |
| out of calm after next song starts | 0-6.1 s | 0.1-9.5 s |
| false calm while music plays | 2.4 % | 3.6 % |

All false calm is in quiet songs with singing (worst: a solo voice, 47 s); corpus music 2.75 s
on one ballad. Basic's colour changes in the talk: about 60/min today, 13-17/min fall outside
calm (entry delay and drop-outs). Android-harness features, no iPhone, no real concert.
