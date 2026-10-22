# Issue 44 — Fast Song Transitions, Stale Tempo Hold Flush, and Cadence Stride Tuning

## Problem Statement & Context
Following field testing on device (`probe_latest_change.jsonl`, 24.7 minutes):
1. **Timing & Lead Verification:** Visual pulse anticipation timing was verified on-beat ("timing dela ok na tej verziji").
2. **Slow Adaptation on Song Change ("ko zamenjamo glasbo predolgo rabi da prilagodi .. preveckrat zgresi"):**
   - When a song ended or changed, the detector held onto the previous song's tempo for 20 to 100+ seconds (e.g. Wonderwall 91.3 BPM held when track 2 at 166 BPM started, causing the arbiter to flap between 166.5 and 91.3 BPM for over 100 seconds).
   - *Root cause 1 (Indefinite BEX Hold):* `bex_hold_max_ms` defaulted to 0.0 (infinite hold), and `pauseBexHoldTimer` froze the hold timer during silence (`features.rms < 0.004`). Thus, silence between tracks did not expire the old song's hold.
   - *Root cause 2 (TempoDwell Stale Commits):* `TempoDwell` continued dwelling on the stale candidate without clearing across track breaks.
   - *Root cause 3 (Flywheel Coast & Gliding):* `BarCadence` coasted for 8 seconds (`bl_coast_ms: 8000`), and `jumpPct` was 0.0 (instant tempo jump reseed disabled), forcing slow exponential gliding instead of instant reseed on a new song.
3. **Hyperactive Stride 2 ("kar dosti menja na dva"):**
   - The user reported that the visualizer was swapping on every second beat ("kar dosti menja na dva") in many songs where it is unnecessary.
   - *Root cause:* `se_density_cadence: 1.0` was enabled in `probe_on`. In `OnsetDensityCadence`, any song with drums produces ~2.0–2.5 onsets per beat (kick, snare, hats), exceeding `2.0 + hysteresis (0.35) = 2.35`. This locked `_densityCadence.stride = 2`, permanently overriding `BarCadence.strideOverride = 2`.

## Changes Made

### 1. `lib/audio/audio_analyzer.dart`
- **Silence Track-Gap Flush:**
  - Added `_silenceElapsedMs` tracking elapsed silence (`features.rms < 0.004 || _silentState`).
  - When silence persists for $\ge 1500$ ms (track gap or stopped playback), `_bexHeldBpm` and `_bexHeldConf` are flushed to 0.0, and `_dwell.reset()` is called.
  - `pauseBexHoldTimer` now only pauses the hold timer during brief breakdowns ($< 1500$ ms), allowing true silence to clear the state.
  - `reset()` resets `_silenceElapsedMs`.

### 2. `lib/core/dsp_params.dart`
- Registered:
  - `bl_jump_pct` (default 0.0, range 0.0 .. 20.0, recommended 6.0%)
  - `bl_jump_beats` (default 3.0, range 1.0 .. 8.0)
  - `bl_jump_min_conf` (default 0.8, range 0.0 .. 1.0)
  - `aa_silence_flush_ms` (default 0.0, range 0.0 .. 10000.0, recommended 1500.0)
- Added all to `DspParams.registry`.

### 3. Device Configuration (`probe_on`)
- Enable `bex_hold_max_ms: 3000.0` (3s expiry on unstable BEX).
- Enable `bl_jump_pct: 6.0` and `bl_jump_beats: 3.0` (reseed and snap to new tempo after 3 consistent beats of $>6\%$ change).
- Disable `se_density_cadence` (`0.0`), allowing `bl_stride_cap: 1.0` to run on stride 1 (every beat) at normal tempi (85–170 BPM), while `calm_require_bass: 1.0` handles acoustic calmness (stride 4).
