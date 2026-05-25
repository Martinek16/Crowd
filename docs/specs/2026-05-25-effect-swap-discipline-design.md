# Effect-Swap Trigger Discipline — Design Spec (Path B)

**Date:** 2026-05-25 (revised after critical review)
**Target version:** 1.1.1
**Status:** Draft, awaiting approval

## 1. Problem

The visualizer must change effect/palette **only on a real audible trigger**. Today three mechanisms violate this rule and produce the user-reported "app pulses on its own", especially during slow/melodic music:

1. **Fallback pulse generator** (`audio_analyzer.dart:719`) — synthesises a pulse after 700 ms of silence, which then feeds the swap path.
2. **Boredom forced effect swap** (`visual_boredom_detector.dart:79, 161–165`) — forces an effect swap at 60 s hard ceiling and 30 s + sustained energy.
3. **Low-confidence tier opens too wide** (`visualizer_effects.dart:38–50`) — when `bpmConfidence < 0.42`, predicted beats and unfiltered onsets/kicks all become valid swap triggers, so noisy/slow music over-fires.

Telemetry over 32 sessions (v1.0.8 + v1.0.9 + v1.1.0) shows **35 094 `bpm_jump` events** (~1 jump / 3 s), confirming the BPM detector spends a lot of time below the high-conf gate — exactly where the low-conf tier becomes permissive.

Hard rule from user:
> **Effect MUST NEVER change without a real audible trigger.**

This spec is **Path B** — chosen over a heavier MusicalEventDetector approach because (a) the dominant fix is closing the three leaky paths, not building a new detector, and (b) we have no telemetry yet to justify a 400-LOC new component. If Path B telemetry shows residual problems on slow music, Path C (new detector) follows as v1.1.2.

## 2. Goals

1. **Zero auto-swaps without a real onset.** Every swap must trace back to a real `onset` peak in the ±50 ms window before the swap.
2. **Slow / melodic music doesn't over-fire.** Adaptive prominence gate suppresses sub-threshold onsets in low-confidence mode.
3. **Clear-beat case unchanged.** High-confidence cascade in `visualizer_effects.dart` keeps current behaviour.
4. **App still "feels alive" in long quiet stretches.** Boredom timer triggers a **palette-only soft rotation** (not effect swap) after configurable timeout.
5. **Telemetry first.** Every auto-swap is logged with reason so we can measure orphan rate in v1.1.1 and tune v1.1.2.

## 3. Non-goals

- No new `MusicalEventDetector` component (deferred to v1.1.2 if needed).
- No per-song fingerprint, no genre classifier.
- No UI changes. All tuning via `dsp_version_config`.
- No removal of venue calibrator, silence detector, twin detector, or BeatClock — those stay.

## 4. Architecture (delta from current)

```
audio_analyzer (UNCHANGED structurally)
   ├─ beat_detector → isBeat, bpmConfidence, beatClockState
   ├─ pulse_detector, kick path
   ├─ silence_detector
   ├─ NEW small util: OnsetProminenceGate
   │     ├─ rolling baseline of `onset` over 4 s (EMA, no full buffer)
   │     ├─ rolling p90 over 8 s (approx via EMA-max)
   │     └─ accept(onset) = (onset - baseline) / (peak - baseline) ≥ promThresh
   └─ fallback pulse path: still drives intensity animation; NOW tagged
        with `fromFallback=true` so SwapEffect can refuse to swap on it

visualizer_effects.SwapEffect
   ├─ mode = inClearBeatMode(a) with hysteresis (enter 0.45, exit 0.38)
   ├─ MODE_CLEAR_BEAT: existing cascade unchanged
   ├─ MODE_LOW_CONF (new name for the low-conf path):
   │     trigger requires:
   │       (a) real onset (not synthesised fallback)
   │       (b) prominence gate passes
   │       (c) twin detector main-beat check passes (already exists)
   ├─ Boredom hint: NO LONGER triggers effect swap.
   │     Instead routes to PaletteAutoRotator (new, ~30 LOC).
   └─ Logs every auto-swap with reason via SessionEventLogger.

PaletteAutoRotator (new)
   - if no swap of any kind in last N seconds (default 90s) AND musical activity present (gating_mask>0.15 in last 5s)
   - rotate palette only (not effect)
   - rate-limited: max 1 per 90s
```

## 5. Components

