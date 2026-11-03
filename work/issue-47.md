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
4. **Bass Retention Through Verse Pauses & Tempo Octave Lock (Eminem - Not Afraid):**
   - User feedback: *"deluje kar dokaj ok sem gledal .. kdaj se zatakne in nedeluej npr imas eminem not afraid kjer imamo dva beata en v ozadju kjer nek deeep in je tak da menja najn ampak ker umes preneha .. na ta tempo ali kaj in je potem tako da mo ta bobni ki so visji in tako naprej potem menja ko slisi tega dep .. potem pa ko ga ne potem na te bobne in potem skoz menja ..."*
   - Root cause 1: `PhaseSourceSelector` demoted away from `bass` tracker after just 2 beats (`_lowBeats >= 2` = 1.3s at 89 BPM). In hip-hop/pop where 808 sub-bass rests for 1-2 bars during verses, it constantly ping-ponged to `osf` (snare/clap off-beat phase), then challenged back 2 beats later.
   - Root cause 2: Switching between active trackers in `SwapEffect` did not trigger phase snapping (`takeEntered()` only fired on entry from non-tracker).
   - Root cause 3: Native PLL oscillated between 89 BPM and 180 BPM doubled octave (`htg_allow_drifting` was 0, so `HalfTempoGuard` could not evaluate while `BeatClock` sat in `drifting` state due to `nat_salience_lock`).
   - Fix:
     - Added `bl_pl_bass_demote_beats` (default 2.0, configurable/clamped 2.0–16.0, tuned to 6.0 in probe): `bass` / `b01` retains grid leadership through 1–2 bar verse bass dropouts without demoting to `osf`.
     - Added `takeTrackerSwitched()` in `PhaseSourceSelector` and wired in `SwapEffect`: when `bl_pl_tracker_snap=1`, switches between active trackers call `_barCadence.snapNextObservation(phaseOnly: true)`, avoiding mid-beat phase stumbles without winding the period integral.
     - Configured `htg_allow_drifting=1`, `htg_min_bpm=140.0`, `htg_hold_ms=3000.0`, `htg_onset_min=0.35`, `nat_salience_min=1.40`, and `bc_confirm_drifting=2`: `HalfTempoGuard` folds doubled 180 BPM tempo back to 90 BPM base tempo in drifting state.
5. **Effective Lock Scoring & BeatClock Lock Confirmation During Half-Tempo Fold:**
   - Field observation: In v126 and v127, live performance was rated ~95% accurate by user with 0 freezes and perfect cadence, but telemetry showed scores dropping to 60–63 (v126) and 76–77 (v127), flagging sessions as POOR due to `locked_pct = 0%–48%` and `drifting_pct = 51%–97%`.
   - Root cause 1: Scoring formula in both app (`lib/core/session_report.dart`) and webapp (`lib/analysis.ts`) gave 25 points strictly to `locked_pct` and 0 points to `drifting_pct`. Since `cm_drifting: 1` was deployed, `drifting` maintains active cadence and grid lock safely; treating it as complete lock failure penalized sessions by ~24 points.
   - Root cause 2: In `lib/audio/audio_analyzer.dart`, `nativeIsBeat` was unconditionally muted (`false`) when `htgFold != 1.0` (e.g. 180 -> 90 BPM). Because `bc_confirm_window_frac` was default 0.0, onset confirmations required exact single-frame coincidence with phase crossings, causing `_confirmedBeats` to rarely reach the threshold to promote from `drifting` to `locked`.
   - Fix:
     - `lib/core/session_report.dart` & `webapp/lib/analysis.ts`: Introduced `effectiveLock = (lockedPct + 0.5 * driftingPct).clamp(0.0, 1.0)` in score calculation, quality thresholds, and penalty caps.
     - `lib/audio/audio_analyzer.dart`: When `htgFold != 1.0`, allow native ticks near the true downbeat (`phase < 0.22 || phase > 0.78`) to confirm the beat (`nativeIsBeat = true`), rejecting only phantom ticks at phase ~0.5.
     - Unit tests added in `test/core/session_report_test.dart` and verified against webapp test suite.
