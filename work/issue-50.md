# Issue 50: Weak-Detection Instrumental/Vocal Tempo Cadence & Webapp Telemetry Report Calibration

## 1. Problem Statement & Field Telemetry Context (v1.7.0+130)
Across 7 field sessions on `1.7.0+130` (`SM-G780G`, 4.9 hours / 295 min, 22,182 beats):
- **Core runtime health is strong:** 100% crash-free, 0.0% freeze rate, 0 freeze escapes, 0 soft resets, 57.6 swaps/min median, and 90% Healthy sessions among active runs (median 7.5/10, p90 8.2/10).
- **User-observed runtime issue (Mobile App):** During weak-percussion passages — acoustic guitars, pianos, solo instruments, and solo vocals — color swaps still occasionally react to individual strums/notes/syllables or reset unevenly mid-bar instead of stepping smoothly and evenly on the tempo grid.
- **Webapp Audit Report False Alarms (`C:\Crowd\webapp`):** The exported Version Telemetry & Audit Report flagged 3 `CRITICAL` issues (`BPM jump`, `Lock loss`, `Drifting`) and `[✕ FAIL] Beat detection: 39.0% good beats` due to stale metric thresholds that did not account for `cm_drifting: 1` active flywheel tracking, adaptive quiet-venue `good_gate`, or idle/silent sessions (`#c4670edd`).

## 2. Root Causes

### A. Mobile App (`lib/features/visualizer/visualizer_effects.dart`, `lib/audio/bar_cadence.dart`, `lib/core/session_report.dart`)
1. **`OnsetDensityCadence` (`se_density_cadence: 1`) Ignored by `BarCadence`:**
   - `SwapEffect.sectionStrideEnabled` checked `_evidenceGate.enabled || _sectionLevel.dynEnabled || _density.rateEnabled`, omitting `_densityCadence.enabled`.
   - As a result, `_barCadence.sectionStride` remained `false` in `1.7.0+130`, and `BarCadence._onBeat` ignored `_barCadence.strideOverride` even when `OnsetDensityCadence` computed stride `2` or `4` on dense guitar/piano/vocal attacks.
   - Furthermore, `_densityCadence` was updated after `_fastStartFrame` (so fast-start sessions never updated density) and only listened to `a.gatedOnset >= 0.5` rather than including `_beatPresence.onsetEdge || liveNbEdge`.
2. **Off-Grid `blh` Interruptions and Phase Snaps During Active `BarCadence`:**
   - In `SwapEffect.onAnalyzedAudio`, `isBreakPause` (`(_heardOnset && _heard.gapBeforeMs >= 1000.0) || isDrumlessBreakHit`) bypassed `!barCadenceLeads(nowMs)`.
   - Whenever `BarCadence` ran at stride 4 (`minDroughtMs = 4 * 60000 / bpm`), any vocal syllable or guitar chord after a 1s onset gap triggered an off-grid `blh` swap and called `_barCadence.snapNextObservation(phaseOnly: false)`, yanking the flywheel off the tempo grid.
   - In `_calmBlocks`, `path == 'blh'` and `path == 'wk'` returned `false` (unblocked) even during `NO PULSE` (`_calmNow`) while `barCadenceLeads(nowMs)` was active.
3. **Phase Jumps Onto High-Frequency Guitar/Vocal Transients (`PhaseSourceSelector` & `_fastStartFrame`):**
   - When low-frequency kick trackers (`bass`, `b01`) dropped out during drumless guitar/piano/vocal passages, `PhaseSourceSelector` switched to `osf` or `nb` and fired `trackerSwitched`, triggering `_barCadence.snapNextObservation(phaseOnly: true)` (`g = 1.0`) onto off-beat strums/syllables.
   - During `_calmNow` or dense strumming (`_densityCadence.stride > 1`) when neither `bass` nor `b01` led, `BarCadence` continued adjusting its flywheel phase from noisy `osf`/`nb`/PLL crossings instead of holding its established flywheel phase (`pllTrusted: false`).
   - In `_fastStartFrame`, `a.dartBpm` / `a.dartBeatPhase` (raw per-strum IOI phase) took precedence even when `a.bpm` (smoothed BEX/consensus tempo) was confident (`>= 0.35`).
4. **Mid-Bar `AccentProfile` Stutter Resets in `BarCadence._onBeat`:**
   - When `bl_accent_cadence` was enabled, `accentPhase == 0 && _count % _stride != 0` forcibly reset `_count = 0` mid-cycle even if the previous beat had just swapped (`_beatsSinceSwap < _stride`) or when `strideOverride` was active, causing premature 1-beat swap stutters when guitar strums shifted `accentPhase`.
5. **Unfiltered Low-Confidence `bpm_jump` and Single-Window `lock_lost` in `SessionReport`:**
   - `SessionReport._scanFindings` recorded `bpm_jump` even when `bpm_conf < 0.40` (unlike `webapp/lib/analysis.ts` which gates on `BPM_JUMP_CONF_MIN = 0.4`), and marked single 2-s `lock_lost` windows as `'mid'` severity.