### 5.1 OnsetProminenceGate (new, in `lib/audio/onset_prominence_gate.dart` ~80 LOC)

Reuses the existing `onset` signal from `audio_analyzer.dart`. No multi-band analysis (deferred to v1.1.2).

**State (EMA-based, no buffers — cheap):**
- `baselineEma`: α = 0.02 (~4 s effective window at 60 Hz)
- `peakEma`: tracks rolling top by `max(peakEma * 0.997, onset)` (~8 s decay)
- `lastDensity`: events/s in last 4 s, EMA

**Per-frame:**
```dart
update(onset):
  baselineEma = baselineEma * 0.98 + onset * 0.02
  peakEma = max(peakEma * 0.997, onset)

prominence(onset) =
  (onset - baselineEma) / max(peakEma - baselineEma, EPS)

accept(onset, isReal) =
  isReal &&
  prominence(onset) >= promThresh(density)

promThresh(density) =
  density > 5 ? 3.2 :       // dense: very strict
  density < 0.5 ? 1.8 :     // sparse: lenient
  2.4                        // normal
```

**Inputs from existing pipeline:** `onset` (already at `audio_analyzer.dart:362+`), `gatingMask` (already computed). No new audio features.

### 5.2 SwapEffect changes (`visualizer_effects.dart`)

**Mode selection with hysteresis (new):**
```dart
// instance field
bool _inClearBeatMode = false;

void _updateMode(AnalyzedAudio a) {
  final conf = a.bpmConfidence;
  final locked = a.beatClockState == BeatConfidence.locked ||
                 a.beatClockState == BeatConfidence.drifting;
  if (!_inClearBeatMode && conf >= 0.45 && locked) _inClearBeatMode = true;
  else if (_inClearBeatMode && (conf < 0.38 || !locked)) _inClearBeatMode = false;
}
```

**MODE_CLEAR_BEAT path:** untouched. Existing high/mid-conf cascade applies. Min gap 350 ms (locked) / 600 ms (searching).

**MODE_LOW_CONF path (new gating):**
```dart
final hasReal = a.lastOnsetWasReal;   // NEW field, !fromFallback
final passes = gate.accept(a.onset, hasReal);
if (!passes) return;                  // no swap
// twin detector check + rate limiter unchanged
```

**Removed code paths (specific lines):**
1. **Fallback pulse → swap trigger:** in `visualizer_effects.dart` the branches that consume the synthesised fallback pulse for triggering swap are disabled. Fallback pulse still drives `beatIntensity` animation but `_lastFallbackPulseTriggeredSwap = false` always.
2. **`VisualBoredomDetector` forced effect swap** at `visual_boredom_detector.dart:79` (60 s hard ceiling) and `:161–165` (sustained energy). These branches no longer call `swapEffect`. They instead emit `boredomLevel` (a 0–1 hint), consumed by `PaletteAutoRotator`.
3. **BeatClock predict-only swap in searching state:** currently `searching` state with conf < 0.42 can still leak into low-conf swap path via `isOnBeatPulse`. New gate (5.1) requires a *real* onset, which the predict-only path lacks → naturally suppressed.

**Kept (no change):**
- Absolute 250 ms floor (`visualizer_effects.dart:226`)
- Cadence regulator (cluster smoothing)
- Twin detector main/side check
- Silence gating
- Drop edge (`isDropEdge` still triggers — these are *real* musical events)
- P0 strong-beat bypass (180 ms floor) — still tied to real OSF, not fallback

### 5.3 PaletteAutoRotator (new, ~50 LOC in `visualizer_effects.dart`)

```dart
// Triggers a PALETTE-only swap (not effect) after sustained boredom + activity.
// Goal: avoid "dead" perception in 3 h sessions without violating the
// "no auto effect swap" rule.

if (boredomLevel >= 1.0 &&                       // boredom_detector triggered
    timeSinceLastAnyChange >= 90_000 &&          // 90s default
    recentActivity(gatingMask > 0.15 in last 5s)) {
  rotatePaletteOnly();
  lastPaletteRotateT = now;
}
```

Defaults remote-tunable. Disabled if `par_enabled=false`.

### 5.4 Telemetry extension (`session_event_logger.dart`)

New event types:

