# Musical Event Detector — Design Spec

**Date:** 2026-05-25
**Target version:** 1.1.1
**Status:** Draft, awaiting approval

## 1. Problem

Today the visualizer swaps effect/palette on a confidence-tiered cascade of triggers:
`isBeat` (high conf) → `isOnBeatPulse` (mid conf) → `isPulse`/kick/fallback (low conf) → forced swap (boredom 30 s / 60 s, P0 strong-beat bypass, drop-edge).

This works well when the kick is loud and clear. It **fails on slow/melodic music** (piano, vocals with pads, ballads): BPM detector destabilises (35 094 `bpm_jump` events / 32 sessions = ~1 jump per 3 s), confidence collapses, low-conf tier opens fallback paths, and visuals swap on noise, hi-hats, or synthesised fallback pulses. User perceives this as **"app pulses on its own"**.

The hard rule from the user is absolute:

> **The visual effect MUST NEVER change without a real audible trigger.**

Today three mechanisms violate this rule:

1. **Fallback pulse generator** (`audio_analyzer.dart:719`) — synthesises a pulse after 700 ms of silence.
2. **Boredom forcing** (`visual_boredom_detector.dart:79, 161–165`) — forces a swap at 60 s hard ceiling and at 30 s + sustained energy.
3. **BeatClock predict-only beats in low-confidence state** — flywheel keeps firing predicted beats when no real onset evidence supports them.

## 2. Goals

1. **Zero auto-swaps.** Every swap must be traceable to a real audible event in the ±50 ms window before the swap.
2. **Slow / melodic music works.** When there is no kick but there is a guitar strum, piano chord, vocal phrase, or pad swell, the visual still reacts — but only on those events.
3. **Noisy / dense music doesn't over-fire.** When dozens of small onsets per second occur (hi-hat rolls, granular textures), the detector picks the prominent ones only.
4. **Keep what already works.** Clear-beat path (high-confidence kick + BPM lock) stays untouched. The high-conf tier in `visualizer_effects.dart:43` continues to gate on `isBeat` only.
5. **Telemetry to validate.** Every auto-swap is logged with its reason so we can measure orphan rate after deploy.

## 3. Non-goals

- No per-song fingerprinting / track learning. Only **live, session-local** profile of recent audio.
- No genre classifier. Behaviour adapts to onset density and confidence, not to "this is jazz".
- No removal of venue calibration, silence detector, or beat detector — these stay.
- No new UI. All tuning via `dsp_version_config`.

## 4. High-level architecture

```
audio_analyzer
   ├─ existing: beat_detector → isBeat, bpmConfidence, beatClockState
   ├─ existing: pulse_detector, kick path
   ├─ NEW: MusicalEventDetector
   │     ├─ multi-band onset prominence (sub-bass, bass, mid, high, flux)
   │     ├─ rolling baseline (4 s median) + peak level (8 s p90)
   │     ├─ adaptive prominence threshold from local density
   │     └─ emits: MusicalEvent { t, strength01, dominantBand, prominence }
   └─ delivers AnalyzedAudio { ..., musicalEvent }

visualizer_effects.SwapEffect
   ├─ MODE_CLEAR_BEAT  (bpmConfidence ≥ 0.42 AND beatClockState ∈ {locked, drifting})
   │     → existing high/mid-conf tiers, unchanged
   ├─ MODE_MUSICAL_EVENT  (otherwise — slow, melodic, sparse, low-conf)
   │     → only on MusicalEvent above adaptive prominence
   ├─ REMOVED: fallback pulse path (kept for animation, not for swap)
   ├─ REMOVED: boredom forced swap (boredom_detector still emits hints, but no swap)
   └─ keep: rate limiter (absolute 250 ms floor, dynamic per-mode floor)
```

## 5. Components

### 5.1 MusicalEventDetector (new file: `lib/audio/musical_event_detector.dart`)

**Inputs (per frame, ~60 Hz):**
- `onset` (broadband) — already in pipeline
- `bands[]` — sub-bass, bass, mid, high (existing)
- `spectralFlux` — existing
- `rms`, `gatingMask` — for silence gating
- `bpmConfidence`, `beatClockState` — to decide mode

**State:**
- `baseline` per band: rolling median over last 4 s (≈ 240 samples)
- `peakLevel` per band: rolling 90th percentile over last 8 s
- `density`: count of candidate events in last 4 s (sliding)
- `lastEventT`: ms timestamp of last emitted event

**Per-frame logic:**
```
if gatingMask < 0.15: no event, decay state, return
for each band b in [subBass, bass, mid, high, flux]:
    norm[b] = (signal[b] - baseline[b]) / max(peakLevel[b] - baseline[b], epsilon)
strength = max(norm[b])
dominantBand = argmax(norm[b])

prominence = strength
                * (1 if isLocalMax(±150ms window) else 0)
                * densityScaler(density)
                * confidenceWeight(bpmConfidence)

if prominence ≥ promThresh AND now - lastEventT ≥ minGap:
    emit MusicalEvent(now, prominence, dominantBand)
    lastEventT = now
```

