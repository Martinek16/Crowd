# MS-06 — Real Music Corpus Restoration & Eval Health (`se_audio_clock`, `show_fresh_analyzer`, `calm`)

> **Status:** `APPROVED (2026-11-28) — Active Execution on feat/ms-06-real-corpus-and-eval-health`  
> **Stage & Domain:** Stage 3 (Music & Visual Effects Quality) · Core Technology / Eval

---

## 1. Current State & Exact Code Locations (Facts)

1. **Zero real tracks currently score in `make eval` (`corpus/real_*`, `eval/score.json`):**
   - 13 `corpus/real_*` folders exist, each with `NOTES.md` and `reference.json` (`real_ambient_ossuary5`, `real_ballad_never_easy`, `real_edm_running_breakdown`, `real_fotf_edm_detection_mode`, `real_fotf_straight_to_the_light`, `real_guitar_fingerpick_drift`, `real_guitar_strum_heart_on_redial`, `real_orch_mountain_king_accel`, `real_piano_chopin_nocturne_op9no2`, `real_piano_entertainer`, `real_songwriter_slow_lane_drums_enter`, `real_speech_new_may_day`, `real_waltz_blue_danube`).
   - **8** real folders have **no `audio.wav`** on disk.
   - All **5** remaining folders that do have `audio.wav` (`real_edm_running_breakdown`, `real_fotf_edm_detection_mode`, `real_fotf_straight_to_the_light`, `real_piano_entertainer`, `real_speech_new_may_day`) fail the `audio_sha256` check in `eval/score.json` (`"audio.wav does not match reference.json audio_sha256 — wrong file, or rerun make reference"`), so **0 of 13** real tracks currently run through eval.
2. **Synthetic baseline (`eval/score.json`) shows `total: 67.42` with `51` failed tracks:**
   - Recorded run (`app_sha: 71da662`, `config/1.7.2.json`, `deterministic: true`) lists `51` failed tracks (primarily `calm` and `startup` gate failures plus tempo/latency scores) across the 65 synthetic tracks.
3. **Key eval & determinism improvements remain disabled in `tools/eval/config/1.7.3.json` (`merged`):**
   - `calm_enabled = 0.0` (known gap G3 in `docs/SPEC.md`: calm tracks fail R1 `NO PULSE` gate unless `calm_enabled=1`).
   - `se_audio_clock = null` (defaults OFF in `visualizer_screen.dart:301, 1382`, leaving runtime swap decisions on `DateTime.now()` wall clock instead of frame audio timestamps — G10).
   - `show_fresh_analyzer = null` (defaults OFF in `visualizer_screen.dart:493, 1468`, allowing stale `BeatDetector` `bpm_range_*` / prior-show state to leak between consecutive sessions in one process — G10).

---

## 2. Desired Final Behavior & Technical Outcome

1. **Restore All Local `corpus/real_*` Audio & Verified References:**
   - Fetch/prepare each `corpus/real_*` `audio.wav` locally from the documented CC / royalty-free sources in `corpus/real_*/NOTES.md` (preserving the exact documented time windows, sample rate 48 kHz 16-bit PCM mono, and `overrides.json` files).
   - Regenerate matching `reference.json` / `reference.png` via `make reference TRACKS=...` where hashes or trimmed windows differ, keeping `overrides.json` authoritative and manually verifying generated `reference.png` plots.
   - Keep `audio.wav` and `source.*` gitignored (`corpus/README.md`).
2. **Turn On & Eval-Verify Audio Clock, Fresh Analyzer & Calm Fixes:**
   - Test `se_audio_clock = 1`, `show_fresh_analyzer = 1`, and `calm_enabled = 1` via offline `make eval` overlays first (`tools/eval/`), before requesting Founder approval to write to live `dsp_config` via `tools/cfg_write.sh`.
   - Profile every `calm` and `startup > 5 s` gate failure on both real tracks and the 65 synthetic tracks; diagnose root causes in pure Dart (`lib/audio/` / `lib/features/visualizer/`) rather than relaxing eval gates.
3. **Zero Silent Live Config Writes:**
   - Keep `tools/eval/config/1.7.3.json` and Supabase `dsp_config` untouched until `make eval-compare` beats `main` across real + synthetic corpus AND Founder approves the live rollout.

---

## 3. Rules We Must Not Violate (Invariants)

- **Never edit `docs/SPEC.md`** or weaken any `eval` weight/threshold/gate (`calm`, `startup_latency_max_s <= 5.0`, `deterministic: true`, `on_beat_ms = 70`) without explicit Founder approval.
- Never commit copyrighted `.wav`/`.mp3` files into git (`corpus/*/audio.wav` and `source.*` remain local/gitignored).
- All audio/config changes must satisfy the eval gate: `make eval-compare` total score `>= main`, **0 tracks regress > 2 points**, `deterministic: true`.
- Keep all DSP fixes behind dark-launch flags with clamped keys (`DspParams` / `applyRemoteConfig`) and deterministic `nowMs` injection.

---

## 4. Android & iOS Impact (D2 Check)

- **Offline Eval & Dart Pipeline:** Zero platform-specific constraints.
- **Audio Clock Contract (`se_audio_clock`):** Relies on native frame timestamps (`raw.timestamp` in `AudioReactivePlugin.kt` and `AudioReactivePlugin.swift`). MS-06 verification confirms Android timestamps are monotonic; Stage 6 iOS parity must preserve monotonic Mach/CoreAudio ms timestamps in `AudioReactivePlugin.swift`.
- **`show_fresh_analyzer`:** Pure Dart reset in `VisualizerScreen` / `AudioAnalyzer`, identical across Android and iOS.

---

## 5. Acceptance Criteria & Testing Method

- **Exit Criteria (PASS requires ALL):**
  1. `make eval` scores **>= 10 real music tracks + all 65 synthetic tracks** with **`errors: []`** (0 hash mismatches or missing WAVs).
  2. `deterministic: true` (`2/2` identical event logs across repeated eval runs).
  3. **0 `calm` gate failures** across real and synthetic tracks.
  4. **0 `startup > 5 s` gate failures** across qualifying `pulse` tracks.
  5. Overall `make eval` score **>= 85 / 100** (or explicitly reviewed & approved baseline if any track gap warrants further Stage 3 DSP work), with **no track regressing > 2 points** vs `main`.
  6. `python .claude/hooks/verify.py` exits `0` (`flutter analyze --no-pub`: `No issues found!`, `test/audio` and visualizer suites 100% green).
- **Testing:** `make eval`, `make eval-compare BRANCH=...`, `flutter analyze --no-pub`, `flutter test --no-pub test/audio`.

---

## 6. Explicitly Out of Scope

- Refactoring `PulseEffectV2`, `BarsEffect`, or `FlashEffect` onto `MusicalConductor` (`MS-07`).
- Implementing the un-bypassable local WCAG `VisualSafetySeam` (`MS-08`).
- Pushing config changes to live fleet `dsp_config` without a separate Founder approval after green `make eval`.
