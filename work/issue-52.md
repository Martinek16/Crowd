# Issue 52 — Silence auto-close during quiet music & live config stabilization

## Status: VERIFIED
**Date:** 2026-11-06  
**Build:** `1.7.0+133` (sha pending)  

## Symptom
During build `1.7.0+132` testing on Samsung Galaxy S20 FE (`R58R60Y1R4P`), sessions spontaneously closed back to the home screen after 30 seconds of quiet acoustic/piano passages ("sedaj se mi veliko sesnou kar sam zaključi"). Furthermore, responsiveness felt degraded due to stacked experimental flags.

## Root Cause
1. **Silence auto-close false trigger**: In `VisualizerScreen`, `_idleAutoCloseMs` was set to only 30 seconds (`30 * 1000`) and checked `analyzed.beatClockState != BeatConfidence.locked`. During quiet piano passages, RMS dropped below 0.005 and BeatClock drifted, causing `isQuiet` to stay true for 30 seconds and calling `_exitVisualizer()`.
2. **Conflicting live config flags**:
   - `tdw_alias_require_dwell: 1` imposed an unnecessary 6-second dwell delay on harmonic tempo adaptations.
   - `tfg_hold_all_jumps: 1` held all upward/downward octave jumps in quiet passages, trapping tempo.
   - `bl_soft_attack_lead_ms: 25.0` caused non-bass attacks to fire 25ms early.
   - `sl_dyn_decrescendo: 1` forced stride 2 on volume drops, causing stride thrashing.
   - `se_pulse_gain: 0.2` caused harsh white flashing on un-swapped beats.

## Change
1. `lib/features/visualizer/visualizer_screen.dart`:
   - Raised `_silenceAutoCloseAfter` and `_idleAutoCloseMs` from 30 s to 120 s (2 minutes).
   - Changed `isQuiet` condition to only trigger when `analyzed.beatClockState == BeatConfidence.searching` (clock completely lost) instead of `!= locked`.
2. Supabase Live Config (Row 10):
   - Set `tdw_alias_require_dwell = 0`
   - Set `tfg_hold_all_jumps = 0`
   - Set `bl_soft_attack_lead_ms = 0`
   - Set `sl_dyn_decrescendo = 0`
   - Set `se_pulse_gain = 0.0`
3. Version bump: `1.7.0+133`.
