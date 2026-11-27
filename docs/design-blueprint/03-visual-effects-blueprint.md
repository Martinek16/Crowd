# 03 — Visual Effects, Palettes & Musicality Blueprint

## 1. Current Visual Effects & Previews Audit (Facts)

Enum `EffectStyle` (`lib/common/models.dart:3`) exposes 4 effects, **but they do not run on the same musical engine** (`lib/features/visualizer/visualizer_effects.dart` — 5,003 lines; `lib/styles/` is empty):

| Effect | Runtime Class & Size | Live Visual Behavior | Musicality & NO PULSE | Group Sync & Safety | Setup Preview vs. Runtime Match |
|---|---|---|---|---|---|
| **Basic** | `SwapEffect` (`3,630 L`) | Solid full-screen hard cuts `A ↔ B`. Smooth `brt_env` panel brightness. VSM pulse invisible (`se_pulse_gain=0`). | Full modern pipeline (`BarCadence`, `HeardGate`, `PulseState`, `SectionLevel`, `TexturalNovelty`, `NoiseFloorGate`). *Note:* `1.7.3.json` sets `calm_enabled=0` & `bl_prefer_stride_2=1`. | Full host `GridDescriptor` + `byte 75` parity + 30 s coasting. Has `334 ms` floor + `FlashLimiter` (**disabled live via `fl_enabled=0`**). | **BAD MISMATCH:** Frozen at `t=0.0`, drawing a flat single color `c1` (`c2` invisible!). |
| **Pulse** | `PulseEffectV2` (`338 L`) | Color `A` sub-bass-breathing base + 1–3 radial gradient rings in `B` + center bloom. | Old `BeatAnticipator` + `beatTrigger` + **hard `rms < 0.005` gate** (freezes in quiet rooms). **No `NO PULSE` calm mode**, **no watchdog**, **no `brt_env`** (stuck on flat 4 s LPF). | **No state sync** (independent local ring spawns). **Zero `FlashLimiter`** (`VSM` 220 ms hold allows >3 Hz blooms). **BUG:** `se_audio_clock=1` breaks `paint()` (`DateTime.now()` vs `raw.timestamp`). | **Accurate shader**, though preview always shows max 3 rings + full bloom. |
| **Flow** | `BarsEffect` (`293 L`) | Header promises *"one solid bar-tide color with NO beat changes"*, **but code paints black base + 3 scrolling horizontal `A/B/A` (2:1!) ribbons** tilted by accelerometer + white beat flash. | Bar-locked phase + `isBeat` white surges. Hard `rms < 0.005` free-runs 12 s cycle in silence. No `brt_env`. **BUG:** `reset()` wipes remote `fe_speed`. | Beat/bar phase synced; tilt is local; lags without `BeatAnticipator`. **Zero `FlashLimiter`.** Dark matte palettes look dim over black. | **Good visual match**, though preview ignores `canvasColor` & omits motion tilt. |
| **Flash** | `FlashEffect` (`219 L`) | Rear camera LED toggles ON/OFF every 2 beats (`>=700 ms` gap). **Forces screen brightness to `0.0`**, ignoring palette. | `BeatAnticipator` + `beatTrigger`. In untrusted/NO PULSE (vocals/speech), **blinks blindly every `1500 ms` forever**. Silence `1.5 s` turns OFF. | **BROKEN GROUP SYNC:** No torch bit in `syncTick`—phones blink out of phase / inverted! **UX TRAP:** If `torchAllowed=false` or no flash hardware, screen still goes black. | Preview (phone corner LED) clear, but hides black-screen & disabled-torch trap. |

*(Additional dead visual assets found: `_BeatFlashPainter` in `visualizer_screen.dart` is 100% unreachable; `CrowdScenePainter` and `AudienceScenePainter` in `setup_cards.dart` are 322 lines of dead code; `HomeEffectCarousel` silently picks `EffectStyle.flow` on any photo tap.)*

---

## 2. Target Architecture: One `MusicalConductor` Driving All 4 Effects

The root design flaw of Crowd's visuals today is that **90% of DSP intelligence is locked inside `SwapEffect`**. Switching from `Basic` to `Pulse`, `Flow`, or `Flash` drops the user into a 2025-era pipeline with fixed `0.005` RMS thresholds, zero `NO PULSE` composure, no `brt_env`, and no `FlashLimiter`.

**Target Solution (Incremental Refactor, Not a Rewrite):** Extract musical decision-making out of `SwapEffect` into one shared `MusicalConductor`, while keeping each effect renderer small, pure, and distinctive:

```mermaid
flowchart LR
    AA["AudioAnalyzer\n(Tempo, Beat, Bands, RMS)"] --> MC["Shared MusicalConductor\n• NoiseFloorGate (adaptive)\n• PulseState (PULSE vs NO PULSE)\n• Coupled Beat/Bar Grid\n• EnergyEnvelope (brt_env)\n• DropDetector & Group Parity"]
    MC --> E1["Basic\n(Hard A/B Cut)"]
    MC --> E2["Pulse\n(Concentric Ripples)"]
    MC --> E3["Flow\n(Balanced A/B Tide)"]
    MC --> E4["Flash\n(Rear Torch Strobe)"]
    E1 & E2 & E3 --> SEAM["Mandatory Local Safety Seam\n• ColorSafety.toSafeGamut\n• Un-bypassable WCAG FlashLimiter <= 3 Hz"]
```

