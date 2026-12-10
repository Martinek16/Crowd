# issue-92 — 1.0.0+152: one build, then config only (iPhone 12)

## Situation (owner, 2026-12-09)
One test phone (iPhone 12, iOS 26.6.1), no Mac for daily installs, no paid Apple account.
After today's install every change has to come from `dsp_config` (read at each session
start, and mid-session with `cfg_refresh_min`). So this build carries every lever the next
weeks may need, all dark, plus the telemetry to judge them.

## Evidence (1.0.0+151, 7 sessions, 7.3 h, solo host, effect basic)
- Works: first swap 0.8 s, locked 99.3 %, 0.98 swaps/s, stride 2 95 %, 98 % of swaps on a
  grid beat, 0 crashes.
- **Tempo flicker.** 461 `bpm_jump` (> 15 % in one step). 223 of 454 consecutive pairs return
  to the tempo before the jump (±4 %), median 6.0 s (deciles 2.6 … 34.8 s). Classes: 4:3 94,
  3:2 44, octave 97, other 145. 75 % of 3-beat strides sit in a window with a jump.
- **Brightness steps (SPEC R3).** Show log 80fc6fa3: 225 upward steps > 0.08 within 150 ms,
  landing near 0.36 at loud moments. Cause (code, visualizer_screen `_updateAutoBrightness`
  brt_env branch): the drop boost lifts the ceiling +0.18×cap and steps with `dt * 3`; `dt` is
  wall time clamped to 1000 ms, so a late update moves up to 0.92 of the gap. ARCHITECTURE §5
  and SPEC G6 said the boost is not used under brt_env — it is.
- Rising brightness plateaus 0.40 / 0.48 / 0.57 = battery tier 0.60 / 0.72 / 0.85 × the
  palette range (phone charging) — expected, not a defect.
- Watchdog swaps in quiet, pulse-less passages (clar < 0.15 in 8 of 9). The energy-calm path
  already blocks `wd` below `calm_energy_thresh` 0.14; the rest is above it. Config lever,
  no code.
- Event cap blinded every session past ~52 min — fixed by origin/fix/telemetry-event-cap
  (merged into this branch).

## Changes (all dark; Dart default = today's behaviour)
| key | default | clamp | what |
|---|---|---|---|
| `tjh_enabled` | 0 | ≥0.5 on | TempoJumpHold: a stable tempo yields to a jump only after the jump held |
| `tjh_hold_ms` | 4000 | 500–20000 | how long the candidate must hold |
| `tjh_stable_ms` | 8000 | 0–60000 | how long the published tempo must have stood before it is protected |
| `tjh_scope` | 0 | 0–2 | 0 = 3:2/2:3/4:3/3:4; 1 = + ×2/½; 2 = any change > 15 % |
| `brt_max_step` | 0 | 0 or 0.01–0.50 | most one panel write may move (auto brightness only) |
| `alt_period_min` | 0 | 1–30 | in-session A/B block length; 0 = off |
| `alt_b` | — | numeric keys the row also carries | config laid over the row on odd blocks |

Telemetry: `bpm_jump` gains `v` [bank, ioi, bex, period] and `tc` (consensus set it); new
`tjh` event (`k` s = suppressed, a = adopted, `ms` held); `beat_sample.brt_lim` (writes the
cap shortened); `remote_cfg` gains `alt`, `alts`, `tjh`, `bms` and is logged at every
re-apply; `tjh` and `remote_cfg` are protected at upload.

## Predictions (to check on the iPhone)
1. `tjh_enabled=1` (scope 0, hold 4 s): `bpm_jump` 4:3 + 3:2 per hour ↓ — the returns faster
   than 4 s (≈ 30 % of returns) vanish; with `tjh_hold_ms` 8000 ≈ 60 %. 3-beat strides ↓,
   webapp "uneven rhythm" windows ↓. Cost: a real 3:2 / 4:3 tempo change shows ≤ 4 s late.
   Falsified if wrong-tempo time rises (webapp tempo panel) or `tjh` `a` events dominate `s`.
