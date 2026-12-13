# issue-123 — ShowClock: one beat for Basic, Pulse and Flash (phase 1B, steps 1-3)

Status: steps 1-3 on `feat/show-clock`; `shc_enabled` dark (0). Steps 4 (SyncTick) and 5 (delete
EffectBeatGrid) not started.

## Symptom (field, build 156, iPhone 12, in-session A/B of issue-117)
The private flywheel copy (`EffectBeatGrid`, `egb_enabled`) fixed Pulse/Flash's uneven rhythm —
Pulse bad windows 91 % -> 27 %, Flash uneven 90 % -> 8 % — but off-the-beat rose: Pulse 3.5 % ->
12.7 % (c850bb1e), Flash 30 % -> 79 % (acdf315c). In acdf315c's B arm (134 BPM, half beat 224 ms)
Flash `hoffr50` is spread flat from -221 to +248 ms: the copy has the period but not the phase.

## Root cause (code)
`EffectBeatGrid` (lib/audio/effect_beat_grid.dart) phases its BarCadence from the last native
tick or the published grid phase. Basic's chain has more: four onset phase trackers, the
PhaseSourceSelector, the anti-phase test and PhaseResolver (which side of the beat), kick
steering, and a fire lead (`_appliedFireLeadMs`, ~70-90 ms). The copy has none of that and fires
with lead 0, so the hearing probe sees its events ~lead late on top of the phase spread.

## Design (technical-architect, followed)
One `ShowClock` (lib/audio/show_clock.dart, pure Dart, injected `nowMs`) owns Basic's chain:
BarCadence (symmetry guard on), AntiphaseGuard, the four OnsetPhaseTrackers, PhaseSourceSelector,
PhaseResolver, KickEdge and the in-scope / coast / searching bookkeeping.

1. **Step 1 (no flag):** the chain moves into ShowClock verbatim; SwapEffect delegates
   (`tickBasic` at the same call site with the same inputs; colour snaps, stride setters and
   telemetry stay in SwapEffect). Proof: `test/features/visualizer/swap_log_golden_test.dart`
   hashes every swap / pulse / block / BarCadence beat / bar event on the 10 native goldens and a
   scripted clock walk (3 configs) — recorded before the move (commit bb8b12b), identical after;
   a 1e-9 phase perturbation fails it. `make eval-compare` total identical.
2. **Step 2:** one instance in `visualizer_screen.dart`, injected as `SwapEffect(clock:)`;
   default is a private instance (eval/replay unchanged). Flag `shc_enabled`.
3. **Step 3:** with `shc_enabled` (and `mc_enabled`) the conductor reads ShowClock (precedence
   over `egb_enabled`). While the effect on screen is not Basic the conductor ticks it standalone
   (`tickStandalone`: Basic's in-scope rule, no colour snaps, silence from the conductor's noise
   gate). Pulse / Flash fire on its edge, which is already `leadMs` before the beat, and report
   that lead to the hearing probe (`emitVisualEvent(path, frame.leadMs)`).

## Keys
| key | default | range | meaning |
|---|---|---|---|
| `shc_enabled` | 0 | `>= 0.5` on | Pulse / Flash beat from ShowClock (needs `mc_enabled`) |

ShowClock also reads, with the same clamps as their owners, `bl_*` (BarCadence), `bc_antiphase*`,
`bl_pr*`, `bl_phase_live*`, `bl_onset_*`, `bl_op_warm`, `bl_kick_*`, and for the standalone scope
and lead `cm_drifting`, `cm_min_conf`, `se_fire_lead_ms`, `bl_soft_attack_lead_ms`,
`se_lat_cal_enabled`, `se_lat_cal_max_ms`, `afl_min_lead_ms`. No migration (dsp_config JSONB).
Live config NOT written.

## A/B expectation (shc_enabled B arm vs egb_enabled A arm, Pulse / Flash sessions)
- Off the beat (`|hoffr50| > 70 ms` windows) back toward Basic's level (Pulse 12.7 % -> ~4 %,
  Flash 79 % -> well under 30 %).
- Uneven rhythm stays low (Pulse ~27 %, Flash ~8 %) — same flywheel period.
- NO PULSE share may rise a little: with the flag the conductor's confident pulse also needs the
  clock to lead (in scope or coasting), as Basic's does.
- Basic unchanged (swap logs identical with the flag 0 and 1 while Basic is on screen).

## Revert
`shc_enabled` = 0 (config). Code: `git revert` of the issue-123 commits.
