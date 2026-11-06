# Issue 51: Multidimensional Music Coupling — Decrescendo Loudness Dynamics, Piano/Slow/Fast Tempo Stability, and Soft-Attack Alignment

## 1. Problem Statement & Field Telemetry Context (v1.7.0+131)
Across 7 field sessions on `1.7.0+131` (`SM-G780G`, 3.5 hours / 210 min, 15,484 beats, mostly loud piano and mixed instrumental music):
- **Core runtime health is strong:** 100% crash-free (0 crashes), 0.0% freeze rate (0 freezes), 0 soft resets, 96/100 App Continuous Response score, and 100% healthy sessions (7/7, median 7.4/10, p90 8.2/10).
- **Remaining Field Issues & User Observations:**
  1. **BPM Jumps on Piano / Mixed Music (#1 CRITICAL in 6/7 sessions, 86%):** Sudden tempo jumps (13× to 39× per session) between consecutive windows due to piano melodic arpeggios, triadic chords, and 3:2 / 2:1 metrical aliases bypassing dwell protection (`_confEma >= bypassConf`).
  2. **Decrescendo & Dynamics Disconnect:** When music gradually gets quieter (decrescendo / acoustic passages), the app maintained rapid stride 1 swaps because `AutoGain` compensated raw volume and `SectionLevel` lacked gradual decrescendo stride progression.
  3. **Soft-Attack Phase Lag on Non-Drum / Piano Attacks:** Goff offset exhibited skew between slow (<120 BPM: -47.7 ms) and fast (>150 BPM: -31.3 ms) music, and non-bass acoustic onsets peaked 25–40 ms later than kick drums.
  4. **Lock Loss on Sudden Quiet Passages (#2 CRITICAL in #12eb5b53):** In quiet acoustic piano interludes, `BeatClock` briefly fell into searching/drifting because low transient energy allowed the tracker to wander.

## 2. Root Causes & Architecture
1. **Dwell Bypass on Aliases (`lib/audio/tempo_dwell.dart`):**
   - In `TempoDwell.decide`, `if (_confEma >= bypassConf)` unconditionally bypassed the dwell window for ANY >=25% tempo jump whenever tracker confidence was high (typical locked confidence 0.74).
   - On piano music with triplets (3:2) or octave doubling (2:1), this caused immediate false tempo jumps without requiring evidence accumulation.
2. **Tempo Hunting During Soft / Decrescendo Passages (`lib/audio/tempo_floor_guard.dart`):**
   - `TempoFloorGuard` only engaged on big drops (`candidateBpm / committedBpm < dropRatio`), ignoring sudden upward octave jumps on piano arpeggios during soft/decrescendo passages.
3. **Missing Decrescendo Stride Adaptation (`lib/audio/section_level.dart` & `lib/features/visualizer/visualizer_effects.dart`):**
   - `SectionLevel._stepDyn` was a binary cliff requiring 3 full bars of low level before entering `quiet` (stride 4). Moderate decrescendo (relative level drop to 50–70% of baseline) was completely unhandled, leaving `sectionStrideOverride` at stride 1.
4. **Soft-Attack / Acoustic Fire Lead Compensation (`lib/features/visualizer/visualizer_effects.dart`):**
   - When `liveSrc != 'bass' && liveSrc != 'b01'` (piano/vocals/acoustic guitar), the attack slope peaks later in the envelope than sharp kicks, requiring targeted lead compensation to align swaps with perceived musical beats.

## 3. Changes Implemented
1. **`lib/audio/tempo_dwell.dart`:**
   - Added `aliasRequireDwell` (dark flag `tdw_alias_require_dwell`, default `false`).
   - When enabled, candidates matching `aliasFor(candidateBpm / _committedBpm) != null` (0.5, 2/3, 0.75, 4/3, 1.5, 2.0) are NOT permitted to bypass dwell on high `_confEma`, enforcing full evidence accumulation (`kAliasDwellMs`).
2. **`lib/audio/tempo_floor_guard.dart`:**
   - Added `holdAllJumps` (dark flag `tfg_hold_all_jumps`, default `false`).
   - When enabled during `softPassage`, both downward collapses and upward octave jumps are held at `committedBpm` until energy resumes or max hold expires.
3. **`lib/audio/section_level.dart`:**
   - Added decrescendo tracking: `dynDecrescendoEnabled` (dark flag `sl_dyn_decrescendo`, default `false`), `dynDecrescendoLvl` (default 0.70, clamped 0.3..0.9), and `isDecrescendo` getter.
   - Evaluated at bar boundaries to prevent intra-bar flapping.
4. **`lib/features/visualizer/visualizer_effects.dart`:**
   - Wired `_sectionLevel.isDecrescendo` into `sectionStrideOverride` (returns stride 2 during decrescendo) and `sectionStrideEnabled`.
   - Added `_softAttackLeadMs` (dark flag `bl_soft_attack_lead_ms`, default 0.0, clamped 0.0..50.0 ms) applied to `sharedFireLeadMs` when `_phaseSel.src != 'bass' && _phaseSel.src != 'b01'`.

## 4. Definition of Done & Verification
- Unit tests in `test/audio/tempo_dwell_test.dart`, `test/audio/tempo_floor_guard_test.dart`, `test/audio/section_level_test.dart`, and `test/features/visualizer/` verifying dark launch (flag off = old behavior) and active behavior.
- `python .claude/hooks/verify.py` passes with 0 analyze issues and all test suites green.
- `adversarial-reviewer` review pass.