### B. Webapp (`C:\Crowd\webapp`)
1. **Drifting & Lock Loss False Positives (`fleetReport.ts`, `analysis/page.tsx`, `sessionVerdict.ts`):**
   - `fleetReport.ts` flagged `Low lock stability` on raw `locked_pct < 0.4` instead of `effective_lock_pct` (`locked_pct + 0.5 * drifting_pct`).
   - `computeHealth` in `analysis/page.tsx` graded `BeatClock lock` on raw `locked_pct` instead of effective lock, and graded `Drifting (BeatClock)` as `bad` (`CRITICAL`) at `>= 35%` even when `searching_pct` was `0%` (`cm_drifting: 1`).
   - Brief `lock_lost` device findings (`<= 6s` total duration, `sev === 'low'`) were promoted into `verdict.bad`.
2. **Duplicate Backlog Entries & Idle Session Contamination (`analysis/page.tsx`, `fleetReport.ts`):**
   - `normalizeIssueKey` in `fleetReport.ts` used `"tempo_instability"` while `computeScoreBreakdown` used `"bpm_jump"`, duplicating `BPM jump` and `BPM octave jumps` in the improvement backlog.
   - Pure-idle/unusable sessions (`effectiveLock == 0` and `swaps_total == 0`, e.g. `#c4670edd`) were included in active DSP cohort fault counts and health averages.
3. **Hardcoded `0.72` Beat Detection Gate in `computeHealth` (`analysis/page.tsx`):**
   - `computeHealth` graded `Beat detection` (`key: "beats"`) strictly against the fixed `GOOD_BEAT_OSF_GATE = 0.72` without consulting the session report's adaptive `good_ratio` / `good_gate` in quiet venues.

## 3. Changes Implemented
- **`lib/audio/bar_cadence.dart`:**
  - Track `_beatsSinceSwap` in `BarCadence` (reset on swap and `reset()`).
  - Guard mid-cycle `accentCadence` phase alignment in `_onBeat` with `strideOverride == null && _beatsSinceSwap >= _stride` so `accentPhase == 0` can never trigger a sub-stride stutter swap or override a density stride override.
- **`lib/features/visualizer/visualizer_effects.dart`:**
  - Include `_densityCadence.enabled` in `sectionStrideEnabled` and wire `_densityCadence.stride > 1` into `sectionStrideOverride` (floored by `_barCadence.tempoStride`).
  - Update `_densityCadence` before `_fastStartFrame` whenever `effBpm > 0` on `onsetEdge || _beatPresence.onsetEdge || liveNbEdge`.
  - In `_fastStartFrame`, prefer `a.bpm` / `a.beatPhase` over raw `a.dartBpm` / `a.dartBeatPhase` when `a.bpm > 0 && a.bpmConfidence >= 0.35`, and hold flywheel phase (`pllTrusted: false`) once `_barCadence.running` is true during `_calmNow` or `_densityCadence.stride > 1`.
  - While `barCadenceLeads(nowMs)` is true, restrict off-grid `blh` break interrupts to `a.isDropEdge || isDrumlessBreakHit` (requiring a real low-band `kickOnset`), and block `blh`/`wk` in `_calmBlocks` while `barCadenceLeads(nowMs)` is active.
  - Only snap `BarCadence` on `PhaseSourceSelector` `trackerSwitched` when switching to a bass-backed tracker (`bass` or `b01`), and set `pllTrusted = false` when `_barCadence.running` is already established during `_calmNow` or dense strumming (`_densityCadence.stride > 1`) without a bass tracker (`liveSrc != 'bass' && liveSrc != 'b01'`).
- **`lib/core/session_report.dart`:**
  - Require `bpm_conf >= 0.40` on both consecutive snapshots in `bpm_jump` scanning, and grade 1–2 snapshot (`2–4s`) `lock_lost` runs as `'low'` severity.
- **`C:\Crowd\webapp` (`lib/fleetReport.ts`, `lib/sessionVerdict.ts`, `app/(analytics)/analysis/page.tsx`):**
  - Use effective lock (`locked_pct + 0.5 * drifting_pct`) in `fleetReport.ts` and `computeHealth` (`analysis/page.tsx`).
  - Treat `Drifting (BeatClock)` as healthy/warn-only when `searching_pct` is low (`< 15%`), and deduplicate `"tempo_instability"` / `"bpm_jump"` and `"beatclock_lock_lost"` / `"lock"` in `buildImprovementBacklog`.
  - Route brief low-severity `lock_lost` (`<= 6s`) and octave-only low-severity `bpm_jump` findings to `normalBuckets` in `sessionVerdict.ts`.
  - Exclude pure-idle sessions (`effectiveLock == 0 && swaps == 0`) from active DSP scoring/faults in `fleetReport.ts`.
  - Use adaptive `report.beat.good_ratio` when available in `computeHealth` for `Beat detection`.