---

## 3. Blueprint Specification for the 4 Flagship Effects

We want **four iconic, unmistakable effects**—each with a clear venue purpose, distinct character, predictable NO PULSE behavior, tight group sync, and honest Setup preview:

### 3.1 `Basic` — "Stadium Cut" (Clean, Bold, Long-Range)
- **Visual Character:** Full-screen matte color cuts (`A ↔ B`) readable across an entire venue. Zero muddying blends, zero accidental white flashes.
- **Musicality:** Main beats in `CONFIDENT PULSE` (stride `1` / `2` / `4` driven by true onset density, never stride `3`); smooth `brt_env` brightness envelope following energy & beat presence; in `NO PULSE`, dims smoothly and holds steady or steps gently ≥4 beats on grid (zero forced `wd`/`wk`/`tx` jumps).
- **Group Sync:** Host `GridDescriptor` + deterministic parity (`byte 75`).
- **Setup Preview Fix:** Replace the frozen `t=0` flat rectangle with a crisp **diagonal A | B split** (or subtle alternating preview when selected) so users immediately see both colors.

### 3.2 `Pulse` — "Club Ripple" (Energetic, Tactile, Intimate)
- **Visual Character:** Deep `A`-tinted base emitting luminous concentric `B` rings from screen center; downbeats bloom warmly.
- **Musicality Fixes:**
  - Read `MusicalConductor`'s adaptive `NoiseFloorGate` & `PulseState` (eliminating fixed `rms < 0.005` freezes in quiet rooms and vocal jitter).
  - In `NO PULSE`, transition to a **single slow, dim ambient breathing ring** rather than freezing dead or firing on vocals.
  - Fix `se_audio_clock` timestamp mismatch (`_spawnWave` and `paint()` must share the exact same clock domain!).
  - Wire into `brt_env` panel brightness + local `FlashLimiter`.
- **Group Sync:** Sync beat/downbeat pulse trigger phase from `syncTick` so connected phones ripple together.

### 3.3 `Flow` — "Ambient Tide" (Hypnotic, Smooth, Continuous)
- **Visual Character:** Resolve the `BarsEffect` identity crisis cleanly: **balanced 1:1 `A ↔ B` bar-synchronized luminous waves** (fixing the 2:1 `A/B/A` bias) over a **tinted deep `A/B` blend base** rather than pure `#000000`, so matte palettes remain vibrant in dark venues. Remove harsh white beat flashes—let bar phase glide smoothly with subtle bass expansion and optional gentle accelerometer tilt.
- **Musicality Fixes:** Fix `reset()` so it preserves remote config (`fe_speed`); obey `PulseState` (`NO PULSE` = smooth slow 10–12 s tide); wire `brt_env` and `FlashLimiter`.

### 3.4 `Flash` — "Crowd Strobe" (High-Impact Rear Camera LED)
- **Visual Character:** Synchronized physical rear flashlight pulses on strong beats/drops, keeping the screen ultra-dim (`<= 5%` warm indicator rather than distracting front glow).
- **Musicality & Group Sync Fixes:**
  - **Add explicit torch state bit to `syncTick` (`flags` or `swapState` bit 1)** so group phones never invert ON/OFF relative to the host.
  - **Eliminate blind `1500 ms` keep-alive blinking in `NO PULSE` / speech / ballads:** if no rhythmic pulse is heard, the rear torch stays cleanly **OFF** (only pulsing on genuine detected beats/drops).
  - **Capability Guard:** Expose `hasTorch` + `torchAllowed` in Setup; disable or clearly warn if flashlight is turned off in Settings or absent on hardware (never leave the user with a dark screen + dark torch).

---

## 4. Palette System & WCAG Safety Rules

1. **Keep the 7 Signature Matte Palettes + Custom** (`Fire & Ice`, `Barça`, `Electric`, `Berry`, `Coral`, `Lagoon`, `Mono`, `Custom`)—they are distinctive and avoid generic neon-purple slop.
2. **Eliminate the Phantom `customColor3 = #FFFFFF` Leak (`setup_screen.dart:714`, `models.dart:239`):** Default `customColor3` to `null` (2-color custom palette only). This immediately fixes Custom palettes turning the Home hero white and skewing auto-brightness calculations.
3. **Consistent Custom Swatch & Value Hint:** Keep Setup swatch display order aligned with saved `[color1, color2]` (especially for `Pulse`, where `A` = background and `B` = ring), apply `ColorSafety.toSafeGamut` to the gradient bar preview as well as swatches, and add a subtle vertical brightness indicator on `_HueBar`.
4. **Lock WCAG Safety Locally:** Enforce `FlashLimiter` (`<= 3 flashes/s` and `isSaturatedRed` check) locally across **all** screen effects regardless of `fl_enabled` remote config.
5. **Recommended `docs/SPEC.md` Alignment (for Owner Review):** Keep R1, R2, R5, R6, R7 universal across all 4 effects; explicitly scope **R4 ("no blends, two hard colors")** to `Basic` (`SwapEffect`) while documenting R3/R4 smoothness & luminance bounds for `Pulse`, `Flow`, and `Flash`.
