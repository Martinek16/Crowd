# issue-146 — music states: false drops, beatless colour change (dark)

Thread "Prepoznaj drope, tišino in govor". Everything is dark (default OFF).

## bdd_strict (base: claude/project-thread-oo5ufm d6a843a)
Replay of 78 corpus traces through BuildupDropDetector alone (inputs: rms,
max(b0,(b0+b1)*0.7), (b4+b5)/2, centroid from trace.run1.jsonl):
plain 1.52 drops/10 s, 97 drops in the first 12 s; strict 0.23/10 s, 3 in the first 12 s.
Real drops kept: synth_drop_edm_128 (60 s: 55,60), real_edm_running (111), break_t4/t5 (53).
Lost: synth_gs_d1 (true drop 45 s, fires 40 s in the riser). Remaining false: real_ballad (7),
synth_piano_s1 chords (10), waltz/orch crescendos (5), real_speech (3).
Tried and dropped: requiring the bass gap to keep rms >= 0.25/0.4/0.55 of baseline
(kills the real drops at 111 s, 53 s).

## hcx (SwapEffect, `hcx_enabled`)
No regular beat for >= hcx_min_bars bars (BeatPresence presence < hcx_max_presence) and a
live harmonic branch: colour changes only on HarmonicChangeGate's edge (>= hcx_min_gap_ms
apart), legacy swap paths and the watchdog stay out; hcx_max_still_ms hands the frame back to
the never-freeze net. Synthetic held note, 40 s: 7 watchdog swaps -> 0; 3 chords -> exactly 3.
Beat-ful music and a dead harmonic branch: swap sequence identical to hcx off (tested).
Needs the bench for corpus numbers; HCDF recall needs traces re-recorded with the harmonic branch.