**Adaptive scalers:**
- `densityScaler`: density > 5 ev/s → 0.7 (suppress), density < 0.5 ev/s → 1.2 (boost). Range [0.7, 1.2].
- `confidenceWeight`: when `bpmConfidence ≥ 0.42` MusicalEventDetector is **passive** (we are in MODE_CLEAR_BEAT). It still emits for telemetry but SwapEffect ignores.
- `promThresh`: default 2.4, tunable via `dsp_version_config.med_prom_thresh`
- `minGap`: default 450 ms in musical mode (tuneable, range 350–800 ms)

**Selection (key for "feels human"):**

Within each `minGap` window we **collect candidates** and emit the highest-prominence one at the end of the window (≤ 80 ms latency). This is the "pick the strongest accent, not the first" rule. Implementation: buffer for 80 ms post-prominent-onset, emit best.

### 5.2 SwapEffect changes (`lib/features/visualizer/visualizer_effects.dart`)

**Mode selection (added at the top of swap decision):**
```dart
final bool inClearBeatMode =
    a.bpmConfidence >= 0.42 &&
    (a.beatClockState == BeatConfidence.locked ||
     a.beatClockState == BeatConfidence.drifting);
```

**MODE_CLEAR_BEAT path:** unchanged. Existing confidence-tiered cascade runs as today. Min gap = 350 ms (locked) / 600 ms (searching).

**MODE_MUSICAL_EVENT path:** swap triggers only on `a.musicalEvent != null && a.musicalEvent.prominence >= acceptThresh`. Min gap = `_musicalModeMinGap` (default 450 ms, configurable).

**Removed code paths:**
1. Fallback-pulse-as-swap-trigger: `_lastFallbackPulse` triggered swap. Now `_lastFallbackPulse` only feeds the visual intensity animation; it does NOT flow into the swap decision.
2. `VisualBoredomDetector` forced-swap branches at `visual_boredom_detector.dart:79` (60 s hard ceiling) and `:161–165` (sustained energy 30 s). Replaced with: detector still emits `boredomHint` (a soft signal), but `SwapEffect` ignores it for actual swaps. The hint is logged to telemetry for later analysis.
3. `BeatClock` predict-only beats when `bpmConfidence < 0.42`: the existing check at `visualizer_effects.dart:43` already filters this for high-conf tier — we extend it so that in the searching state the predicted-beat path NEVER triggers a swap (only real onset evidence does).

**Kept:**
- Absolute 250 ms floor (`visualizer_effects.dart:226`)
- Cadence regulator (smoothing clusters)
- Twin detector (main vs side beat) — still applied to musical events
- Silence gating (already at audio_analyzer level)

### 5.3 Telemetry extension (`lib/core/session_event_logger.dart`)

New event: `effect_swap_auto`. Logged on **every** automatic swap (both modes).

```dart
{
  "e": "effect_swap_auto",
  "t": <ms since session start>,
  "mode": "clear_beat" | "musical_event",
  "reason": "isBeat" | "isOnBeatPulse" | "kick" | "musical_event",
  "bpm_conf": 0.42,
  "bpm_state": "locked",
  "gating": 0.78,
  "energy": 0.55,
  "prom": 2.7,            // null in clear_beat mode
  "band": "mid",          // null in clear_beat mode
  "since_last_ms": 612
}
```

Logger has rate-limit guard: max 1 event per 200 ms to avoid log spam. Already-existing `effect_change` (user-initiated) stays distinct.

### 5.4 Remote config additions (`dsp_version_config`)

| Param | Default | Range | Meaning |
|---|---|---|---|
| `med_enabled` | true | bool | Master toggle for MusicalEventDetector |
| `med_prom_thresh` | 2.4 | 1.5–4.0 | Prominence multiplier over baseline |
| `med_min_gap_ms` | 450 | 300–1200 | Min gap between musical-mode events |
| `med_density_low` | 0.5 | 0.1–2.0 | ev/s below which threshold relaxes |
| `med_density_high` | 5.0 | 2.0–15.0 | ev/s above which threshold tightens |
| `med_baseline_win_s` | 4 | 2–8 | Rolling baseline window |
| `med_peak_win_s` | 8 | 4–16 | Rolling peak window |
| `med_selection_win_ms` | 80 | 0–200 | Pick-best buffer window |

## 6. Data flow

```
Frame (60 Hz):
  audio → AutoGain → noiseGate
       → BeatDetector → isBeat, bpmConfidence, beatClockState
       → MusicalEventDetector → musicalEvent (or null)
       → AnalyzedAudio packet
SwapEffect.tick(a):
  if shouldHold(a): return                     // silence, warmup
  mode = inClearBeatMode(a) ? CLEAR_BEAT : MUSICAL_EVENT
  trigger = (mode == CLEAR_BEAT)
              ? clearBeatTrigger(a)
              : (a.musicalEvent != null && a.musicalEvent.prominence >= med_prom_thresh)
  if !trigger: return
  if (now - lastSwap < currentMinGap(mode)): return
  doSwap(a)
  logger.logEffectSwapAuto(mode, reason, a)    // telemetry
```

