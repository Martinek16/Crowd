# issue-129 — Pulse v2: hybrid core + phase-clocked rings (dark `pe_v2`, `pe_v2_bg`)

## Status
Design & implementation (dark-launched).

## Symptom / Motivation
Current sharp Pulse (`pe_sharp = 1`, `pe_adapt = 0`) uses a 300–800 ms ring lifetime, fixed `ease = 2.0`, constant alpha 1.0, hard eviction at 2 rings, and a static background. At slow tempos (< 80 BPM) rings exit before the next beat leaving the screen empty; at fast tempos (> 140 BPM) it looks twitchy; from a distance (> 5 m) average screen brightness grows toward the end of the beat instead of peaking on the beat.

## Design (Owner decisions, 2026-12-14)
1. **Dark-launch isolation:** `pe_v2` (default `0`, `>= 0.5` on) as a separate mode inside `PulseEffectV2`; `pe_sharp` and `pe_adapt` remain untouched.
2. **Hybrid model:**
   - **Core** (always visible, never disappears — including NO PULSE and silence): pure function of interval phase `phaseI` (anticipation contraction in last 15% of interval, Broca–Sulzer pop `exp(-dt / 90 ms)` on hit).
   - **Rings**: spawned on the `ShowClock` (or host `syncTick`) beat grid (`beatIdx % stride == 0`), freezing their parameters (`t_emit`, `T`, `w0`, `alpha0`, `p`) at spawn so mid-flight rings never jump or vanish on section/stride/BPM transitions. Rings travel from `r_core` to `R_max = 0.47 * S` (never leaving the screen) and fade smoothly in the final 40% (`smoothstep(0.60, 1.00, u)`).
3. **Data-driven adaptation (no genre hardcoding):**
   - Lifetime and speed derived from tempo in beats: `T = clamp(n * I, 700, 2800)` ms with `n = {quiet: 1.5, normal: 2.0, drop: 3.0}`, ensuring `T >= 1.5 * I` so the previous ring is still visible when the next spawns (`ceil(T / I) <= 3` rings).
   - `SectionLevel` (`quiet / normal / drop`) drives stride (`I_min = {quiet: 800, normal: 450, drop: 400}` ms, hard floor `>= 400 ms`, `>= 500 ms` for saturated red B) and ring count; stride updates only on downbeat.
   - Accents follow the shared dual-band `AccentSelector` (`lib/audio/accent_selector.dart`, owned by `MusicalConductor` — same source as Flash `fe_punch`; `AccentProfile` remains BeatClock's), falling back to bar downbeat / beat 3 when no position stands out.
   - Post-AGC energy is stretched `e' = clamp((e - 0.40) / 0.20, 0, 1)` for subtle fine modulation only.
4. **Background:** pure colour A by default; optional background pulse A → B behind `pe_v2_bg` (default `0`), strictly clamped by WCAG relative luminance `|L(mix_max) - L(mix_min)| < 0.08`.
5. **Solo + Group Mode parity:** unified `phaseI` and `beatIdx` from local `ShowClock` or host `syncTick`, so host and client render the same frame.
6. **NO PULSE & silence:**
   - Loss of pulse (`conf < 0.35` for ≥ 2 s; recovery `conf > 0.55` for ≥ 2 beats on next downbeat): 2-bar flywheel coast with fading pop/alpha, then 1.5 s transition into 4 s breathing + 1 slow ring every 4 s.
   - Silence: calm core breathing (8 s, ±4 %) + 1 resting ring at `0.6 * R_max` (alpha 0.4).
   - Zero `emitVisualEvent('pu', ...)` in NO PULSE and silence.

## Keys (clamped, dark)
- `pe_v2` (0/1, default 0)
- `pe_v2_bg` (0/1, default 0)

## Mandatory tests
- (a) Spawn spacing `>= 400 ms` across all combinations (`>= 500 ms` for saturated red).
- (b) Visible rings `<= 3` at all times.
- (c) Luminance envelope `C(t)`: `argmax C(t)` in first 15% of interval and `C(end)/C(peak) <= 0.7`.
- (d) Core visible (`area_B > 0`) in EVERY frame across all states (confident pulse, unreliable pulse, silence).
- (e) Zero mid-flight ring jumps or evictions on transitions (`normal -> drop`, `stride 2 -> 1`, BPM step).
- Matrix: 70 / 120 / 170 BPM × quiet / normal / drop × confident / unreliable pulse + silence + transitions.
- Solo vs Group Mode host/client parity test.
- Zero `pu` visual events emitted in NO PULSE and silence.
- Flag off (`pe_v2 = 0`): bit-identical to existing `pe_sharp` / `pe_adapt`.

## Revert
Set `pe_v2 = 0`, `pe_v2_bg = 0` in `dsp_config`.
