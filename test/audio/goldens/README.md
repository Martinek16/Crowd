# Golden traces — what they are and where they came from

A trace is the output of a **device**, not of a script (§14.1). It cannot be
regenerated at test time, so it is stored here. Stored gzipped: raw JSONL
compresses ~16x, and all ten files together are 724 KB.

Each file is link 1 of the chain: the plugin read a WAV through the real DSP and
dumped one `type: "features"` map per line.

```
1. device   WAV -> AudioReactivePlugin.kt -> event channel -> raw.jsonl
2. offline  raw.jsonl -> the real AudioAnalyzer -> GridTrace JSON
3. tests    GridTrace -> GridEngine -> compare epochs and swaps
```

Link 2 reads the gzipped form directly:

```
dart run tool/capture_trace.dart --in test/audio/goldens/click120_kick.jsonl.gz \
    --out <trace>.json --name click120_kick --capture nativeFile \
    --device SM-G780G --app 1.6.1+51 --mic unprocessed --expect-bpm 120
```

## Provenance — the same for every file here

| | |
|---|---|
| Capture path | `nativeFile` — the plugin read the WAV itself. No room, no microphone |
| Device | SM-G780G |
| Build | 1.6.1+51, the first with the §15.33 peak-hold OSF |
| Source audio | `python tool/audio/make_click.py <variant>` |

The generator is seeded today and was **not** when these WAVs were made, so
regenerating gives the same construction with different noise transients. That
is why the traces are stored rather than rebuilt.

| File | WAV variant | Length | Material |
|---|---|---|---|
| `click120_kick.jsonl.gz` | `kick` | 60 s | 58 Hz kick on every beat, 120 BPM |
| `click120_kick_hat8.jsonl.gz` | `kick_hat8` | 60 s | the same kick plus hats on eighths |
| `click120_ph0..7.jsonl.gz` | `phase` | 30 s each | kick only, shifted by N/8 of a feature frame |

The eight `ph` files are the acceptance test for the attack-height rule: the
same click at eight sub-frame offsets, where the attack count has to come out
the same across all eight.

Tests 29 and 30 (`test/audio/grid_trace_test.dart`) are still skipped: they need
a `.expected.json` beside each trace, and pinning today's output would freeze a
grid that does not tick (see `docs/lighting/OPEN.md`). They get wired once the
click measures 60 swaps out of 60.
