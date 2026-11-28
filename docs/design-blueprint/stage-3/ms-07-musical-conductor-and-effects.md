# MS-07 — Shared `MusicalConductor`, Multi-Effect Alignment (`Pulse`, `Flow`, `Flash`) & Torch Sync

> **Status:** `APPROVED (2026-11-28) — Queued After MS-06 and MS-08`  
> **Stage & Domain:** Stage 3 (Music & Visual Effects Quality) · Visual Experience & Group Sync

---

## 1. Current State & Exact Code Locations (Facts)

1. **`SwapEffect` (`Basic`) hoards 90% of DSP intelligence (`lib/features/visualizer/visualizer_effects.dart:466-4112`):**
   - Only `SwapEffect` uses `NoiseFloorGate`, `PulseState`, `brt_env`, `BarCadence`, and `drawGate`.
   - Switching to `Pulse`, `Flow`, or `Flash` drops back to fixed `rms < 0.005` silence gates and `BeatAnticipator` without shared `NO PULSE` composure or `brt_env`.
2. **`PulseEffectV2` (`visualizer_effects.dart:4134-4450`) bugs:**
   - Hardcoded `if (a.raw.rms < 0.005) return;` (`:4245`) causes freezes in quiet rooms and false reactions to speech/vocals (no `NO PULSE` calm state).
   - **Audio-clock mismatch bug (`se_audio_clock=1`):** `_spawnWave` stores `wave.startMs = nowMs` (`:4226`, which becomes the audio frame timestamp under `se_audio_clock=1`), whereas `paint()` computes `final nowMs = DateTime.now().millisecondsSinceEpoch;` (`:4350`), making `nowMs - wave.startMs` wrong whenever audio timestamps differ from wall clock.
   - No `brt_env` integration and no `NO PULSE` dim ambient ring mode.
   - Group clients do not share ring/downbeat phase explicitly via `syncTick` when playing `Pulse`.
3. **`BarsEffect` / `Flow` (`visualizer_effects.dart:4479-4771`) bugs:**
   - Hardcoded `rms < 0.005` (`:4594`) free-runs in silence.
   - Paints solid `#000000` canvas (`:4526, :4684`) with **3 ribbons (`i = 0..2`, 2:1 `A/B/A` bias)** (`:4703-4714`) and harsh white beat/drop overlays (`Colors.white` lerp at `:4680, :4717`), conflicting with the balanced 1:1 tinted-base look locked in MS-05 previews.
   - **`reset()` bug (`:4764`):** resets `_speed = 1.0`, silently wiping remote `fe_speed` on session reset!
4. **`FlashEffect` (`visualizer_effects.dart:4785-5003`) & `syncTick` (`visualizer_screen.dart:4186`) bugs:**
   - Hardcoded `rms < 0.005` (`:4876`).
   - In untrusted / `NO PULSE` sections (speech, ballads, ambient intros), `_keepAliveToggle(nowMs)` (`:4860-4922`) blinks the rear camera LED **blindly every `1500 ms` forever**.
   - **Broken group sync (`visualizer_screen.dart:4186, 4288`):** `syncTick` byte `75` carries only `bit 0 = SwapEffect.isShowingA` (`eff is SwapEffect ? eff.isShowingA : true`). Guests running `Flash` run their own local trigger and can blink out of phase or inverted relative to the host.
   - Still sets screen brightness to `0.0` (vs optional ultra-dim `<= 5%` warm hardware-active cue — see open decision in `00-stage-3-package.md`).
5. **Dead visual paths in `visualizer_screen.dart`:**
   - `_BeatFlashPainter` (`:5592`) and `_beatFlashIntensity` (`:3460-3500`) explicitly skip `basic`, `flow`, `pulse`, and `flash` (`!= EffectStyle.*`), leaving dead overlay code in the render path.

---

## 2. Desired Final Behavior & Shared Architecture

