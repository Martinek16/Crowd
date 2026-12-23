# issue-173: the model leaves a long-held tempo for a few seconds (188)

The 10 Hz logs of 188 carry the model's raw reading (`br`, `bc`), and the real
`BeatThisLiveTracker` fed with them matches the phone's published tempo on 99.4-99.9 % of
ticks. So tracker rules can be replayed exactly.

The model reads about 4:3 with high confidence for 2-3 s; the tracker takes it after 1.8 s
(`btl_jump_dwell_ms`) and then needs another 1.8 s of agreement to come back.

`btl_hold_dwell_ms` (default 0, not in the live row): a tempo held for 30 s is left by more
than 12 % only after this long, as one run of readings. 4000 to switch on.

Replay of the three 188 shows, flag at 4000: 7 stretches differ, 58 s in all (b25da21a none,
e8f1d06d 706, 1545, 1614 s; 6e466678 1228, 1306, 1361, 1368 s). In each the flag keeps
130-134 and the phone showed 97-182 before coming back. Changes of tempo over 6 % (10 Hz
steps): e8f1d06d 16 -> 12, 6e466678 13 -> 9. A rule for 4:3 and 3/4 only missed 1228 and
1614. 6000 and 10000 added nothing.

Not measured: the three shows hold one tempo nearly throughout, so no real tempo change
shows what the flag costs; by construction it is up to 2.2 s more, or longer while the model
wavers. Older logs have no `br`. It does not touch `fe_steady_tempo_guard` (issue-170).
Not proven on a phone.

Critic's replay over 78 corpus tracks with model output (reference beats): share right 93.21 ->
93.25 % (song_7 76 -> 99). Costs: a real far jump (100 -> 140) is taken about 2.2 s later; a
wrong held tempo is protected too (synth_song_20 ~5 s on 167 against 140, vocal_bridge_124_98
90 -> 87 %). That 130 was right on the phone rests on the show holding one tempo; loudness backs
it at 707 and 1614 s and is unclear elsewhere.