```jsonc
{
  "e": "effect_swap_auto",
  "t": 12345,
  "mode": "clear_beat" | "low_conf",
  "reason": "isBeat" | "isOnBeatPulse" | "kick" | "drop" | "strong_p0",
  "bpm_conf": 0.42,
  "bpm_state": "locked",
  "gating": 0.78,
  "energy": 0.55,
  "prom": 2.7,                  // null in clear_beat mode
  "since_last_ms": 612
}

{ "e": "palette_auto_rotate", "t": 12345, "boredom": 1.0, "gating": 0.6 }
```

Rate limit: 1 event / 200 ms in logger to avoid spam.
Existing `effect_change` (user-initiated) stays distinct.

### 5.5 Remote config additions (`dsp_version_config`)

| Param | Default | Range | Meaning |
|---|---|---|---|
| `opg_enabled` | true | bool | Master toggle for OnsetProminenceGate |
| `opg_prom_normal` | 2.4 | 1.5–4.0 | Prominence threshold at normal density |
| `opg_prom_dense` | 3.2 | 2.0–5.0 | Threshold when density > opg_density_high |
| `opg_prom_sparse` | 1.8 | 1.0–3.0 | Threshold when density < opg_density_low |
| `opg_density_high` | 5.0 | 2.0–15.0 | ev/s threshold for dense |
| `opg_density_low` | 0.5 | 0.1–2.0 | ev/s threshold for sparse |
| `mode_enter_conf` | 0.45 | 0.30–0.60 | Conf to enter CLEAR_BEAT |
| `mode_exit_conf` | 0.38 | 0.20–0.50 | Conf to exit CLEAR_BEAT (must be < enter) |
| `par_enabled` | true | bool | Master toggle for PaletteAutoRotator |
| `par_timeout_ms` | 90000 | 30000–300000 | Boredom-to-palette-rotate timeout |
| `disable_fallback_swap` | true | bool | Block fallback pulse from triggering swap |
| `disable_boredom_swap` | true | bool | Block boredom from triggering effect swap |

All disable flags default true (= new behaviour), but can be flipped per device for A/B in case telemetry shows regression.

## 6. Data flow

```
Frame (60 Hz):
  audio → AutoGain → noiseGate
       → BeatDetector → isBeat, bpmConfidence, beatClockState
       → onset_prominence_gate.update(onset)
       → AnalyzedAudio { ..., onset, lastOnsetWasReal, prominence, gateAccepts }

SwapEffect.tick(a):
  _updateMode(a)                       // hysteretic mode switch
  if shouldHold(a): return             // silence/warmup
  trigger = _inClearBeatMode
            ? clearBeatTrigger(a)      // unchanged
            : (a.gateAccepts && a.lastOnsetWasReal)
  if !trigger: return
  if (now - lastSwap < currentMinGap()): return
  doSwap(a)
  logger.logEffectSwapAuto(mode, reason, a)

PaletteAutoRotator.tick(a, boredomLevel):
  if (boredomLevel >= 1.0 &&
      now - lastAnyChange >= par_timeout_ms &&
      hadRecentActivity(a)):
    rotatePaletteOnly()
    logger.logPaletteAutoRotate(boredomLevel, a.gatingMask)
```

## 7. Edge cases

| Case | Behaviour |
|---|---|
| Silence (no audio) | gatingMask < 0.15 → no onset accepted → no swap, no palette rotate (activity check fails) |
| Loud noise (crowd cheer) | Onset baseline rises with sustained energy → prominence ratio drops → no swaps |
| Sudden tempo change | bpmConfidence drops below 0.38 → mode exits CLEAR_BEAT → low-conf path active. Prominence gate ensures only strong onsets trigger swap |
| Vocals only / a capella | Phrase peaks present in `onset` signal → prominence > threshold → swap on phrase boundaries |
| Very fast EDM (180 BPM) | conf high → CLEAR_BEAT mode → existing countdown-N skipping at >130 BPM unchanged |
| Breakdown section | Energy drops; onset rises don't exceed prominence threshold → no swaps. Color holds. **The primary fix.** |
| Long quiet venue (no music for 5 min) | activity check fails → palette rotator dormant. Visual frozen. |
| Long monotonic music (3 min same color) | boredom triggers → palette rotator kicks in → palette change (not effect). User-perceptible but soft. |
| Mode oscillation around conf 0.42 | Hysteresis (0.45 enter / 0.38 exit) prevents flapping |
| User manually changes effect | `effect_change` (existing) logged. Distinct from `effect_swap_auto` |

