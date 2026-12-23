# Handoff: audio work after build 188 (2026-12-23)

Build 189 is stopped by the owner, who is doing their own research on the audio analysis
first. Nothing was switched on: live stays `dsp_config` row 53. Nothing is merged into main.

## State of the branch
Code head `18095999` (`claude/project-thread-oo5ufm`), on top of the 189 release commit
`bd4b605` (bundled keys already include the new flags; not built). `flutter analyze` clean,
`flutter test` 3477 passed.

## Ready for 189 (critic said yes; none proven on a phone)
| flag to switch on | what | notes |
|---|---|---|
| `fe_start_calm_s=8` (`fe_start_step_ms` default 1000) | even steps from the first sound, then onto the grid | work/issue-171.md |
| `fe_gap_keep_tempo=1` | keep the tempo across a hole in the audio, log why | work/issue-172.md |
| `btl_hold_dwell_ms=4000` | a long-held tempo waits longer before a far jump | work/issue-173.md |

The new live row would be row 53 (318 keys) plus these three = 321 keys; not inserted.
Way back for each: 0.

## Proven and not
- Measured: issue-173 replays the real tracker on the 188 logs (matches the phone 99 %);
  78 corpus tracks neutral (93.21 -> 93.25 %).
- Simulated only: the start (real `SwapEffect` on an ideal beat). Real hits, Pulse rings,
  Flash and comfort mode were not simulated.
- Unproven: the dropout fix (the real 4.9 s holes are not replayed). Its Swift part has never
  been compiled.
- Not checked: the critic has not seen `18095999` (held start steps no longer touch the bar).
- Not done: the full offline eval with all three flags against 188 was started and stopped
  before it finished. Offline there is no model, so it would measure only the start steps.

## Off and why
- `fe_steady_tempo_guard` (issue-170): the eval gate still fails.
- Pace swings: no new change. Pulse's mostly followed wrong tempo jumps (issue-173); Basic at
  9:41 was a quiet break in the music.
- Eval against main: 188 already fails it (`fe_steady_pace`), so a merge needs the owner.
