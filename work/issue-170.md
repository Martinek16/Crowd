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
