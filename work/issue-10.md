# issue-10 — slow songs read at double tempo, and a held tempo after a jump (SPEC R2)

**Status:** found 2026-10-01 on the generated songs, no change yet. Owner symptom: "when the music
is not clear it takes the beat instead of the tempo — it changes on the background beat, too fast"
(Alesso × David Guetta, If I Lose Myself × Without You remix).

## Evidence

1. The owner's own session (12:07, 4 min): tempo right (126–128, locked) and stride 1 — ~2 swaps/s
   for four minutes. That part is the stride rule (`bl_slow_bpm` 120 / `bl_fast_bpm` 140 dead band
   keeps stride 1 at 128). On the phone now as an arm: `bl_slow_bpm` 100, `bl_fast_bpm` 110 (stride 2
   from 110 BPM); field traces: 113 → 80 swaps/min, no holds, on-grid unchanged.
2. `tools/corpus/gen_songs.py`, 24 random songs (intro/verse/build/drop/breakdown/outro, random
   parts, 70–174 BPM, ramps and jumps, quiet sections), proposal arm: tempo (strict) 78 %, on_beat 66 %.
   - `synth_song_23` (70 BPM, kick + clap 2/4 + off-beat hats): read 140 the whole song. Octave-
     tolerant tempo 91 %, but on_beat **2 %**: stride 2 on the 140 grid lands on the off-beat half.
   - `synth_song_14` (92 BPM, then 124 from 73 s): read 184 from 24 s and **never leaves it**, also
     after the jump to 124 (184 ≈ 1.5 × 124 — the hold does not release on a 3:2 change).
   - Strict vs octave-tolerant: 29 → 91 (song 11), 0 → 91 (song 23), 3 → 49 (song 14), 77 → 92 (song 20).

## Root cause (to confirm)

Octave choice: with hats or claps between the kicks the 8th-note grid wins and nothing prefers
the slower octave; and once a fast octave is held, a later tempo change at a non-octave ratio is
not taken (BEX hold / bp_tempo_hold). Stride then halves the RATE but not the PHASE: half the
time the colour lands on the "and".

## Next

Level 3 (tempo arbiter / octave): `software-architect` first. Gate: generated songs strict tempo
and on_beat up, field traces unchanged (`tools/eval/field_eval.py`), then the phone.