2. `brt_max_step=0.05`: webapp `brightness_jumps` (rules 12) → ~0; `brt_lim` > 0 at drops;
   the drop still brightens, over ~3 updates (~300 ms) instead of one.
3. `calm_energy_thresh` 0.14 → 0.20 (config only, exists): fewer `wd` swaps in quiet music,
   colour stands longer there, brightness carries. Risk: a quiet verse with a beat also holds.

## Test plan (one phone)
Session 1: `alt_period_min=5`, `alt_b={"tjh_enabled":1}`, row `tjh_enabled=0`.
Session 2: same with `alt_b={"brt_max_step":0.05}`, row `brt_max_step=0`.
Then promote or kill per prediction; one lever at a time.

## Eval (2026-12-09, config tools/eval/config/1.0.0.json = live row 11/12)
Flags OFF = identity (unit tests); corpus off 64.77 (78 tracks, deterministic).

`tjh_enabled=1`, defaults (hold 4 s, stable 8 s):
- corpus 64.77 → 64.67; synth_song_18 −2.79, synth_song_14 −2.22 (tempo component −7…−10:
  a real alias change held), synth_song_19 −1.57 → FAILS the gate as defaults.
- phone traces (7 real-music sessions, 214 min, no reference): jumps > 15 % 336 → 293,
  3:2/4:3 jumps 114 → 72, returns ≤ 10 s 138 → 116; swaps/min 65.9 → 66.0, on-grid 0.993 →
  0.994, holds > 5 s 0 → 0.
- hold 8 s: phone 3:2/4:3 114 → 56 (corpus not run).

Sweep on the regressing tracks (score / tempo component):
| arm | song_14 | song_18 | song_19 | edm_breakdown |
|---|---|---|---|---|
| off | 52.34 / 71.0 | 67.69 / 87.4 | 67.35 / 81.9 | 61.06 / 90.7 |
| hold 4 s | 50.12 / 64.0 | 64.90 / 77.8 | 65.78 / 74.2 | — |
| hold 2 s | 50.76 / 67.7 | 66.17 / 82.6 | 66.28 / 77.9 | 62.78 / 89.0 |
| stable 20 s | 50.12 / 64.0 | 67.69 / 87.4 | 65.78 / 74.2 | 61.06 / 90.7 |
| **hold 2 s + stable 20 s** | 50.76 / 67.7 | 67.69 / 87.4 | 66.28 / 77.9 | 61.06 / 90.7 |

Candidate field setting: `tjh_hold_ms=2000`, `tjh_stable_ms=20000` (full corpus + phone below).

### Full runs (2026-12-09, uncommitted worktree feat/v152)
Checks: `verify.py` PASS (analyze no issues, 2279 tests, 2 skipped); the four issue-92 test
files 58/58; webapp engine-measure vitest 201/201, `tsc --noEmit` clean.

Corpus (78 tracks, base = main 64.77, FAIL 65/78 in every arm, no new FAIL, deterministic):
| arm | total | tracks moving > 2 | tempo_strict | stride3 (sum) | brightness_steps |
|---|---|---|---|---|---|
| off (main) | 64.77 | — | 0.829 | 21 | 0 |
| tjh hold 4 s | 64.67 | song_18 −2.79, song_14 −2.22 | 0.825 | 18 | 0 |
| tjh hold 8 s | 64.66 | song_18 −5.82, song_14 −5.37, song_19 −4.51, song_5 +4.22, edm_running_breakdown +3.66 | 0.822 | 18 | 0 |
| tjh hold 2 s + stable 20 s | 64.73 | none (max 1.58) | 0.828 | 17 | 0 |
| brt_max_step 0.05 | 64.77 | none (identical to off) | 0.829 | 21 | 0 |

