# Issue 80 — MS-06: Real Music Corpus Restoration, 78-Track Measurement & Field Gating

- **Branch:** `feat/ms-06-real-corpus-and-eval-health`
- **Spec:** `docs/design-blueprint/stage-3/ms-06-real-corpus-and-eval-health.md`
- **Sequence Approved:** `MS-06 -> MS-08 -> MS-07` (`Flash` screen blackout `0.0` preserved in Stage 3; zero live `dsp_config` writes without Founder approval).

## 1. Real Music Corpus Restoration (`13 / 13` Ready)

Added [`tools/corpus/restore_real_audio.py`](../tools/corpus/restore_real_audio.py) to restore all gitignored `corpus/real_*/audio.wav` files locally (`48000 Hz`, mono, `PCM_16`, exact documented `NOTES.md` windows & peak normalization using CC/royalty-free URLs + source `Referer` headers) and sync only `reference.json["audio_sha256"]` while preserving `beat_this` beats, downbeats, segments, and `overrides.json`.

- **Result:** **`13 / 13` real tracks ready, `errors = []`**, onset-to-beat alignment ratio **`1.19× – 5.59×`**.
- **Zero binaries committed:** `audio.wav` and `source.*` remain gitignored locally.

## 2. Measured Eval Results (`78` Tracks: `13 Real + 65 Synth`) vs. Phone Field Traces

Baseline config: `tools/eval/config/1.7.3.json` (`merged`: `calm_enabled=0.0`, `fast_start=1`, `fl_enabled=0`, `bl_prefer_stride_2=1.0`, `se_audio_clock=null`, `show_fresh_analyzer=null`).

### A. Offline Corpus (`eval.py`)

| Arm | Total | Real (13) | Synth (65) | Errors | Deterministic | Calm Fails | Startup Fails | Passing Tracks |
|---|---|---|---|---|---|---|---|---|
| **BASE** (`1.7.3.json`) | **64.77** | 52.65 | 67.19 | 0 | `True` | 50 | 45 | 13 / 78 |
| **CALM_1** (`calm_enabled=1`) | **75.89** (+11.12) | 67.29 | 77.61 | 0 | `True` | 23 | 43 | 24 / 78 |
| **DH_1** (`bl_dh_rate=1`) | **65.84** (+1.07) | 54.43 | 68.12 | 0 | `True` | 49 | 45 | 13 / 78 |

- **Top `calm` violations (`BASE` -> `CALM_1` / `DH_1`):**
  - `BASE`: `under_4_beats:bl` (1736), `forced:wd` (30), `under_4_beats:blh` (16), `off_grid:blh` (12), `forced:fs` (3), `forced:wk` (1).
  - `CALM_1`: `under_4_beats:bl` drops to 227, `forced:wd` to 10 (`bl_prefer_stride_2` + `fastRefractoryMs`/4-beat grid check still fires <4-beat swaps during initial calm transitions and watchdog).
  - `DH_1`: drops `under_4_beats:bl` to 872 without freezing, because `DensityHeard` slows rate dynamically cleanly to stride 4/half.
- **`startup.py --offline` diagnosis on `BASE` (`97` pulse segments):**
  - `stable <= 5s`: **33 / 97 (34%)**, median `5.979 s`, `never: 11`.
  - Binding causes: **`PHASE`: 41**, **`TEMPO`: 20**, `OK`: 33, `RATE`: 2, `SEARCH`: 1 (`first_swap` median `0.8 s`, `ready` median `3.2 s`).
  - Example real FOTF delays: `real_fotf_edm_detection_mode` (`5.618 s` — 3 early `fs` swaps before settling on beat), `real_fotf_straight_to_the_light` (`7.016 s` — octave jump `181.5 -> 121 BPM` in first 4 s).

### B. Real Phone-Mic Field Traces (`field_eval.py`: `field_2def`, `field_63f`, `field_c32`)

| Arm | `field_2def` (`calm%` / `holds>5s` / `max` / `swaps/min`) | `field_63f` | `field_c32` | Verdict |
|---|---|---|---|---|
| **BASE** | `0.0%` / `0` / `0s` / `72.1` | `0.0%` / `0` / `0s` / `69.9` | `0.0%` / `0` / `0s` / `62.1` | Alive, on-grid (`0.988–0.996`) |
| **CALM_1** (`calm_enabled=1`) | `82.6%` / `5` / `34.8s` / `35.2` | **`77.0%` / `16` / `335.0s` / `18.3`** | `70.5%` / `8` / `93.6s` / `26.6` | **BLOCKED — freezes real party music up to 5.5 min** |
| **DH_1** (`bl_dh_rate=1`) | `0.0%` / `0` / `0s` / `59.7` | `0.0%` / `1` / **`5.1s`** / `55.6` | `0.0%` / `0` / `0s` / `52.0` | Safe on real phone audio (`on_grid >= 0.990`) |

## 3. Critical Engineering Gating Decisions Recorded

1. **Do NOT turn `calm_enabled=1` ON in live fleet config:** Proven by `field_eval.py` (`calm_share = 70.5–82.6%`, `335.0s` color hold on `field_63f`). Binary broadband periodicity misclassifies real room/compressed music; continuous rate scaling (`DensityHeard`) or calibrated phone-mic clarity is required instead.
2. **Gate `se_audio_clock=1` behind MS-07:** Enabling `se_audio_clock=1` before MS-07 breaks `PulseEffectV2.paint()` (`DateTime.now()` vs audio-timestamp mismatch in `visualizer_effects.dart:4350`).
3. **`show_fresh_analyzer=1`:** Ready for Founder-approved live config rollout once Stage 3 runtime work lands (`test/audio/audio_reactive_controller_test.dart` already verifies determinism across consecutive shows).
4. **Honest Stage 3 Baseline Established:** With all 13/13 real tracks active and 0 hash errors, Stage 3 has an honest 78-track offline benchmark + real phone-mic guard so **MS-08** (WCAG seam) and **MS-07** (`MusicalConductor`, `Pulse`/`Flow`/`Flash` + `syncTick` torch sync) cannot regress real music.
