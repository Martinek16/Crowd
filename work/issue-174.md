# issue-174: baseline of 188 (milestone 0)

First step of the owner's architecture plan (2026-12-23).

- The rename of the beat model to BeatML (`bml_*`) was done and proved neutral in 60527f9,
  then taken back out: the owner wants it as its own step after milestone 1. Reapply that commit's
  approach (`DspConfigV2.canonicalKeys` reads old rows) then.
- The bundled config is the live row 53 again; the three flags of the stopped 189 stay off.
- The licence text of Beat This! Live was missing from the app; it is bundled now.
- For milestone 4: the webapp's "On the beat" measures against the wrong hit (`work/issue-163.md`).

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