Phone traces (7 golden traces, 190 min music; jumps = published-bpm change > 15 %,
returns = back within ±4 % of the pre-jump tempo inside 10 s):
| arm | jumps | 3:2/4:3 | octave | returns ≤ 10 s | swaps/min | on-grid | holds > 5 s |
|---|---|---|---|---|---|---|---|
| off | 336 | 114 | 53 | 160 | 65.9 | 0.993 | 0 |
| hold 4 s | 293 | 72 | 55 | 137 | 66.0 | 0.994 | 0 |
| hold 8 s | 280 | 56 | 55 | 131 | 66.0 | 0.994 | 0 |
| hold 2 s + stable 20 s | 329 | 110 | 53 | 157 | 65.9 | 0.994 | 0 |
| brt 0.05 | 336 | 114 | 53 | 160 | 65.9 | 0.993 | 0 |

Reading:
- hold 2 s + stable 20 s passes the corpus gate but does almost nothing on real music
  (3:2/4:3 114 → 110): on the phone traces a tempo rarely stands 20 s before a flicker.
  hold 4 s (defaults) is the setting that moves the phone metric (−37 %) and fails the gate
  by 0.79 on song_18. Neither is a clean win; the in-session A/B on the iPhone decides.
- `brt_max_step` cannot be judged offline: neither the corpus nor the phone traces contain a
  single brightness step > 0.08 per 100 ms at base (the eval brightness path does not
  reproduce the 151 drop-boost steps), so the arm is identical to off. Judge it only on
  the phone (`brt_lim`, webapp `brightness_jumps`).

## Testing on 1.0.0+151 before the Mac (2026-12-09)
`tools/cfg_ab_flip.sh` flips the live row A/B every `--block-min` while the phone re-reads it
every `cfg_refresh_min` (exists in 151). Tested live: dry run, normal end restores the row
exactly; a hard kill under Git Bash skipped the trap once → `--restore` added, row restored.
Row 14 carries `bph_no_stale_jump=0`, `bank_veto_cooldown_ms=0` so A can undo B.

Phone-trace replay (7 sessions, 214 min, Android recordings — no iPhone traces exist):
| arm | jumps | returns ≤ 10 s | 3:2/4:3 | swaps/min | on-grid | holds > 5 s |
|---|---|---|---|---|---|---|
| base | 336 | 138 | 114 | 65.9 | 0.993 | 0 |
| bph_no_stale_jump=1 + bank_veto_cooldown_ms=10000 | 287 | 92 | 102 | 64.5 | 0.993 | 0 |
| calm_energy_thresh=0.20 | 336 | 138 | 114 | 65.8 | 0.993 | 0 |
| tjh hold 2 s (152 only) | 319 | 129 | 98 | — | — | — |
bph+cooldown per trace is mixed (run2 17 → 25, 2def 37 → 40; runA2 73 → 44). Corpus (issue-71):
67.19 → 67.54, synth_song_23 −3.79. calm 0.20 does nothing on these drum traces — it only
acts in quiet passages, which they do not contain: untested.

## First iPhone A/B session and octave scope (2026-12-09 evening)
Session 96533e53 (10 min, 151): mid-session refetch works on the iPhone (remote_cfg every 121 s, arm
B 0-2 min then A). Arm A, last 3.5 min: 20 tempo jumps, 18 of them octave 88 <-> 174 BPM every 5-10 s.
Replay `tjh_scope=1` (hold 2 s, stable 20 s): corpus 64.77 -> 65.00 (song_11 +16.85, piano_entertainer
+2.41; worst gs_x3_96_rolls -1.33, gate passes); phone traces jumps 336 -> 325 only. A 2 s hold cannot
stop a ping-pong whose half-cycle is 5-10 s; that needs a longer hold for octaves only (not built).

## Joint sweep (2026-12-09 evening, tools/eval/sweep.py)
Phone traces (7 sessions, 214 min) in one parallel run per screen, then the corpus (78 tracks, runs 1,
deterministic) for the finalists. Baseline: 336 jumps, 138 returns, 53 octave, 114 3:2/4:3; corpus 64.77.

