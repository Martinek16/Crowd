# Issue 53: Commercial-Grade Performance Recovery — Visual Swap Delivery, Beat Phase Alignment, and Telemetry Calibration

## Context & Problem
After 7 hours of real-world field testing on `1.7.0+133`, the app achieved high headline telemetry scores (`9.4–9.6/10`) in the webapp, yet real single-device visual responsiveness had degraded compared to `1.6.7` / `1.7.0+131`:
1. **Audio Detection (Vhod):** `vsg_enabled: 1` (`VocalScreamGate`) attenuated OSF by 85% across mid-heavy music, while `bc_confirm_window_frac` and `vocal_filter_enabled` were missing from live `dsp_config` row 10.
2. **Beat Timing (Obdelava):** `se_fire_lead_ms: 70` + `afl_min_lead_ms: 35` + `afl_quiet_boost: 1` shifted swaps up to 105 ms ahead of the beat (`on_beat` dropped to `19.67%` on `synth_gs_a1_128_accent`). Meanwhile, `_fastStartFrame` in `SwapEffect` used `a.bpm` (held BEX) instead of `a.dartBpm` during startup, and `TempoConsensus` reset `_bexStableMs` on every frame while `bexHeldBpm > 0`.
3. **Visual Response (Rezultat):**
   - In `SwapEffect._commitUnifiedSwap`, commit `eecbd52` added `_silentFrame` (`a.raw.rms < 0.004`) to the silence guard for all paths including `path == 'bl'`. Because `BarCadence` fires `leadMs` (`40–70 ms`) *before* the beat, any track with clean inter-beat troughs (`rms < 0.004` on that single 20 ms pre-beat frame) had up to 28 consecutive `swap:bl` beat swaps silently dropped (`sil` block) until the 4.5 s watchdog fired.
   - `_calmBlocks` blocked `wd`/`txm` during `sl_dyn` QUIET (`bl_dh_rate`) even when `PulseState` was in `PULSE`, violating `synth_gs_d1_128_builddrop` startup latency (`35.29 s`).
   - `PulseState` counted 2-band mid-register piano notes (`bands[1]` + `bands[2]`) as percussive attacks when `broadBands = 2`, falsely exiting `NO PULSE` on `synth_mus_arp16_piano_130`.
4. **Telemetry & Scoring (Webapp):**
   - Isolated `bpm_jump` device findings (`rel > 0.5`) during normal song transitions triggered session-wide `CRITICAL` verdict cards in `sessionVerdict.ts`.
   - `scoreSession` in `analysis.ts` gave default full marks (`0.5/0.5`) on legacy `boredom_force_events` and ignored `report.visual` (`off_p50`, `cad_frac`) and solo `swap_drought` durations.

## Solution
1. **Scheduled Grid Swap Protection (`SwapEffect._commitUnifiedSwap`):**
   - Exempted scheduled grid paths (`path == 'bl' || path == 'fs'`) from the single-frame `_silentFrame` check while keeping sustained silence (`_evidence.isSilent`) enforced.
   - Exempted `path == 'fs'` from `_heard.heardRecently` so fast-start swaps fire immediately on the 3rd startup beat.
2. **Startup & Tempo Consensus Alignment (`SwapEffect._fastStartFrame`, `TempoConsensus`):**
   - Restored `a.dartBpm` / `a.dartBeatPhase` priority in `_fastStartFrame` and removed `pllTrusted = false` during startup.
   - Removed the `else if (bexHeldBpm > 0)` reset of `_bexStableMs` in `TempoConsensus` so held BEX does not perpetually delay transition after a breakdown.
   - Scoped `_densityCadence.onOnset()` back to `if (onsetEdge)` to prevent triple-counting drum hits across adjacent frames.
3. **Calm & Broadband Attack Separation (`SwapEffect._calmBlocks`, `PulseState`):**
   - Scoped `_calmBlocks` so `wd` and `txm` forced swaps are held only during `PulseState` `NO PULSE` (`pulseHolds == true`), allowing rescue during `sl_dyn` QUIET in `PULSE`.
   - In `PulseState.onFrame`, required a 2-band rise to be a sub-bass + bass kick (`low0Rise && low1Rise`, bands 0 and 1 both rising) to qualify at `broadBands == 2`; rises without a 2-band low kick require `>= 3` bands so piano/vocal notes straddling bands 1 and 2 stay in `NO PULSE`.
4. **Live Remote Config (`dsp_config` row 10 & `tools/eval/config/1.7.0.json`):**
   - Restored `calm_enabled=1`, `calm_start=1`, `calm_hi=0.6`, `bl_op_warm=1`, `bc_confirm_window_frac=0.25`, `bc_confirm_drifting=1`, `vocal_filter_enabled=1`, `bl_very_slow_bpm=85`.
   - Calibrated `se_fire_lead_ms=40.0`, `afl_min_lead_ms=-80.0`, `afl_quiet_boost=0`, `vsg_enabled=0`, `bl_accent_cadence=0`, `tc_agree_ms=4000`, `tc_fast_clar=0.5`, `bex_hold_max_ms=4000`, `se_pulse_gain=0.0`.
5. **Telemetry & Scoring Calibration (`C:\Crowd\webapp`):**
   - In `sessionVerdict.ts`, classified isolated device `bpm_jump` findings (`<= 4` when no other tempo fault fired) under `normal` (with explanation) rather than `bad` (`CRITICAL`).
   - In `analysis.ts` (`scoreSession`), wired `report.visual` (`off_p50` + `cad_frac`) into `Visual freshness` and solo `swap_drought` duration into `Screen freeze`.

## Eval Gate Results (Before vs. After)
- **Baseline (`1.7.0+133`):** `TOTAL 70.17, FAIL 7/7`
- **After (`1.7.0+134`):** `TOTAL 91.17, FAIL 0/7 (PASS 7/7), deterministic=True`
  - `synth_break_s2_drums_enter`: `64.76 FAIL -> 88.60 PASS` (`+23.84`)
  - `synth_drop_edm_128`: `74.63 FAIL -> 95.24 PASS` (`+20.61`)
  - `synth_fotf_b3_124_house`: `86.26 FAIL -> 93.72 PASS` (`+7.46`)
  - `synth_gs_a1_128_accent`: `81.32 FAIL -> 88.26 PASS` (`+6.94`, `on_beat` `19.67% -> 91.38%`)
  - `synth_gs_d1_128_builddrop`: `80.58 FAIL -> 83.79 PASS` (`+3.21`, startup latency `35.29 s -> 1.85 s`)
  - `synth_mus_arp16_piano_130`: `42.45 FAIL -> 100.00 PASS` (`+57.55`, calm violations `28 -> 0`)
  - `synth_mus_guitar_strum_110`: `61.18 FAIL -> 88.58 PASS` (`+27.40`, calm violations `17 -> 0`)
