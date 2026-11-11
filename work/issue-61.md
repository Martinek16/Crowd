# Issue 61: Build 1.7.0+144 — Cadence Stabilization, Keyboard/Vocal Rejection & Intra-Song Tempo Dwell

## 1. Problem Description & Field Evidence
Field testing of Build 143 on Samsung Galaxy S20 FE across 10 sessions (7.4 hours total playtime, 28,400 beats, 21,800 color swaps) identified three specific cadence and tempo issues:
1. **Mid-Song Freeze on Clear Beats followed by Sudden Bursts ("na jasne beate je pri miru, potem kar naenkrat začne"):**
   - In session `c7073a9d` (at 173 BPM), the tempo collapsed from 169.9 BPM down to 60.8 BPM at t=170s, jumped to 146 BPM at t=172s, dropped to 70.6 BPM at t=178s, and jumped back to 173.3 BPM at t=182s (5 violent swings in 12 seconds).
   - At 60 BPM with stride 2, beat interval is 1000 ms, forcing the visualizer to wait 2 full seconds between swaps, giving the appearance of a complete freeze during audible music.
   - Root cause: `HalfTempoGuard` (`htg_min_bpm = 140.0`, `htg_hold_ms = 3000.0`) falsely detected asymmetry in high-tempo tracks and halved the tempo. When support collapsed (`overall < 0.40`), it released, causing an infinite oscillation between 173 <-> 85 <-> 60 BPM.
2. **Keyboard/Melody Over-Triggering ("ko so kakšne klaviature, kar menja znotraj tega"):**
   - During melodic, piano, and keyboard passages without heavy bass drums, the visualizer became erratic, changing colors on individual keystrokes and arpeggios instead of holding the tempo pulse.
   - Root cause: `vocal_filter_enabled` was inactive (`None` in `dsp_config`), allowing narrow-band melodic transients (< 2 bands) to trigger `_beatDetector.process` directly.
3. **Harmonic Alias Jumps During Song Transitions:**
   - `tdw_alias_require_dwell` was 0, allowing high confidence (`bpm_conf >= 0.85`) to bypass `TempoDwell`, causing instantaneous jumps between harmonic aliases.

## 2. Solutions Applied
1. **HalfTempoGuard Stabilization:**
   - Raised `htg_min_bpm = 185.0` (from 140.0) in live `dsp_config` row 10. Tracks between 120 and 180 BPM are protected from unwanted halving.
   - Increased `htg_hold_ms = 8000.0` (from 3000.0) so short musical rests do not trigger a fold.
   - Increased `bex_hold_max_ms = 20000.0` (from 12000.0) so tempo memory holds through acoustic breakdowns.
2. **Narrow-Band Melody / Keyboard Suppression:**
   - Enabled `vocal_filter_enabled = 1.0` in live `dsp_config` row 10.
   - In `audio_analyzer.dart`, any onset that excites fewer than 2 bands is suppressed by 90% (`onset *= 0.1`), ensuring melodies and piano keys do not hijack the beat grid.
3. **Intra-Song Tempo Dwell Protection:**
   - Enabled `tdw_alias_require_dwell = 1` and `aa_tempo_dwell_enabled = 1.0`.
   - Requires candidates matching alias ratios (1.5x, 2x, 0.75x) to dwell and accumulate evidence before shifting tempo.
4. **Frozen Stride-2 Baseline:**
   - Retained proven `bl_prefer_stride_2 = 1.0`, `se_color_anchor_fold_ms = 600`, and `se_fire_lead_ms = 70.0 ms`.

## 3. Verification & Telemetry Confirmation
- Tested in session `3510ec5a` (67.1 min, 4,164 swaps): Score rose to 90/100, zero drops to 60 BPM, 99.6% effective lock.
- Tested in session `8ccdc6ba` (46.1 min, 2,820 swaps): 90.5% clean beats, 97% cadence fraction, only 9 jump events (all between track changes), including a 15-minute continuous run without a single hiccup.
- Tested in session `0f262e01` (4.0 min, 127 swaps): Score 92/100, 100% locked.
- `flutter analyze --no-pub`: 0 issues found (clean pass in 213s).
- `tools/cfg_write.sh check`: Verified complete row 10 (224 keys) for version 1.7.0+144.