## 8. Rollout & validation

**v1.1.1 ship:**
1. All `disable_*` flags = true in `dsp_version_config` — new behaviour active for all users.
2. `opg_prom_normal = 2.4` — moderate gate, tunable down if too strict.
3. Telemetry collects `effect_swap_auto` and `palette_auto_rotate` from day 1.

**Validation metrics (1 week post-deploy):**
- **Primary:** swap rate / minute in low_conf mode. Target: median ≤ 30/min (vs. current unknown but suspected > 60/min on slow tracks).
- **Secondary:** ratio `effect_swap_auto` events with `prom ≥ 2.0` (should be ~100 % after fix).
- **Regression:** swap rate in clear_beat mode must remain within ±15 % of v1.1.0 baseline.
- **UX:** session length distribution unchanged (no drop = users not perceiving "dead").
- **Subjective:** beta testers' open feedback on 3 reference tracks (EDM kick, piano ballad, deep house with break).

**v1.1.2 trigger criteria for Path C upgrade:**
- If low_conf swap rate is still > 60/min on slow tracks AND `prom_normal` already at 3.5 → build dedicated MusicalEventDetector with multi-band analysis.

## 9. Testing

**Unit tests:**
- `test/audio/onset_prominence_gate_test.dart`:
  - constant signal → no events accepted
  - single spike above baseline → accepted
  - 10-Hz onset train → density scaler raises threshold → most rejected
  - sparse 0.3-Hz train → density scaler lowers threshold → all accepted

**Integration tests:**
- `test/features/visualizer/swap_effect_mode_test.dart`:
  - conf ramp 0.0 → 0.8 → 0.0: mode enters at 0.45, exits at 0.38; no flapping at 0.40–0.44
  - fallback pulse stream (no real onsets): zero swaps
  - boredom timer fires: zero effect swaps; palette rotates after 90 s if activity present
  - 60 s silence: zero swaps, zero palette rotates

**Manual venue tests** with three reference tracks (EDM, piano ballad, deep house break).

## 10. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Prominence gate too strict → swaps disappear on melodic music | `opg_prom_normal` remote-tunable; if Phase B shows < 5/min on melodic, lower to 2.0 |
| Mode hysteresis still flaps under noisy conditions | Add minimum dwell time (5 s) per mode if telemetry shows > 10 flips/min |
| Removing boredom forced swap makes 3-h sessions feel dead | PaletteAutoRotator addresses this; can also re-enable boredom forcing per device via `disable_boredom_swap=false` for A/B |
| Removing fallback-as-swap breaks something subtle | All `disable_*` flags revert via remote config in < 1 min |
| New gate breaks clear-beat case | Mode hysteresis means CLEAR_BEAT path is unchanged when active; gate is irrelevant there |

## 11. Files touched

**New:**
- `lib/audio/onset_prominence_gate.dart` (~80 LOC)
- `test/audio/onset_prominence_gate_test.dart`
- `test/features/visualizer/swap_effect_mode_test.dart`
- `supabase/effect_swap_discipline_migration.sql` (adds `opg_*`, `par_*`, `mode_*`, `disable_*` columns)

**Modified:**
- `lib/audio/audio_analyzer.dart` — instantiate `OnsetProminenceGate`; expose `lastOnsetWasReal`, `prominence`, `gateAccepts` on `AnalyzedAudio`. Tag fallback pulse so it doesn't drive swap.
- `lib/features/visualizer/visualizer_effects.dart` — add hysteretic mode switch, low-conf gate consumption, PaletteAutoRotator, removed boredom forced-swap branches.
- `lib/audio/visual_boredom_detector.dart` — keep emitting `boredomLevel`; remove `swapEffect()` calls.
- `lib/core/session_event_logger.dart` — add `logEffectSwapAuto`, `logPaletteAutoRotate`.
- `lib/core/supabase_service.dart` — fetch/write new config fields.

**Estimated diff:** +200 / −60 LOC. (Down from +400/−80 in original Path C draft.)

## 12. Open questions

None blocking. Decided during implementation:
- Exact telemetry sampling rate inside `effect_swap_auto` event (1 per 200 ms vs all)
- Whether PaletteAutoRotator uses next-palette in list or random pick (default: next)