1. **Extract Pure-Dart `MusicalConductor` (`lib/audio/musical_conductor.dart`):**
   - Deterministic class (no Flutter imports, injected `nowMs`, `applyRemoteConfig(cfg)`, clamped params, `reset()`, dark-launched via `mc_enabled` flag, default OFF initially then staged ON once verified).
   - Consumes `AnalyzedAudio` + `VisualizerSettings` once per frame in `_onAnalyzedData` and outputs an immutable `MusicalFrame` snapshot consumed by **`Pulse`**, **`Flow`**, and **`Flash`** (while **`Basic`** preserves its battle-tested, eval-scored `SwapEffect` core unchanged — optionally sharing identical `NoiseFloorGate`, `PulseState`, and `brt_env` states cleanly):
     - `isSilent` (adaptive `NoiseFloorGate` instead of fixed `0.005`),
     - `isConfidentPulse` (`CONFIDENT PULSE` vs `NO PULSE`),
     - `beatEdge` / `downbeatEdge` / `dropEdge` (strictly `false` in `NO PULSE` and silence, never caused by isolated vocal/speech transients),
     - `bpm`, `barPhase` (`0..1`), `energy`, `subBass`, `spectralCentroid`, `brightnessEnv` (`brt_env` smooth envelope).
2. **`Basic` (`SwapEffect`) — Unchanged Visual Personality (D4):**
   - Strictly obeys `docs/SPEC.md` R4 (pure full-screen hard cuts `A <-> B`, zero blends, zero white beat flashes, smooth `brt_env`). Zero regression to `make eval`.
3. **`Pulse` (`PulseEffectV2`) — "Club Ripple":**
   - Unify clock domain cleanly: `paint()` advances wave lifetimes using monotonic `deltaTimeMs` accumulator (`wave.ageMs += dtMs`) rather than mixing `DateTime.now()` against `wave.startMs`, eliminating the `se_audio_clock=1` bug completely.
   - Read adaptive silence & `NO PULSE` from `MusicalConductor`: in `NO PULSE`, emit **one slow, dim ambient breathing ring** (`<= 1` gentle cycle per 4–6 s, zero vocal-triggered spawns) rather than freezing dead or firing on speech.
   - Respect `brt_env` panel envelope and route center bloom + ring brightness through `MS-08` `VisualSafetySeam`.
4. **`Flow` (`BarsEffect`) — "Ambient Tide":**
   - Visually match MS-05's preview: replace solid `#000000` canvas with a **tinted deep `c1/c2` base** + **4 evenly spaced alternating ribbons (`A/B/A/B`, 1:1 color balance)**; remove harsh white beat flashes so only gentle palette-hued energy swells remain.
   - Preserve `_speed` (`fe_speed`) across `reset()` (only reset dynamic phase/envelopes, never remote config fields!).
   - In `NO PULSE`, glide calmly on a slow 10–12 s tide synced to `brt_env`.
