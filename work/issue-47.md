# Issue 47: Meter-Adaptive Bar Cadence, Mid-Beat Breathing Pulse & Never-Dark Screen Floor

## Problem & Field Evidence
Field test on device `R58R60Y1R4P` running `GIT_SHA=c3f81e7` with `bl_prefer_stride_2=1` and `bl_heard_grid_lock=1`:
1. **Stride 2 Dogma Broke Meter Adaptability:**
   - In Session 3 (10 min show), 98.7% of swaps were forced to Stride 2 (535 out of 542 swaps).
   - In 3/4 waltz, 6/8, triplet, or 3-beat rhythms (2 intermediate beats between main kicks), Stride 2 alternates between beat 1 and beat 3 in Bar 1, and lands on beat 2 in Bar 2. This completely broke the natural musical accent.
   - Owner feedback: *"so pa v večini menjali na vsak drugi glavni beat kar ni to kar želimo ... samo sevedno daješ na drugo ... to nepomeni da potem kar preskoci mid beat... kaj ce sta umes dva umesna beata ...?!?!?!?"*
2. **Intermediate Beats (Mid-Beats) Were 100% Suppressed:**
   - `pulse_cap: 1` in remote config caused `pulseCapAllows(enabled: _pulseCap) => false`, completely suppressing brightness pulses on intermediate beats (1,181 `pc` blocks in 10 minutes!).
   - In addition, `se_pulse_gain` was 0.0, so even if allowed, intermediate beats produced zero visual change.
   - Intermediate beats felt completely skipped, frozen, or laggy.
3. **Screen Appeared to Shut Off ("vmes se je kar ugasnil"):**
   - Active palette was Monochrome (`#1C1B19` near-black vs `#F6F4E7` white).
   - While holding Color A (`#1C1B19`), mid-beat pulses were dead.
   - During a 10s gap without kicks (t=270s to 282s), clock drifted to searching and `_isSilent` dimmed screen brightness to 8% (`0.08 * _maxBrightness` ≈ 0.03).
   - On an OLED display, displaying `#1C1B19` at 3% brightness appeared completely shut off until the watchdog swap fired at 11.9s.

## Architecture & Solution (3 Pillars)
1. **Meter-Adaptive Cadence via `AccentProfile`:**
   - In `lib/audio/bar_cadence.dart`, remove rigid `preferStride2` dogma.
   - Connect `BarCadence` to `AccentProfile` ($N \in \{2, 3, 4, 6\}$):
     - When `accentContrast >= minContrast` (e.g. 1.35) and `accentCycle in {2, 3, 4, 6}`, cadence cycle length follows `accentCycle`.
     - In 3-beat rhythm ($N=3$), color swaps on beat 0 (main kick), while beats 1 and 2 are intermediate beats.
     - Fallback: when contrast collapses (flat/ambient material), smoothly fall back to tempo-derived stride.
2. **Active Mid-Beat Visual Pulse (Chroma-Preserving Saturated Breathing):**
   - In `lib/features/visualizer/visualizer_effects.dart`:
     - Allow mid-beat pulses: `pulse_cap` must not kill mid-beat pulses when `se_pulse_saturate` is active.
     - Mid-beats ($phase > 0$ or non-edge) trigger `_commitUnifiedPulse(nowMs, a)`:
       `_vsm.trigger(1.0)` with `_pulseSaturate = true` and clamped gain $\in [0.15, 0.25]$.
     - Uses `ColorSafety.brightenPreservingSaturation` so the phone breathes with energy/saturation without white flash (SPEC R4 compliant).
3. **Never-Dark Screen Luminance Floor:**
   - In `lib/features/visualizer/visualizer_screen.dart`:
     - Enforce minimum panel brightness floor $\ge 0.15 \times \text{cap}$ during silence/calm.
     - Prevent OLED blackout: even in `#1C1B19`, the panel stays visibly alive and responsive to ambient sound.

## Verification
- `flutter test test/audio/bar_cadence_test.dart`
- `flutter test test/features/visualizer/`
- `flutter analyze --no-pub` (0 errors, 0 warnings, 0 infos)
- Adversarial review via `adversarial-reviewer` agent.

## Field Refinements (Session 2 & 3 Feedback)
1. **Zero Consecutive-Beat Double Swaps:**
   - `bl_symmetry_guard` successfully blocked 19 glitch attempts in Session 2, dropping stutter swaps (`dt < 500ms`) from 20 down to 0 (0.0%).
2. **Beatless Breakdown & Ambient Squeal Freeze:**
   - User feedback: *"prevec vsiljeno kdaj dela te premike .. ce naprimer je nek mix in je tisina oz neko cviljenje ali kar koli in ni beat tukaj kar menja .. proba najti tempo ki je v smislu glasbe in naj po tem dela"*.
   - Root cause: `(_blhGridLock && !_evidence.isSilent)` in `SwapEffect` line 3530 forced `heard = true`, bypassing `HeardGate` during beatless synth/ambient breakdowns.
   - Fix: Removed `(_blhGridLock && !_evidence.isSilent)`, restoring full authority to `_heard.allowEdge(nowMs, bpm)`. When rhythmic onsets pause for > `windowBeats`, color swaps pause cleanly (`'hd'` logged) and color stands steady per SPEC R1.
3. **Instant Freeze on Stop (No Phantom Momentum Swaps):**
   - User feedback: *"sedaj ko ustavim se dvakrat zamenja ... natempo .. kar nocemo hocemo dastvar deluje live kar se zgodi v zvoku naj se prikaze"*.
   - Root cause: `_heard.heardRecently` was not checked on the fallback unified beat chain (`uc`/`ucm`), and `_blhGridLock` forced swaps during silence decay.
   - Fix: Added `_heard.heardRecently` checks to `_commitUnifiedSwap` and `uc` path. Added `_rmsGate.reset()` to `SwapEffect.reset()`. Supported remote tuning via `se_rms_gate_hold_ms` clamped to safe [500, 5000] ms. Swaps stop instantly on music stop with 0 phantom swaps.