| arm | jumps | returns | octave | 3:2/4:3 | corpus | tracks < -2 |
|---|---|---|---|---|---|---|
| nsj + bank_veto_cooldown_ms 10000 (151) | 287 | 92 | 44 | 102 | 65.06 | song_23 -3.79 |
| tfg_hold_all_jumps=1 | 291 | 117 | 22 | 92 | 64.91 | guitar_strum -12.67, song_14 -8.38, song_23 -4.12, piano -3.29 |
| nsj+cd+tfg_all+bex_window_ms 12000 | 238 | 79 | 14 | 85 | 64.73 | 10 tracks, tempo ramps to -12.68 |
| nsj+cd+tjh scope 1 hold 6 s stable 20 s | 261 | 78 | 39 | 80 | 65.39 | song_19 -4.17, song_14 -3.06, guitar -2.07 |
| **nsj+cd+tjh scope 1 hold 2 s stable 20 s** | **283** | **90** | **43** | **98** | **65.35** | **none (worst -1.48)** |
| nsj+cd+tjh hold 4 s | 265 | 81 | 39 | 83 | 65.33 | song_14 -2.11 |

No-ops on these traces: tdw_release_ms, htg_hold_ms, aa_dwell_bypass_conf, calm_energy_thresh (no quiet
passages in the traces). bank_veto_down=0 doubles the jumps (653); bank_veto=0 356. Every arm: on-grid
0.993, holds > 5 s 0. bex_window_ms 12000 and tfg_hold_all_jumps rejected (corpus).
Candidate for 152: the bold row. Candidate for 151 today: nsj + cd (= the B arm of the running flip A/B).

## Decision (2026-12-09, owner: "naredi kar mislis da je najbolj optimalno")
iPhone flip A/B, two sessions (df51e895, 43f93226), arms by flip-log wall clock, first 120 s after each
flip dropped, beat_sample only (151 upload downsampling drops remote_cfg): A 31.8 min / B 34.3 min,
10-s pbpm changes > 15 % 4 vs 0, swap_interval_cv 0.161 vs 0.132 (mixed per block), locked 90 vs 100 %.
No harm seen, difference too small to prove on one phone. Flip script stopped, row 14 restored, then
live row 15: bph_no_stale_jump=1, bank_veto_cooldown_ms=10000 (151 and 152) and tjh_enabled=1,
tjh_scope=1, tjh_hold_ms=2000, tjh_stable_ms=20000 (read by 152 only) — the sweep row that passes the
gate (65.35, worst -1.48). brt_max_step stays 0 (unmeasured). tools/eval/config/1.0.0.json not updated:
eval baselines from here on must add these keys or pull the live row.

## Revert
Row 15 back to row 14 behaviour: `tools/cfg_write.sh set bph_no_stale_jump=0 bank_veto_cooldown_ms=0 tjh_enabled=0`.
`tools/cfg_write.sh set tjh_enabled=0 brt_max_step=0 alt_period_min=0` (config), or the
branch `feat/v152` is not merged.

## Long flip run 2026-12-10 (10–15 h of owner testing)

`tools/cfg_ab_flip.sh --b bph_no_stale_jump=0 --b bank_veto_cooldown_ms=0 --block-min 20 --refresh-min 2 --hours 15`,
started 2026-12-10T00:15Z, log `eval/ab_flip_20261210T001517Z.log` in the main checkout. A = row 15 as is
(nsj + cooldown on), B = the old behaviour. 20-min blocks (noise floor needs ~20 min wall per block);
read each block from 2 min after its flip, metrics from `beat_sample`. The row is restored on exit;
after a hard kill run `tools/cfg_ab_flip.sh --restore`.

Self-adaptation check (same day, 11 iPhone sessions 12-07..12-09): VenueCalibrator marked 4 of 11 starts
`unreliable` (music already playing at start, noise floor falls back to 0.02); `vcal_recal_enabled` = 1
re-samples it mid-session, as designed. DspLearner held 1 override until 12-08, 0 from 12-09 — consistent
with the regret brake reverting a nudge; it only moves mic-side keys within ±20 % by design.
