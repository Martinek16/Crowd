# Issue 82 — MS-07: Shared `MusicalConductor`, Multi-Effect Alignment (`Pulse`, `Flow`, `Flash`) & Torch Sync

- **Branch:** `feat/ms-07-musical-conductor-and-effects`
- **Spec:** [`docs/design-blueprint/stage-3/ms-07-musical-conductor-and-effects.md`](../docs/design-blueprint/stage-3/ms-07-musical-conductor-and-effects.md)
- **Stage 3 Sequence:** `MS-06` (`dd87964`, merged) -> `MS-08` (`dcd1780`, merged) -> **`MS-07` (active)**

## 1. Scope & Architecture
1. **Pure-Dart `MusicalConductor` (`lib/audio/musical_conductor.dart`):**
   - Dark-launched behind `mc_enabled` (`false` by default).
   - Unifies adaptive `NoiseFloorGate` silence gating, `PulseState` (`NO PULSE` composure), beat/downbeat/drop edges, `barPhase`, and `brt_env` smoothness into an immutable `MusicalFrame` snapshot consumed by `PulseEffectV2`, `BarsEffect`, and `FlashEffect`.
   - `SwapEffect` (`Basic`) preserves its eval-verified hard-cut core (SPEC R4) with zero regression.
2. **`PulseEffectV2` ("Club Ripple"):**
   - Advances `_PulseWave.ageMs` monotonically via `deltaTimeMs` instead of `DateTime.now()`, eliminating the `se_audio_clock=1` clock-domain mismatch.
   - In `NO PULSE`, emits at most one slow, dim ambient breathing ring every `4..6 s` (`pe_ambient_ring_ms`, default `4800 ms`) with zero speech/noise spawns.
3. **`BarsEffect` (`Flow` — "Ambient Tide"):**
   - Visually aligns with MS-05 previews: deep `c1/c2`-tinted base (`#0E0D0C` blend, not pure black), 4 evenly spaced `A/B/A/B` balanced ribbons (`1:1`), and palette-hued glow instead of harsh white beat flashes.
   - Preserves remote `fe_speed` across `reset()`.
   - In `NO PULSE`, glides softly on a slow 12 s tide.
4. **`FlashEffect` ("Crowd Strobe") & `syncTick` Byte 75 Extension:**
   - Dark flag `fe_no_pulse_off` (`false` by default): turns rear torch cleanly OFF during `NO PULSE` / speech / searching passages instead of blinking every 1500 ms.
   - Dark flag `fe_torch_sync` (`false` by default): host encodes `syncTick` byte 75 bit 0 (`showingA`, unchanged for legacy clients), bit 1 (`torchOn`), and bit 2 (`torchStateValid`), and clients mirror bit 1 through `FlashEffect.applyExternalTorchState` (clamped locally `>= 334 ms` by MS-08 `VisualSafetySeam`).
5. **Dead Code Removal:** Removes unreachable `_BeatFlashPainter` and `_beatFlashIntensity` from `visualizer_screen.dart` while keeping `_adaptiveThresh.recordBeat(...)` intact.

## 2. Dark-Launch Flags & A/B Expectations
- `mc_enabled=1`: `Pulse`/`Flow`/`Flash` suppress false speech/noise triggers (`isSilent` adaptive gate, zero vocal drops) and follow `brt_env`.
- `fe_no_pulse_off=1`: eliminates unintended torch blinking during breakdowns/vocals (`Flash`).
- `fe_torch_sync=1`: aligns host and client rear torch LEDs in Group `Flash` mode while preserving MS-08 `>= 334 ms` hardware protection.