5. **`Flash` (`FlashEffect`) — "Crowd Strobe":**
   - Behind dark flag `fe_no_pulse_off`: in `NO PULSE` / vocals / speech / silence, keep rear camera torch **cleanly OFF** (remove blind `1500 ms` keep-alive blinking; never freeze screen UI overlay if used, while torch itself stays off until rhythm returns).
   - **Backward-compatible Group Sync (`fe_torch_sync`, `syncTick` byte 75):**
     - Host writes byte `75`:
       - `bit 0 (0x01)`: `SwapEffect.isShowingA` (existing behavior untouched!)
       - `bit 1 (0x02)`: `FlashEffect.active` (`1` = ON, `0` = OFF)
       - `bit 2 (0x04)`: `torchStateValid` (`1` when host is running `EffectStyle.flash`)
     - Payload length stays `100` bytes; legacy builds that only check `(payload[swapIdx] & 0x01) != 0` read `bit 0` untouched!
     - Clients on builds with `fe_torch_sync` follow bit 1 deterministically whenever `bit 2 == 1` (guarded locally by `MS-08`'s hardware `>= 334 ms` toggle floor and `torchAllowedProvider`).
6. **Dead Code Removal:**
   - Remove unreachable `_BeatFlashPainter` (`visualizer_screen.dart:5592`) and dead `_beatFlashIntensity` branches (`:3460-3500`).

---

## 3. Rules We Must Not Violate (Invariants)

- `docs/SPEC.md` R4 applies **strictly to `Basic`** (`SwapEffect`) — never force `Pulse` or `Flow` into flat hard cuts, and never introduce blends/white flashes into `Basic`.
- **Never-freeze mandate:** in `NO PULSE`, `Basic` maintains smooth brightness/on-grid slow swaps, `Pulse` breathes softly with a slow dim ambient ring, `Flow` glides on a slow tide, and `Flash` intentionally keeps the hardware torch OFF (no blind strobing).
- Group wire compatibility: `syncTick` payload stays `100` bytes with existing byte offsets untouched; bit 1 & bit 2 in byte `75` must not break pre-MS-07 builds.
- New runtime behaviors dark-launched (`mc_enabled`, `fe_no_pulse_off`, `fe_torch_sync`) with safe clamped `applyRemoteConfig` and deterministic `reset()`.
- Preserve `VisualizerSettings` & `ColorPalette` invariants from MS-05 (`customColor3 == null` default).

---

## 4. Android & iOS Impact (D2 Check)

- **100% Pure Dart & Platform-Agnostic Wire Bits:**
  - `MusicalConductor`, `PulseEffectV2`, `BarsEffect`, `FlashEffect`, and `syncTick` byte `75` bit extensions run identically on Android and iOS.
  - Physical torch output continues routing through `TorchService.setTorch(...)` (`MainActivity.kt` on Android, `AppDelegate.swift` on iOS).
  - Eliminating `se_audio_clock` timestamp mixing in `PulseEffectV2` benefits Android immediately and ensures iOS `AudioReactivePlugin.swift` parity stays clean.

---

## 5. Acceptance Criteria & Testing Method

- **Exit Criteria (PASS requires ALL):**
  1. Pure-Dart unit tests (`test/audio/musical_conductor_test.dart`, `test/features/visualizer/effects_stage3_test.dart`):
     - `PulseEffectV2` wave lifetime works identically under `se_audio_clock=1` (even when audio timestamps are offset hours/years from `DateTime.now()`).
     - `PulseEffectV2` and `BarsEffect` respond smoothly to `NO PULSE` (dim breathing ring / slow tide, never frozen, zero vocal/noise triggers at `rms = 0.008` in loud ambient noise).
     - `BarsEffect` (`Flow`) paints balanced 4-ribbon `A/B/A/B` over tinted base (zero white flashes) and preserves `fe_speed` after `reset()`.
     - `FlashEffect` keeps torch **OFF** across `NO PULSE` / speech tracks when `fe_no_pulse_off=1`.
     - Host `syncTick` encodes/decodes byte `75` bits `0..2` cleanly; host & client `FlashEffect` never invert phase; legacy clients reading bit `0` behave bit-identically.
  2. `make eval` & `make eval-compare` on `Basic` match or exceed `main` (`0` regression > 2 pts, `deterministic: true`).
  3. Dead `_BeatFlashPainter` removed (`0` references).
  4. `python .claude/hooks/verify.py` passes cleanly (`exit 0`, `flutter analyze`: `No issues found!`).
- **Physical Device Verification (Founder APK Check after merge):** 2-phone acoustic + visual test watching `Flash` host↔client LED pulses toggle together on-beat and go dark cleanly on pauses/speech.

---

## 6. Explicitly Out of Scope

- Replacing Kotlin/Swift native FFT/OSF implementations (`AudioReactivePlugin.*`).
- Adding new effects beyond `Basic`, `Pulse`, `Flow`, `Flash`.
- Adding user-facing DSP tuning sliders (Crowd stays auto-utility).
