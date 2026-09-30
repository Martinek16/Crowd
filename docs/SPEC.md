# SPEC — what the light show must do

The owner's rules for the show, written so every one of them can be checked by
`make eval` (Phase 2) on a corpus track with a reference beat track. **This file describes
the target, not the current code.** The code is what gets measured against it; where they
differ today, the difference is listed under [Known gaps](#known-gaps) and eval decides the
fix. Agents never edit this file; only the owner changes the rules.

Numbers marked *(initial)* are starting thresholds, confirmed by the owner on 2026-09-30.
Eval results may justify moving them, but only with the owner's OK; the rule itself does not
change.

## Terms

* **Reference** — `corpus/<track>/reference.json`: beats, downbeats, and `pulse` / `no_pulse`
  segments (from an offline tracker + HPSS, manual overrides win).
* **Main beat** — a beat in the reference beat list. Sub-beats (the "and", sixteenths) are
  not main beats.
* **On a main beat** — the swap *appears on screen* within ±70 ms *(initial)* of a main beat.
  Eval models the capture→screen latency as one documented constant, so a swap decided early
  by the fire lead is judged where the viewer sees it.
* **Stride** — the number of main beats between two consecutive swaps.
* **Visual event** — one row of the event log: `t_ms` (audio time), colour index, brightness,
  reason (module + decision), bpm, confidence, state.

## Rules

### R1 — Two states

The show is always in exactly one of two states, and the state follows what is **heard**.

* **CONFIDENT PULSE** — a regular pulse is audible.
  * Colour swaps land **on main beats only**.
  * The stride is **1, 2 or 4**, chosen by **onset density**: uniform main-beat onsets →
    every beat; mixed onsets, dense sub-beats, or quiet drums → every 2nd or 4th beat.
  * **Never** a stride of 3 (or any other value).
  * **Never** a swap caused by a vocal, a single loud note, or any other isolated transient.
* **NO PULSE** — no regular pulse is audible (breakdown without drums, vocals without beat,
  speech, silence).
  * The show calms down — "in calm parts change slower on tempo, or not at all" (owner,
    2026-09-30), and dimmer:
    * **allowed:** swaps **on the app's own grid**, at least **4 beats** apart;
    * **not allowed:** any watchdog or forced swap (wake, fast start, textural boundary or
      max-hold, watchdog), any swap off the grid, any two swaps closer than 4 beats.
  * When the beat returns, CONFIDENT PULSE resumes **immediately**, with the same latency
    budget as start-up (R5).

*Metrics:* swaps off main beats (in `pulse`); strides ∉ {1, 2, 4} (3-beat strides counted
separately); latency from each `pulse` segment start to the first stable swap. In
`no_pulse`, after a 2 s grace *(initial)*, every swap is checked: forced path
(`wd`, `wk`, `fs`, `tx`, `txm`) → violation; more than ¼ beat *(initial)* from the nearest
beat of the app's published grid → violation; less than 4 of the app's beats after the
previous swap (−¼ beat slack) → violation. Any violation fails the track (eval gate
`calm`).

### R2 — Tempo first

The tempo is the **underlying pulse**, found even when it is quieter than piano or vocals.
Loud individual notes must not drive the tempo or the swaps.

*Metrics:* beat F-measure against the reference (±70 ms); share of `pulse` time with the app
tempo within ±4 % of the reference tempo, reported twice — **strict** (±4 % of the reference
only) and **octave-tolerant** (±4 % of the reference, ×2 or ×½) — so octave errors show as
the difference. 3:2 aliases count as wrong in both.

### R3 — Brightness is its own layer

Brightness is **smooth** and follows **energy and beat presence**: no heard beat → dimmer,
beat returns → back up. It **never flashes and never steps per beat**, and it is never
driven by the beat grid. A dim that is triggered by missing beats is allowed as long as the
brightness itself moves smoothly.

*Metrics:* step violations — any change > 0.08 of the 0–1 range within 100 ms *(initial)*;
beat-locked modulation — mean |brightness at beat phase 0 − brightness at phase 0.5| ≤ 0.02
*(initial)*; mean brightness in `no_pulse` below mean brightness in `pulse` of the same track.

### R4 — Two colours only

The screen shows the two palette colours and nothing in between: no crossfades, no blends,
no white flash mixed into a colour.

*Metric:* every visual event has colour index 0 or 1; any painted frame that is neither is a
violation.

### R5 — Start-up

The show adapts in about **2 s** after music starts, **5 s at most**. There is no visible
"searching" mode, and the start is never artificially calmer than the same music later on.

*Metrics:* latency from the first `pulse` onset to the first **stable swap** (the first swap
of four consecutive on-beat swaps with a legal stride); stride in the first 10 s equals the
stride afterwards on the same material.

### R6 — Fully live

What is heard decides. Prediction (flywheel, held tempo, coasting) may support the *timing*
of a swap, but may never be the *reason* a swap happens.

*Metrics:* covered by R1. In `no_pulse` the owner allows slow swaps that follow the grid
the app already has (≥ 4 beats apart); what is never allowed is a swap whose reason is a
safety net or a guess with no grid behind it (watchdog, wake, fast start, textural
boundary) — see the R1 calm check.

### R7 — Determinism

The same audio, config and build produce the same output.

*Metric:* two eval runs of a track give byte-identical event logs.

## Known gaps

The current code (`crowd_merge`, 1.6.7+102, live config of 2026-09-30) against the rules.
Sources are in [ARCHITECTURE.md](ARCHITECTURE.md) and [FLAGS_AUDIT.md](FLAGS_AUDIT.md). None of
these is fixed here; each becomes an issue once eval can measure it.

| # | rule | gap | where |
|---|---|---|---|
| G1 | R1 stride | The stride comes from the **BPM**, not onset density: 1 below 120 BPM, 2 above 140, dead band keeps. The BPM thresholds are a proxy. `bl_density_heard` (strides 1/2/4 from pulse clarity) exists but is dark and has no column. | `bar_cadence.dart` `slowBpm`/`fastBpm` |
| G2 | R1 stride | The ColorMetronome path picks a stride as `round(cm_target_ms / beat length)` clamped to 1–4; with 1100 ms that is **3** between 137 and 190 BPM. It is reached only when BarCadence is out of scope. | `color_metronome.dart` |
| G3 | R1 no pulse | **2026-09-30: dark fix `calm_enabled` (work/issue-6.md) — eval: violations → 0 on 9 of 10 no_pulse tracks.** Before: | Swaps continue without a pulse: BarCadence coasts on the last tempo for 8 s (`bl_coast_ms`), the watchdog swaps after 4.5 s without a swap, the beat-less regime swaps on timbral boundaries (`tx`/`txm`). `evidence_gate`, which would stop them, is off. | `visualizer_effects.dart` `onAnalyzedAudio` |
| G4 | R1 transients | `bl_heard` swaps **at once on an onset after a gap** (`hit`) — a single loud note is exactly that. `bl_heard` counts any OSF or native-beat edge as "heard", so vocals and piano keep BarCadence alive. The wake swap (`wk`) fires on the first sound after silence. | `heard_gate.dart`, `visualizer_effects.dart` |
| G5 | R2 | The published tempo is BEX's answer, built from **attacks** (loud notes are attacks) and held until the next stable answer; up to 12 stages overwrite it. The phase comes from the native PLL, which runs at the resonator bank's tempo, not the published one. | `audio_analyzer.dart` `analyze` |
| G6 | R3 | A per-beat white pulse exists (VisualStateMachine on every chain FIRE). It is invisible only because `se_pulse_gain = 0` live. `bl_heard`'s dim is a 1.0 → 0.7 step in the target, smoothed by `brt_env` (τ 0.4 s up / 4 s down); eval decides whether the result steps. The legacy brightness path (energy LPF + drop boost, α 0.25) and `brt_stepped` are not live. | `visualizer_effects.dart` `paint`, `heard_gate.dart`, `visualizer_screen.dart` |
| G7 | R4 | Two blend paths are compiled in: the SectionLevel crossfade (`sl_jump`, off) and the white-pulse lerp (gain 0). | `section_level.dart`, `visualizer_effects.dart` |
| G8 | R5 | `fast_start` holds colour A until there is a Dart tempo, up to 5 s. No colour changes before the remote config arrives (≈ 0.7 s, 2 s fallback). An earlier field finding: a 6–10 s cold-start gap from the `bpmConfidence` gate. Eval measures the latency to the first stable swap. | `visualizer_effects.dart` `_fastStartFrame` |
| G9 | R6 | Prediction drives swaps: BarCadence's free flywheel (`fw`) when no phase source is trusted, the 8 s coast, `bp_tempo_hold` and the BEX hold keep a tempo alive without a pulse. | as G3, G5 |
| G10 | R7 | The colour decision uses **wall-clock time** (`DateTime.now()` in `visualizer_screen.dart`), not the audio-frame time, so jitter changes the output. **2026-09-30:** dark flag `se_audio_clock` switches it to the frame's timestamp; eval with simulated delivery jitter: 0/6 tracks deterministic, with the audio clock 6/6, score unchanged. Also open: `BeatDetector`'s `bpm_range_*` bounds are static, so a second show in one process starts on the previous row's range (eval puts them back per run; the app does not); `DspLearner` per-device overrides; the per-session A/B split; mid-session config refresh. | `visualizer_screen.dart`, `beat_detector.dart` |
| G11 | R1 / R6 | CLOSED 2026-09-30 as a rule conflict: CLAUDE.md rule 7 now reads "in NO PULSE, never-freeze is guaranteed by brightness; the colour may stand". **Still open in the code:** the colour watchdog (`wd`, 4.5 s) and the other forced swaps (`bl_heard` hit, wake `wk`, textural `txm` max-hold) have no NO-PULSE condition — the watchdog is only held back by `evidence_gate` D (off), `bl_heard` (needs any onset) and the density hold (off). | `visualizer_effects.dart` `onAnalyzedAudio` |
| G12 | CLAUDE.md rule 7 (pulse) | The eval had **no never-freeze measure in `pulse`**: a device run of 2026-09-30 held one colour for 85 s of a steady beat (`synth_tempo_ramp_up_100_140`) and still scored 82.8, because `on_beat`, `beat_f` and `tempo` do not look at how often the colour changes. `pulse_max_hold_s` (the longest colour hold in `pulse`, from segment start + 5 s) is now reported per track; it is **not** scored or gated yet — proposed gate: > 5 s (watchdog 4.5 s) = FAIL, owner to confirm. | `tools/eval/metrics.py` |
