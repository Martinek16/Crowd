# issue-155: remove unused code and its tests (2026-12-22)

| Removed | Why nothing reaches it |
|---|---|
| `lib/features/visualizer/timing/` + `test/timing/` (40 tests) | Ran in parallel with the show; its only output was the `v2_would_swap` counter. No webapp, database view or function reads it. |
| `flash_fade.dart`, its branches in `FlashEffect` + test (17 tests) | Needs `fe_fade`, set in no `dsp_config` row from 39 on, nor in the bundled config or eval configs. |
| `tool/generate_golden_audio.dart`, `tool/measure_attack_robustness.dart` + test (17 tests) | Manual scripts; not used by `tools/eval`, CI or any other test. |

No audio branch adds a reference. `make eval` not run (no corpus audio in the cloud); behaviour is
unchanged by construction and the suite passes. Not checked on a phone.