## 7. Edge cases

| Case | Behaviour |
|---|---|
| Silence (no audio in venue) | gatingMask < 0.15 → MusicalEventDetector emits nothing → no swap. Visual frozen. |
| Loud noise (crowd cheer, no music) | High RMS but no rhythmic structure → onsets spike then plateau → not local maxima → no events. Verified by isLocalMax check. |
| Sudden tempo change (DJ transition) | BPM jumps → conf drops < 0.42 → mode switches to MUSICAL_EVENT → onsets keep driving swaps until BeatDetector relocks. Smooth handoff. |
| Vocals only (a capella) | Vocal phrase peaks → spectralFlux + mid band onsets pass prominence → swap on phrase boundaries. Sparse, musical. |
| Very fast EDM (180 BPM) | bpmConfidence high → MODE_CLEAR_BEAT → existing countdown skipping at >130 BPM holds color across subdivisions. No change from today. |
| Breakdown / break section | Energy drops, no onsets pass prominence → no swaps. Color holds. **This is the fix.** |
| User manually changes effect | `effect_change` event logged as today (distinct from `effect_swap_auto`). |

## 8. Rollout & validation

**Phase A (v1.1.1, this spec):**
1. Implement MusicalEventDetector + SwapEffect mode split + telemetry event.
2. `med_enabled` defaults to **false** in the v1.1.1 `dsp_version_config` row. We enable it per device for beta testers via existing per-device override path.
3. Beta testers run for 1 week; we collect `effect_swap_auto` events.

**Phase B (analysis, post-deploy):**
4. Verify swap rate by `bpm_state` and `mode`. Target: zero swaps in pure silence sections; ≤ 2 swap/s sustained in musical mode; preserved swap density in locked mode.
5. Tune `med_prom_thresh`, `med_min_gap_ms`, `med_density_*` per genre signal in telemetry.

**Phase C (v1.1.2):**
6. Enable `med_enabled` globally if Phase B confirms improvement.

## 9. Testing

- **Unit tests** (`test/audio/musical_event_detector_test.dart`):
  - silence frames → no events
  - sustained sine wave → no events (no onsets pass)
  - synthetic onset train at 1 Hz → events at 1 Hz
  - synthetic onset train at 10 Hz → density scaler tightens threshold; events thinned
  - prominence selection: two onsets in 80 ms window → only stronger emitted

- **Integration test** (`test/features/visualizer/swap_effect_mode_test.dart`):
  - feed AnalyzedAudio sequence with `bpmConfidence` ramping 0.0 → 0.8 → 0.0 → verify mode transitions and that no swap fires without a corresponding event
  - boredom hint without events → no swap (regression for removed boredom forcing)
  - 60 s of silence → zero swaps (regression for removed fallback)

- **Manual venue test** with three reference tracks:
  - clear EDM kick track (locked mode behaviour preserved)
  - piano ballad (musical mode reacts to chord changes, no over-fire)
  - long breakdown in a deep house track (visual holds during break, resumes on drop)

## 10. Risks

| Risk | Mitigation |
|---|---|
| Removing boredom forcing makes the visual feel "dead" during quiet venues | Boredom hint still emitted to telemetry; if Phase B shows real user complaints, reintroduce as a *palette*-only soft rotation (not effect swap), gated by a separate flag |
| Musical mode under-fires for melodic music too | `med_prom_thresh` is remote-tunable; lower to 2.0 if telemetry shows too-few swaps |
| Performance cost of multi-band rolling baseline | 5 bands × 240-sample rolling median ≈ negligible (< 0.2 ms/frame). If problem, switch to EMA approximation |
| Telemetry log spam | Rate limit 1 event / 200 ms in logger; absolute swap floor is already 250 ms so collision is rare |

## 11. Files touched

**New:**
- `lib/audio/musical_event_detector.dart` (~250 LOC)
- `test/audio/musical_event_detector_test.dart`
- `test/features/visualizer/swap_effect_mode_test.dart`
- `supabase/med_config_migration.sql` (adds `med_*` columns to `dsp_version_config`)

**Modified:**
- `lib/audio/audio_analyzer.dart` — instantiate MED, attach `musicalEvent` to `AnalyzedAudio`. Remove fallback pulse from swap-trigger path (keep for animation only).
- `lib/features/visualizer/visualizer_effects.dart` — mode split, ignore boredom forced-swap branches, ignore predicted-beat-only in searching state.
- `lib/audio/visual_boredom_detector.dart` — keep computing hint; remove direct swap forcing.
- `lib/core/session_event_logger.dart` — add `logEffectSwapAuto`.
- `lib/core/supabase_service.dart` — read/write new `med_*` config fields.

**Estimated diff:** +400 / −80 LOC.

## 12. Open questions

None blocking. The following can be decided during implementation:
- Exact rolling-baseline implementation (true median vs EMA)
- Whether `dominantBand` influences palette choice (out of scope for v1.1.1)
