# corpus — ground truth for `make eval`

One folder per track:

```
corpus/<track>/
  audio.wav        16-bit PCM, 48 kHz (mono or stereo). Git LFS.
  source.*         optional: drop any audio here instead; `make reference` converts it to audio.wav
  reference.json   beats, downbeats, pulse / no_pulse segments  (make reference)
  reference.png    the same, drawn — look at it before trusting a score
  overrides.json   optional, hand-written; WINS over the automatic labels
  NOTES.md         optional: where the track came from, what it is for
```

Folder names: lowercase, `_` for spaces, a coverage prefix from the table below
(`fotf_`, `piano_`, …) so a report sorts by what it tests.

## Adding a track

1. `mkdir corpus/<track>` and put `source.<ext>` (or a ready `audio.wav`) in it.
   Use tracks you have the right to keep in a private repo.
2. `make reference TRACKS=<track>` — writes reference.json + reference.png.
3. Open reference.png. Green = pulse, red = no_pulse, grey = beats, black = downbeats.
4. Where it is wrong, write `overrides.json` and rerun step 2:

```json
{
  "segments": [[0.0, 12.5, "no_pulse"], [95.0, 110.0, "pulse"]],
  "notes": "intro is piano only; the tracker invents beats in it"
}
```

`segments` replace the automatic labels inside each range (seconds, `pulse` or
`no_pulse`). `beats` / `downbeats` (full lists, seconds) replace the tracker's.
Everything else stays automatic.

## Coverage we need

Each row is a case the SPEC names. Two or more tracks per row, from different
sources; a real recording beats a synthetic one.

| prefix | case | what it checks (SPEC) | have |
|---|---|---|---|
| `fotf_` | four-on-the-floor (house, techno) | R1 every beat, R2 tempo, R5 start ≤ 2 s | synthetic only |
| `piano_` | piano intro, then the beat | R2 loud notes must not set the tempo, R1 no swaps before the beat | — |
| `break_` | breakdown without drums, drums return | R1 NO PULSE calms, resume ≤ 2 s | synthetic only |
| `vocal_` | vocals without beat (a cappella, ballad verse) | R1 no swaps on vocals, R3 dimmer | — |
| `rap_` | rap (dense vocal transients over a sparse beat) | R1 stride by density, R2 | — |
| `band_` | live band (tempo drift, fills) | R2 tempo follows, R1 on main beats | — |
| `speech_` | speech (announcer, TED talk) | R1 NO PULSE throughout | synthetic only |
| `quiet_` | quiet / distant playback (phone across the room) | R2/R1 at low SNR, R3 not jumpy | — |
| `tempo_` | tempo change (DJ transition, song change) | R2 re-lock, R1 stride stays legal | synthetic only |

"Synthetic only": the `synth_*` folders come from `tools/gen_signals.dart`; they
have exact beats but no room, no mix and no real voice. They prove the pipeline
runs, not that the show is good.
