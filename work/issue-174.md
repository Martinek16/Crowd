# issue-174: beat model renamed to BeatML, and the baseline of 188

Milestone 0 of the owner's architecture plan (2026-12-23); the rename went in as its own step after
milestone 1 (issue-175). No change in behaviour.

## Rename
`BeatThisLive*` -> `BeatMl*` / `BeatML`, `btl*` -> `bml*`, `btl_*` / `native_btl_*` ->
`bml_*` / `native_bml_*`, in Dart, Kotlin, Swift, the iOS workflow and the tools.

- Config: the live row keeps the old names, because builds up to 189 read them.
  `DspConfigV2.canonicalKeys` maps them on arrival (also inside `alt_b`); the new name wins.
- Telemetry: `beat_sample` sends the model's tempo and run time under both names
  (`bml_bpm`, `bml_ms`, `btl_bpm`, `btl_ms`). The phase source is still logged as `btl`.
  Both go when the webapp reads the new names (milestone 4).
- Licence: the MIT text of Beat This! Live was missing from the app. It is now bundled
  (`assets/licenses/BeatML.txt`) and shown on the licences page.
- The bundled config is the live row 53 again. The three flags of the stopped 189
  (`fe_start_calm_s`, `fe_gap_keep_tempo`, `btl_hold_dwell_ms`) stay in the code, off.
- For milestone 4: the webapp's "On the beat" measures against the wrong hit (`work/issue-163.md`).

Branch base: `claude/combined-test-build` 18095999 (188 plus the 189 work, all behind flags).

## Baseline and causes
Report: https://claude.ai/artifact/CLZqf4VFZJ957yXBKpGj8f

`tools/bench/bench.dart`, 78 tracks with the recorded model output, first 10 s of music left out,
share of changes within 50 ms after taking out each effect's own median offset:

| config | Basic | Pulse | even 10 s windows Basic / Pulse |
|---|---|---|---|
| row 53 | 74 % | 70 % | 95 / 99 % |
| `smc_enabled=1` | 65 % | 83 % | 87 / 71 % |
| the same + three trial fixes, `fe_fast_pace=0` | 71 % | 88 % | 98 / 93 % |

Trial fixes (thrown away): each model reading fused once, tempo taken from the tracker instead of
raw, phase published without the lead. The model's own beats: 82 % within 50 ms, 93 % within 70 ms.
Basic does not gain because it still changes on `BarCadence`.
