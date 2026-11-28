# Stage 3 Mini-Spec Package — Music, Shared Effects Engine & WCAG Safety

> **Status:** `APPROVED (2026-11-28) — Sequence MS-06 -> MS-08 -> MS-07`  
> **Gate Governance:** Follows [06-approved-decisions-and-gates.md](file:///c:/Crowd/crowd/docs/design-blueprint/06-approved-decisions-and-gates.md) (`Specify -> Architecture & iOS Check -> Implement -> Verify -> Pass/Fail Gate`).

---

## 1. Stage 3 Scope Overview

Stage 3 elevates all 4 effects (`Basic`, `Pulse`, `Flow`, `Flash`) onto one musical & safety backbone without changing `Basic`'s proven hard-cut character:

| Mini-Spec | Goal | Primary Targets | Recommended Order |
|---|---|---|---|
| [**MS-06**](file:///c:/Crowd/crowd/docs/design-blueprint/stage-3/ms-06-real-corpus-and-eval-health.md) | Restore real-music WAVs in `corpus/real_*`, validate `se_audio_clock=1` & `show_fresh_analyzer=1`, close `calm` & `startup` eval gate failures | `corpus/real_*`, `tools/eval/`, `lib/audio/`, `visualizer_screen.dart` | **1st** (gives honest real-music measurement before effect refactors) |
| [**MS-08**](file:///c:/Crowd/crowd/docs/design-blueprint/stage-3/ms-08-local-wcag-safety-seam.md) | Make WCAG safety (`<= 3 Hz`, area/luminance bounds, saturated-red clamp, `>= 334 ms` torch floor) locally un-bypassable across all 4 effects | `lib/features/visualizer/flash_limiter.dart`, new `visual_safety_seam.dart`, effect painters | **2nd** (locks safety floor before upgrading `Pulse`/`Flow`/`Flash`) |
| [**MS-07**](file:///c:/Crowd/crowd/docs/design-blueprint/stage-3/ms-07-musical-conductor-and-effects.md) | Extract shared `MusicalConductor`; fix `Pulse` clock/`NO PULSE`, `Flow` 1:1 tinted tide/`reset()`, `Flash` `NO PULSE` OFF + `syncTick` byte 75 torch bit; delete dead `_BeatFlashPainter` | `lib/audio/musical_conductor.dart`, `visualizer_effects.dart`, `visualizer_screen.dart` | **3rd** (wires unified musical brain onto MS-06 + MS-08 foundation) |

---

## 2. Decisions Needed From Founder Before Starting Stage 3 Execution

Please confirm or adjust these 3 concrete choices before implementation starts:

1. **Sequence (`MS-06 -> MS-08 -> MS-07`):**
   - *Recommendation:* Run **MS-06** (real corpus + eval health baseline) first so `make eval` measures real songs honestly, **MS-08** second so every effect refactor automatically lands behind an un-bypassable WCAG safety seam, and **MS-07** third.
2. **Screen brightness behavior during `Flash` (`docs/design-blueprint/03-visual-effects-blueprint.md:60` vs `visualizer_effects.dart:4805`):**
   - `FlashEffect` currently forces the screen brightness to `0.0` (completely dark front screen while rear LED blinks). The blueprint suggests an ultra-dim (`<= 5%` warm indicator) front hint vs keeping the phone screen dark (`0.0`). Which do you prefer? *(Current recommendation: keep front screen minimal/nearly black `<= 5%` warm active indicator OR keep `0.0` black on screen with clear exit control — confirm your preference.)*
3. **Owner-only `docs/SPEC.md` R4 note:**
   - Remember Rule 6: only you edit `docs/SPEC.md`. Once `MS-07` lands, R4 (*two hard colors only, zero blends*) stays strictly scoped to **`Basic` (`SwapEffect`)**, per your approved Decision D4 — at your option, we can note any proposed phrasing for `SPEC.md` for you to approve cleanly.

---

## 3. Strictly Preserved Guarantees While Reviewing

- `main` (`0f32d28`) currently contains **only Stage 1 & Stage 2** work and was untouched while drafting these Stage 3 specs, so you can safely build and field-test your Stage 2 APK at any time.
