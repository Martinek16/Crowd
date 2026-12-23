# issue-170: steady pace loses the half/double tempo step

`make eval` 188 vs main (same bundled config): 5 tracks down by more than 2 points.
Read-only arms on those tracks: `fe_steady_pace=0` gives main's numbers on 4 drops and
also removes every large gain; the fifth (ramp_down_140_95) is `fe_fast_pace`.

Cause: steady pace sets `BarCadence.sectionStride`, which skips the `symmetryGuard`
1x <-> 2x step, so a halved published tempo doubles the time between changes.

`fe_steady_tempo_guard` (default 0, not in the live row): keeps the step under steady
pace and holds the halved/doubled stride against the steady override.

The held step stays until the next re-seed: an 86 BPM song straight after a 172 one
changes every beat, as main does, not every second beat.

Not proven on a phone. The offline eval has no Beat This model.

## The two tracks the guard does not fix (fotf_b3_124_house, song_15)

Replayed from the PC traces (same swaps as on the PC). Under steady pace a detected drop
only re-places the grid (`snapNextObservation`); without it, it also makes an extra colour
change (`blh`) that anchors the flywheel to the hit (`noteExternalSwap`).

- fotf: the first changes on the grid are ~85 ms late until 5.8 s; anchored to the hit they
  are on the beat from 2.5 s. That is the failed start-up gate (limit 5 s).
- song_15: the published tempo is 171, the track is ~174, so the grid drifts. The anchors
  pull it back now and then (on beat 37 % without steady pace, 18 % with it). Bad in both.

Tried and dropped: anchoring without a colour change fixes the fotf gate but gives 17
three-beat steps out of 82 on fotf (0 today), which steady pace exists to prevent.
The offline eval has no Beat This model; on the phone the model steers the phase.
