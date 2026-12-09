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

## Revert
`tools/cfg_write.sh set tjh_enabled=0 brt_max_step=0 alt_period_min=0` (config), or the
branch `feat/v152` is not merged.