6. **Silence Auto-Close Timeout (30s & Host Support):**
   - User feedback: *"zakaj se se session ne ugasne ko je minuta tisine .. in to prestavimo na 30 sec ... sepravi da sessni kar ne stojijo ..."*
   - Root cause:
     - The original 60s `_silenceAutoCloseTimer` in `_VisualizerScreenState` was hooked to `SilenceDetector.silenceStream`, which permanently disables processing (`_hasEverDetectedAudio = true`) after the first audio frame at startup, rendering the 60s timer dead mid-session.
     - The mid-session `_idleAutoCloseMs` check in `onAudioFeatures` was hardcoded to 3 minutes (180s), not 60s, and reset to null on any ambient noise.
     - Both checks strictly checked `widget.role == VisualizerRole.solo`, completely excluding `VisualizerRole.host` from auto-closing on silence.
   - Fix:
     - Set `_idleAutoCloseMs = 30 * 1000` (30s) and `_silenceAutoCloseAfter = Duration(seconds: 30)`.
     - Extended checks to `widget.role != VisualizerRole.client` so hosts also auto-close and write `ended_at` to Supabase.
     - Added `analyzed.raw.rms < 0.005` to the silence condition to prevent minor ambient noise-floor jitter from resetting the timeout.
     - Verified in field test `061aa9b1`: session cleanly auto-closed after 54s silence at 1035s total runtime.

7. **Fleet Audit Diagnostics & Remote Config Live Deployment (5 Sessions, 4.9h Playtime):**
   - Fleet metrics: Fleet Score 8.3/10 (p50: 8.3, p90: 8.7), frame p95 = 8.4 ms, frame drops = 0.0%, 0 watchdog escapes, SuperFlux pass ratio = 90.2%, cadence fraction = 95%.
   - Root cause of #1 BPM jumps (80% prevalence):
     - Within-track octave/hemiola ping-ponging (e.g. `114.4 <-> 173.3` at 1.5x ratio; `80.9 <-> 160` and `99.5 <-> 196.7` at 2.0x ratio) due to high `htg_min_bpm: 160` and long `htg_hold_ms: 6000` with `htg_allow_drifting` disabled.
     - Track transitions in playlists (e.g. `150 -> 83.5 BPM`) legitimately registering ≥25% delta.
   - Root cause of #2 Lock loss (80% prevalence):
     - 95%+ driven by prolonged inter-track silence or unattended device sitting in quiet room (e.g. 1756s phantom lock loss in `8b8a2d7e`). Resolved by 30s auto-close in build 128.
   - Production Config Deployed (`dsp_config` row 10, verified 196 keys):
     - `se_pulse_gain`: `0.20` (unblocks visual mid-beat breathing gain)
     - `se_pulse_saturate`: `1` (chroma-preserving saturation boost, no white flash)
     - `pulse_cap`: `0` (permits non-edge intermediate pulses)
     - `htg_allow_drifting`: `1` (folds doubled octave during drifting state)
     - `htg_min_bpm`: `140.0` (catches 70-85 BPM doubled tempos)
     - `htg_hold_ms`: `3000.0` (resolves octave error in 3s instead of 6s)
     - `bc_confirm_drifting`: `2` (faster promotion from drifting to locked)
     - `bl_pl_tracker_snap`: `1` (instant phase snap on tracker handover)
     - `bl_pl_bass_demote_beats`: `6.0` (808 sub-bass retention through verse gaps)
     - `noct_high_ratio`: `0.20` (tightened from 0.35 to catch fast Native PLL aliases)
     - `bpm_conf_min`: `0.25` (raised from 0.20 to reject noisy bins)

8. **Cadence Telemetry Fix (`cad_frac` & Intermediate Pulses):**
   - In `lib/core/session_event_logger.dart`, `cad_frac` was calculated over `_visualGapsMs` (`gaps`), which aggregates both color swaps and intermediate breathing pulses.
   - Fractional and sub-beat pulses (g < 0.5 * beatMs) do not match whole beat multiples (n >= 1), which artificially lowered the reported `cad_frac` from 0.95 down to 0.25–0.28 even though color swaps were 100% locked to the 2-beat grid.
   - Fixed `cad_frac` to calculate on `_swapGapsMs` (`cadGaps = swapGaps.isNotEmpty ? swapGaps : gaps`), perfectly matching all other `cad_*` metrics (`cad_jitter_p95`, `cad_jitter_max`, `cad_drought`, `swap_interval_cv`). Added unit test in `test/core/session_event_logger_test.dart`.
