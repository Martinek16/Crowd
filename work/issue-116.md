# issue-116 — External review of 2fbb5b8: two tempo findings checked; Flash fixes; 1.0.0+155

## Tempo findings (verified in code, NOT shipped — offline they make it worse)
Source: owner-pasted external analysis (2026-12-13).

1. `TempoSupportGate` voters count native twice: `nativeTempoBpm` is an EMA of the native bank
   (`AudioReactivePlugin.swift` ~1135, Kotlin ~1843), yet both are separate voters
   (`audio_analyzer.dart`, tsg block). BEX votes without `stable` (tc_consensus requires it).
   **True in code.**
2. `beat_detector.dart` `_updateBpm`: a peak outside the 0.75–1.25 smooth band needs confidence
   > `bd_snap_conf_floor` 0.62 to snap; otherwise nothing changes, but the end of the function
   still writes the rejected peak's confidence into `_bpmConfidence`. **True in code**
   (reproduced in a unit test: 175 -> 125 with jitter + off-beat onsets stays at 175).

Replay (cloud, Dart pipeline on the owner's recorded native traces: 78 corpus tracks
`eval/out/*/trace.run1.jsonl` scored by `metrics.py`, plus six phone field goldens
`tools/results/{2026-09-28_run1,run2,2026-09-29_runA2,field_2def,63f,c32}`; config
`tools/eval/config/1.0.0.json` + live tjh / bank-veto cooldown / bph keys, as issue-115).
Field metric here: published-tempo changes > 15 % between 1 s samples, music only
(slightly different counting than issue-115, same trend).

| arm (tsg_enabled=1 unless noted) | corpus | worst track vs off | field jumps/min |
|---|---|---|---|
| main, tsg off | 65.35 | — | 1.21 |
| main, tsg on (PR 16) | 65.50 | jump_100_140 -1.28 | 0.71 |
| native one vote (EMA as alt reading) + BEX stable | 65.25 | — | 0.80 |
| native one vote only | 65.23 | — | 0.74 |
| BEX stable only | 65.55 | real_edm_running_breakdown -2.11 (tempo 90.6 -> 79.6) | 0.66 |
| BEX stable, 2 s memory (as tc_consensus) | 65.51 | real_edm_running_breakdown -2.11 | 0.65 |
| BEX stable + IOI fix (decay + low-conf snap x2 windows) | 65.36 | synth_song_23 -7.94 | 0.64 |
| BEX stable + IOI fix (decay only) | 65.44 | synth_song_23 -7.94 | 0.69 |

Verdict: native-one-vote is worse on both counts (the lagging EMA was backing the held tempo);
BEX-stable gains 7 % fewer jumps but breaks the eval gate on a real track; both IOI variants
regress synth tracks by up to 8 points with no jump gain. None ships. The six phone traces are
Android (Samsung) — the iPhone stuck-IOI case may not be in them; it needs an iPhone trace
before it can be judged. PR 16 stays as it is; next is its phone A/B.

## Shipped (Flash, 1.0.0+155)
- `FlashEffect`: a silence longer than 1.5 s ends the `fe_no_pulse_grace_ms` grace, so speech or
  applause after a short pause goes dark instead of slow keep-alive blinking. Kill switch:
  `fe_no_pulse_grace_ms`=0 (as before). Tests in `flash_no_pulse_grace_test.dart`.
- Telemetry: Flash keep-alive `fxk` is still counted as a swap but no longer enters the swap
  gaps (`sgap`, `swap_interval_cv`, `sgap_ms_p50`) nor the drought/burst checks — `logSwap(timed: false)`.
  Expect Flash "Even rhythm" to stop being pulled down by keep-alives.
- `pubspec.yaml` 1.0.0+155 so new builds are told apart from 154 in telemetry.

Revert: revert the commit (no config keys added).
