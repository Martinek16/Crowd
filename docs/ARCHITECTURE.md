# Architecture — how sound becomes colour and brightness

State of **`crowd_merge` @ `515c52d` (1.6.7+102)** with the live config of 2026-12-04 (`v1.0.0` row 11).
**The live config is one table:** the newest active `dsp_config` v2 row for the build carries all of it (§6). Every config column, and
whether it does anything, is in [FLAGS_AUDIT.md](FLAGS_AUDIT.md).

## 1. The path

```
mic ─► native plugin (Kotlin / Swift)          DSP every 10.7 ms hop (48 kHz); features to Dart ~every 21 ms
        FFT → 6 bands, rms, flux, centroid, OSF (onset strength),
        resonator bank (tempo) → PLL (beat phase, isBeat)
     ─► AudioAnalyzer.analyze()  (Dart)          → AnalyzedAudio: bpm, phase, clock state, onsets …
     ─► VisualizerScreen: applyAnalyzedNoiseGate(rms floor 0.020) on every frame
          ├─ SwapEffect.onAnalyzedAudio()        decides: swap colour A↔B, or not
          ├─ SwapEffect.paint()                  draws A or B (+ a white pulse, gain 0 live)
          └─ _updateAutoBrightness()  10 Hz      sets the panel brightness
```

Group mode replaces the local decision on clients: the host's swap state is applied
(`followerMode`), timed by `ClockSync` + `SwapScheduler` + `GridDescriptor` + `ScheduledCueEngine` (Binary Protocol v2).

## 2. Modules

`in → out` is what the module consumes and produces. `keys` = config prefixes it reads.

| stage | module (lib/audio unless noted) | in → out | keys |
|---|---|---|---|
| capture | `AudioReactivePlugin.kt/.swift` | PCM → bands, rms, OSF (whitened/SuperFlux), v1/v2 bank tempo+conf+salience, PLL phase/isBeat/pllBpm/pllKickPhase, bankBpm, stale bit | `native_*`, `nb_v2*`, `pll_*` |
| level | `auto_gain`, `venue_calibrator`, `noise_floor_gate`, `device_threshold_normalizer`, `degradation_index`, `acoustic_clipping_reconstructor`, `muffled_mic_compensator`, `vocal_scream_gate` | rms, OSF → gain, noise floor, gating mask, per-device thresholds, distance index, reconstructed dynamics, scream attenuation | `ag_` `vcal_` `aa_ng_*` `dtn_` `dgi_` `nsb_` `sat_` `acr_*` `mmc_*` `vsg_*` |
| tempo candidates | `beat_detector` (Dart IOI histogram), native bank, `beat_explanation` (BEX: which period explains the attacks) | onsets → three independent BPM estimates | `bd_` `bpm_*` `thresh_base` `hb_fold_` `toa_` `bex_` |
| tempo publication | inside `audio_analyzer` + `native_octave_guard`, `half_tempo_guard`, `tempo_dwell`, `tempo_floor_guard`, `octave_release`, `bank_veto`, `bp_tempo_hold`, `tempo_consensus` | candidates → one `bpm` (see §3) | `aa_*` `noct_` `htg_` `tdw_` `tfg_` `bank_veto*` `bp_*` `tc_*` (v2) |
| grid | `beat_clock` (+ `transient_guard`, `grid_phase_bias`, `accent_profile`), `drop_recovery` | bpm, PLL phase, onsets → clock state locked/drifting/searching, `msToNextBeat`, beat-in-bar, instantaneous drop phase snap | `bc_` `tg_` `ms_` `ap_` `drop_rec_*` |
| side analysis | `pulse_detector`, `musical_section`, `clarity_estimator`, `pipeline_watchdog`, `visual_boredom_detector` | bands, energy → pulses, section (drop/break), clarity, gridTrust | `pd_` `ms_` `clar_` |
| "is a beat heard" | **`pulse_state`** (`calm_*`, dark: PULSE / NO PULSE from band-rise periodicity; in NO PULSE only BarCadence stride-4 grid swaps, forced paths held, dimmer; stands aside while `bl_dh_rate` is on), `beat_presence`, `evidence_gate`, `heard_gate`, `density_heard`, `pulse_periodicity`, `features/visualizer/acoustic_evidence` | OSF edges / band rises → pulse state, presence per bar, heard onset, silence | `evidence_gate`/`eg_*`, `bl_heard*`, `bl_dh_rate`/`bl_dh_*` (v3; `bl_density_heard` retired), `ae_` |
| colour timing | `unified_beat_chain` (FIRE/COAST/RESET), `color_metronome`, **`bar_cadence`**, `phase_source_selector`, `onset_phase_tracker`, `phase_resolver`, `antiphase_guard`, `textural_novelty`, `regime_hysteresis`, `adaptive_fire_lead` | grid + evidence → "swap now" | `se_*` `cm_*` `bl_*` (incl. `bl_pr*`) `bc_antiphase*` `tx_` `rgm_` `afl_` |
| look | `section_level` (contrast/crossfade, off), `features/visualizer/visual_state_machine` (pulse), `flash_limiter` (off), `brightness_env`, `brightness_steps` (off), `brightness_breathing` (Issue 59, dark) | swap events, intensity → pixels, panel brightness | `sl_` `brt_*` `fl_` `se_pulse_*` |
| telemetry only | `swap_hearing_probe`, `effect_event_probe` (Pulse/Flash events, `efx_`), `swap_quality_monitor`, `grid_offset_probe`, `onset_peak_goff`, `grid_shadow` (+ `grid_engine`, draws nothing), `beat_drift_monitor` | → session logs | `swq_` `ugoff_` `opg_` `grid_shadow` `bdm_` |

## 3. What decides the tempo

`AudioAnalyzer.analyze()` writes the published `bpm` in this order; each stage may overwrite
the previous one:

1. **Source arbiter** — native bank if its confidence EMA > 0.12 (hysteresis, 3 s switch
   limit), else Dart IOI. `NativeOctaveGuard` vetoes a native tempo that is half the Dart one.
2. **BEX takeover** (`bex_tempo_src = 1`) — once BEX has a *stable* answer (8 decisions,
   ~2.75–4.5 s) it replaces 1 and is **held** until the next stable answer. On the test-day
   replays this was the source 100 % of the time.
3. Half-tempo fold (`htg`), 4. dwell + floor guard (`tdw`, `tfg`), 5. octave release
   (`bex_oct_release`), 6. bank veto (conflict-backed off by `bank_veto_cooldown_ms` via
   `notifyOverridden` when 8 overrides within 200 ms), 7. **`bp_tempo_hold`** — freezes the
   tempo while BeatPresence says the drums are out (`bph_no_stale_jump` forgets stale
   cross-song `_goodBpm` + wires `reset()` on `trackGapFlush` and `adopt()` after 5/6/8),
   8. **`tc_consensus`** (+`tc_period`, v2) — two agreeing detectors outvote the published value.
   9. **`tjh_*`** (TempoJumpHold, issue-92, dark) — last word: a published tempo that stood
      `tjh_stable_ms` yields to a 3:2 / 4:3 jump (scope 0) only once the jump held `tjh_hold_ms`.
      Octave jumps (scope >= 1) can use their own `tjh_oct_stable_ms` / `tjh_oct_hold_ms`
      (issue-102, dark: inherit) against the 88 <-> 174 ping-pong.
   10. **`trf_enabled`** (TempoRangeFold, issue-111, dark) — after everything: a published tempo
      outside the detector rails (`bpm_range_min` / `bpm_range_max`) is folded back by octaves
      (44 -> 88, 211 -> 105.6). Only the IOI detector is bounded by the rails; bex, consensus
      and the holds are not. Bit-exact when off or in range, except a 3 % hysteresis at the rail
      it just crossed; skipped while htg is folded.
   9b. **`tsg_enabled`** (TempoSupportGate, issue-115, dark) — between `tjh_*` and `trf`: a change
      of more than `tsg_jump` to a tempo at most one detector reports (native tempo, bank, IOI,
      BEX, periodicity) is held back while the published tempo has more detectors behind it and
      has had two at least once since adoption; the held value follows its backers. Adopted after
      `tsg_grace_ms` without that backing or at `tsg_max_hold_ms`. Skipped while htg is folded;
      reset on a track-gap flush. Bit-exact when off.
   11. **`bml_tempo_src` + `native_bml_enabled`** (`BeatMlTracker`, issue-140, dark) —
      on-device BeatML, our build of Beat This! Live (CPJKU, MIT: `assets/licenses/BeatML.txt`), running on Android (`BeatMlEngine.kt`, INT8 ONNX
      `assets/models/beat_ml_int8.onnx`, 3.3 MB, `onnxruntime-android`) and iOS
      (`BeatMlEngine` in `AudioReactivePlugin.swift`, built-in Apple CoreML FP16
      `BeatML.mlmodelc` compiled in `ios-ipa.yml`, zero third-party pods) every 240 ms over
      a 5 s Slaney log-mel window. Lazy-loaded only when `native_bml_enabled = 1` (0 audio-thread
      CPU when off). With `bml_tempo_src = 1`, overrides `effectiveBpm`, `effectiveConf`, and
      `effectivePhase` in `AudioAnalyzer` while preserving Crowd's `PulseState` (`NO PULSE`) gate.
      Rows and caches with the old `btl_*` / `native_btl_*` names are read through
      `DspConfigV2.canonicalKeys` (issue-174).

The **phase** does not come from this chain: it is the native PLL phase (`aa_unified_clock`
is off), and the PLL runs at the *bank's* tempo. BarCadence therefore picks its own phase
source (§4, step 9).

## 4. What causes a colour swap

`SwapEffect.onAnalyzedAudio()` runs once per audio frame; the **first** rule that acts ends
the frame. Live (1.6.7 + v2):

1. Config not applied yet (< 2 s) → nothing.
2. **Watchdog** — no swap for 4.5 s (`se_watchdog_max_hold_ms`), or first frame → swap `wd`.
   Blocked while fast-start holds, while BarCadence leads at start, by evidence-gate D (off),
   by `bl_heard` without an onset, by a density hold (off), or during a deliberate chain hold.
   Its count stands still in NO PULSE (`ShowState.noPulse`, with `se_wd_respect_hold`), where the
   brightness breathes instead; not for the torch.
3. RMS gate closed (adaptive floor) → stop.
4. **fast_start** — until the clock is in scope, BarCadence runs on the Dart IOI tempo and
   phase (swap `fs`); colour A holds until there is a Dart tempo (≤ 5 s, then old path).
5. **`bl_heard` hit** — an onset after a gap → swap `bl` now, grid snaps to it.
6. Wake swap after silence (`wk`) — only when BarCadence is not leading.
7. **Beat-less regime** — clock searching or bpm confidence below 0.15 (debounced) →
   textural-novelty boundary → swap `tx` / `txm`.
8. UnifiedBeatChain steps (FIRE/COAST/RESET). While BarCadence leads its FIRE only drives
   the white pulse, which is at gain 0 live.
9. **BarCadence** (`cm_bar_lock = 1`) — in scope = clock not searching, confidence ≥
   `cm_min_conf` (0.5), not silent. Phase source (`bl_phase_live = 1`): the first confident
   onset tracker (bass > bands 0+1 > OSF > native beats), else the PLL while it is live, else a
   free flywheel. While nb / OSF leads, `phase_resolver` (`bl_pr`, dark) may move it half a
   beat onto the broadband attack (whitened bands 1–4); a side change snaps phase-only.
   Anti-phase test on (re)lock for the PLL path (`bc_antiphase`). The flywheel fires once per
   beat; **stride** 1 below 120 BPM, 2 above 140, dead band keeps. **BarCadence is the only stride owner:** `density_heard` (`bl_dh_rate`, dark) sets a rate level
   (tempo / half / bar / twoBars) that enters only through `SwapEffect.sectionStrideOverride`
   (precedence evidence_gate ?? sl_dyn DROP ?? sl_dyn QUIET/DECRESCENDO ?? density, widened by `se_density_cadence`; half = 2, bar / twoBars = 4); BarCadence halves an override
   stride while its gap at the anchor tempo exceeds `overrideCapMs` (`bl_dh_rate_cap_ms`, 3.5 s). `densityStride` and
   the v2 hold are gone. While `bl_dh_rate` is on, PulseState calm stands aside, below the tempo level the off-grid
   paths are held (wd/txm stay), grid edges count as heard and `blh` hits (only while the grid does not lead) need ≥ 4 beats since the last colour
   change. `bl_heard` must allow the
   edge. → swap `bl`. Out of scope it **coasts** on the last tempo for up to 8 s (`bl_coast_ms`).
   The chain itself — BarCadence, the phase trackers, the selector, the anti-phase test,
   PhaseResolver, KickEdge, coast and searching reset — lives in
   [`ShowClock`](../lib/audio/show_clock.dart) (issue-123); SwapEffect drives it with
   `tickBasic` and keeps the colour decisions, snaps and telemetry. The screen owns the one
   instance (`SwapEffect(clock:)`, reset with the session, never on an effect switch); eval and
   replay give SwapEffect a private one.
10. Otherwise ColorMetronome stride + phase-guard park → `cm`/`cmp`/`cg`; otherwise the chain's
    FIRE with stride/fold/min-gap/phase guard → `uc`/`ucm`. Per `swap_hearing_probe.dart`,
    `bl` was 99.6 % of swaps on 2b6e9cd5 / 858272d3, so 10 is rarely reached.

Every swap goes through `_commitUnifiedSwap`: evidence-gate D freeze (off), per-beat refractory
(skipped for BarCadence), a 334 ms absolute floor (WCAG) → toggles A↔B, logs the path tag.

### With the master clock (`smc_enabled`, on from build 190, issue-175)

[`MasterClockFeed`](../lib/audio/master_clock_feed.dart) passes on-device model readings (each once,
guarded against jumps) to [`SingleMasterClock`](../lib/audio/single_master_clock.dart).
`AudioAnalyzer` publishes its beat without any lead plus two beat numbers, `smcScreenBeat` and
`smcTorchBeat` (each with its own lead). `ShowClock` then runs `_runMaster` instead of steps 4-10:
`BarCadence.onMaster` counts those beats and gives the stride, for all four effects. The phase
trackers, the anti-phase test, fast start and the metronome do not run; the watchdog stays as the
net. `smcHold` (start, no beat yet) holds every colour change; `StartBreath` dims and lifts the
held colour. `MasterClockFeed.leads` is false while the model has no beat to offer (2.5 s of
silence from the model at the start, 5 s without agreement, 20 s without a reading): then the
old chain above leads, never both. While the flag is on `BeatThisLiveTracker.masterLeads` makes the
tracker wait 4 s before it leaves a held tempo and keep it over doubt (3:2, 4:3, 2:1 flaps), and
`VisualSafetySeam` keeps 360 ms between flashes of any kind.

## 5. What changes the brightness

* **Panel brightness** (`VisualizerScreen._updateAutoBrightness`, 10 Hz). Silence → 8 % of the With rt_decay_enabled = 1 (BrightnessBreathing, Issue 59), screen brightness smoothly breathes downward during color holds (tau ~ 2.5s) towards a dimmer floor; on each color swap edge, brightness jumps cleanly back up to the base target calculated from tempo & energy, masked by the palette swap.
  cap. Otherwise, live `brt_env = 1`: target = mix of SectionLevel intensity (raw RMS + bass +
  onset density vs a ~30 s baseline) and BeatPresence, mapped to 65–100 % of the ceiling,
  times the `bl_heard` dim (after 2 beats without an onset) and the evidence-gate dim (off);
  smoothed up τ 0.4 s, down τ 4 s. The ceiling follows the battery tier (eased). The older
  energy-LPF path and `brt_stepped` are not used while `brt_env` is on — but the drop boost
  IS: on a drop edge the brt_env branch lifts the ceiling +0.18×cap for 3.5 s and steps with
  `dt × 3` (`dt` up to 1000 ms), which wrote single steps up to +0.35 on 1.0.0+151 (issue-92).
  `brt_max_step` (dark) caps every auto write in `_writeBrightness`, the one place all
  writers pass through.
* **Pixels.** The screen is a flat fill of colour A or B (hard cut; SectionLevel crossfade is
  off). A white "pulse" is added on chain FIRE / swaps by the VisualStateMachine, but
  `se_pulse_gain = 0` makes it invisible. `VisualSafetySeam` + `FlashLimiter` (`MS-08`) is
  locally un-bypassable (always armed across `Basic`, `Pulse`, `Flow`, and `Flash` torch
  floor `>= 334 ms`), enforcing `<= 3` general flashes/s, `deltaL <= 0.10`, and runtime
  `FlashLimiter.clampSafeRed` defense-in-depth before pixels land.
* **Shared Musical Conductor & Non-Basic Effects (`MS-07`, dark-launched):**
  [`MusicalConductor`](../lib/audio/musical_conductor.dart) (`mc_enabled`) centralizes
  adaptive `NoiseFloorGate` silence detection, `PulseState` `NO PULSE` composure, bar
  phase, and `brt_env` smoothing for `Pulse`, `Flow`, and `Flash` while leaving `Basic`
  (`SwapEffect`, SPEC R4) untouched. `PulseEffectV2` advances ring lifetimes strictly by
  `deltaTimeMs` (fixing the `se_audio_clock=1` mismatch) and emits one slow dim breathing
  ring every 4–6 s in `NO PULSE`; `BarsEffect` (`Flow`) paints a tinted deep `c1/c2` base
  with 4 balanced `A/B/A/B` ribbons and palette-hued glow (preserving `fe_speed` across
  `reset()`); `FlashEffect` suppresses keep-alive blinks in `NO PULSE` under
  `fe_no_pulse_off` and syncs hardware torch state across groups via `syncTick` byte 75
  bits `0..2` (`fe_torch_sync`, backward-compatible bit 0). Dead `_BeatFlashPainter` was
  removed.
  Its beat edges are `a.isBeat` (the native PLL tick); with `egb_enabled` (issue-117, dark)
  they come from [`EffectBeatGrid`](../lib/audio/effect_beat_grid.dart), a private BarCadence
  flywheel phased by the last heard tick, so Pulse / Flash keep Basic's steady period.
  With `shc_enabled` (issue-123, dark, precedence) they come from the screen's
  [`ShowClock`](../lib/audio/show_clock.dart) — Basic's own chain; while Basic is not on screen
  the conductor ticks it standalone (`update(tickClock: true)`), the edge comes the clock's lead
  early and the effects report that lead (`MusicalFrame.leadMs`) to the hearing probe. Where
  the clock does not lead (out of Basic's scope, not coasting) the previous source carries on.
  The ShowClock owns Basic's closed-loop fire lead (`AdaptiveFireLead`, issue-123 step 4); with
  `shc_lead_auto` (dark) the standalone tick feeds it goff samples and fires with Basic's full
  lead. In a group the host (shc, non-Basic effect) sends the clock's beat in the syncTick
  (`syncFields`, flags bit `kShowClockBeatFlag` 0x10, a forced send on each beat) and a client
  with shc fires on the host's `isBeat` (`MusicalConductor.update(hostBeats: true)`) instead of
  ticking its own clock.
  issue-118/119/120: Pulse rings and Flash torch changes go into the show log
  (`ShowLog.effectEvent`, `torch` rows); `flash_fade.dart` (`FlashFade`, dark `fe_fade`) gives
  Flash a beat flash with a slow fade on a dimmable torch — platform channel
  `torchLevelSteps` / `setTorchLevel` (`TorchService.levelSteps/setLevel`), the screen drives
  the level, `FlashEffect.syncTorchBit` is the group host bit; `flash_punch.dart` (`FlashPunch` +
  `FlashAccentSelector`, dark `fe_punch`, issue-128) learns standout beat positions across low
  (kick) and mid-high (clap/snare) bands over a 4-beat cycle (bar-boundary hysteresis, host
  broadcasts the 4-bit mask in `syncTick` byte 75 bits 4..7), falls back to section stride when
  flat, and precomputes a tempo-scaled punch schedule (issue-130: every hit at level 1.0,
  `hold_ms = clamp(0.10 * gap_ms, 60, 150)`, `fade_ms = clamp(0.45 * gap_ms, 250, 900)`; a torch
  with ≥ 16 levels gets a smooth perceptual `(1 − x)^2.2` fade sampled every `fe_punch_tick_ms`
  and scheduled only on level changes; fewer levels get a clean ON for
  `clamp(hold + 0.3 * fade, 150, 300)` then OFF, never a stepped fade),
  advanced from the render ticker only on step transitions, with 360 ms hard gap, 2-bar half-time
  step-down, whole-bar group inversion, and `torch_sum` session telemetry (`setTorch` →
  `onTorchModeChanged` p50/p95, calls/min, stuck count via `TorchTelemetry`); `pulse_ring_plan.dart`
  (`PulseRingPlanner`, dark `pe_adapt`, issue-131) shapes sharp Pulse rings: count and travel time
  by tempo + section (host-shared, so group phones match), thickness by count and loudness;
  `pulse_v2_engine.dart` (`PulseV2Engine`, dark `pe_v2`, issue-129, redesigned issue-130) draws
  opaque colour-B rings on a solid colour-A background (no core, no alpha; `pe_v2_bg` parsed but
  inert): each ring is born from nothing on the beat grid as a growing disc, becomes a ring and
  leaves past the screen corner (ease-out p = 1.5 that never stops at the edge), width by section
  (0.06 / 0.10 / 0.15 S, accent × 1.3) thinning to 0.6×, travel `L = clamp(k·I, 900, 3200)`,
  `L ≥ 1.6·I`, slowed/thickened so the 30 fps edge jump ≤ max(2 % S, ½ width), ≤ 3 rings,
  ≥ 400 ms (≥ 500 ms saturated red B), one slow ring per 4 s (NO PULSE) / 8 s (silence). Ring
  geometry is a pure function of `now − t_birth`; `PulseEffectV2` renders at the session clock
  plus a slewed (≤ 2 ms/frame) offset to the audio frame clock, never a sum of frame deltas. `MusicalConductor` owns one shared dual-band `AccentSelector`
  (`lib/audio/accent_selector.dart`) feeding both Flash (`fe_punch`) and Pulse v2 (`pe_v2`); since issue-132 it also
  learns a kick anchor (bass-vs-clap per bar position, `MusicalFrame.kickParity`/`kickPos`) that
  Flash's tempo stride uses under `fe_kick_anchor` to start each ON on the kick, plus
  a single shared `SectionLevel` (owned by `VisualizerScreen`, exposed via `rawDynRate`). Group
  `syncTick` extends backward-compatibly to 102 bytes: byte `[74]` bit 5 (`kShowClockAccentFlag`),
  bit 6 (`kShowHoldFlag`, issue-177 — suppresses beats on Pulse/Flow guests and turns inverted Flash
  guests OFF at 0 ms while the host's `ShowState` holds),
  byte `[99]` bits 4..5 (`SectionLevel.encodeDynRateBits`), and bytes `[100..102)` u16 LE
  `ShowClock.pos` (aligning both Pulse v2 and Flash mask/bar-split across dropped packets).
  issue-134 (dark): `ShowClock.strideEdgeThisFrame` exposes Basic's swap edge; `MusicalFrame`
  carries `clockBeat` / `clockStrideEdge` / `clockLeading`. `FlashEffect` under `fe_basic_cadence`
  toggles only on that edge (Basic's cadence on the torch); `PulseEffectV2` under `pe_clean_rings`
  spawns one ring per `clockBeat` with fixed geometry and the screen holds brightness.
  issue-104 (all dark): `flash_stride.dart` (`FlashStride`, `fe_tempo_stride`) picks the
  held ON/OFF state per beat in `FlashEffect` (1, 2 or 4 beats by tempo); `PulseEffectV2` `pe_sharp` paints hard-edged
  rings; "Half opposite" (`grp_invert_enabled`, `settingsSync`
  byte 16) swaps A/B at the painter for a random half of the guests
  (`swapFirstTwoColors`). issue-105: `content_dim.dart` splits a wanted brightness into a
  panel floor (`brt_os_floor`) and a painted gain; `DeviceStatePlugin.setShowBarsHidden`
  hides the system bars on Android 16 (`ui_native_bars`).
  issue-106 (dark `alag_enabled`): a group guest normally never opens its mic; with the flag
  it asks for the mic, starts the shared `AudioReactiveController` with `featuresOnly = true`
  (mic frames are published on `featuresStream` and never reach the analyzer, which on a guest
  analyses the HOST's features), and `acoustic_lag.dart` (`AcousticLag`) compares its own onset
  edges, mapped into host time by the clock sync, with the host's next beat
  (`hostTimeMs + msToNextBeat` from each syncTick). The session-end `alag` event carries the
  median/IQR; nothing is drawn from it yet.

### Shared show state (issue-150, `sst_enabled`, off)

`lib/audio/show_state.dart`. Once per audio frame the screen builds one `ShowState` (mode, sureness, brightness level) from the loudness, the raw bass, the pre-drop breath, silence and `TempoSureness` (`tempo_sure_enabled`; an unsure tempo raises the bar for a change, up to one per 8 s, and lowers the light). When the beat goes it says wait (effects rest on their low side); the first hit is flagged (`ShowState.hit`) and a drop counts only after 0.6 s of low end. The analyzer's drop edge shows nothing while this is on. It goes to `SwapEffect.showState` (Basic) and `MusicalFrame.show` (Pulse, later effects). Flash has no rules of its own then: `FlashEffect.followBasic` runs a second `SwapEffect` and the torch is on for its primary colour, off for the second (not group guests). Brightness has three levels (50/70/95 %). Beat and cadence stay with `ShowClock` / `BarCadence`. While on, it replaces the brightness paths above on every screen effect (not Flash's torch, not group clients). Fast brightness steps are charged to the `FlashLimiter` budget (`chargeBrightnessStep`). Off = `null` everywhere, behaviour unchanged.

### Without a beat (`scg_enabled`, on from build 190, issue-177)

`ShowStateEngine` owns a [`SpeechCalmGate`](../lib/audio/speech_calm_gate.dart). It smooths the mean of the beat model's confidence and `TempoSureness` and steps the show down: `slow` (a change every four beats, `BarCadence.slow`) or `hold` (nothing changes, `ShowState.locked`). The brightness breathes in both. `ShowState.noForced` tells the effects that only a grid beat may change something: Basic's watchdog, wake and texture paths, Pulse's slow ring and Flow's glow stay quiet, and the watchdog counts its time only from where the beat is back. The first returning hit opens the gate on the same frame, if the low end then stays. While it holds, the loudness references of the music are kept. `SpeechCalmGate.speechScore` is the place for a speech classifier; none is wired.

With the shared state on it is the only director: `UnifiedMusicalState` no longer reaches the effects or the brightness (its Basic path bypassed the master clock). `ube_enabled` then paints `ShowState.light` through `UnifiedBrightnessEnvelope.stepShow` (a host that opened the show without guests, or solo). While guests are in, the same envelope glides to the light of the one panel number they follow; a show that opens with guests stays on that number throughout.

## 6. Config flow

`_fetchAndApplyRemoteConfig` (visualizer_screen) fetches the active `dsp_config` v2 rows and takes, of
those with `min_app_version` ≤ the app, the one with the highest `min_app_version`, then the newest. The
build number counts (`1.0.0.190` = build 190 and later; older builds drop their build number, skip such a
row and take the newest of the rest, issue-178). The row is the complete config with
`cfg_source_v2_only` = 1, so the frozen `dsp_version_config` row is not used (builds before
the switch merge it underneath and get the same map); when offline on a first install with no
`dsp_config_lkg_v1` cache (and no explicit server-empty rollback), `SupabaseService.fetchDspConfigV2`
falls back to the bundled `assets/dsp_config_default.json`. A cache written by another build counts as
no cache. It then adds debug-only beat-probe overrides, applies the A/B split (`ab_split`, `se_phase_guard_enabled`),
then: `DspParams.applyMap` (central registry; also the `DspLearner` per-device overrides) →
`analyzer.applyRemoteConfig` (fans out to every audio module) → effects' `applyRemoteConfig` →
native keys go to the plugin via `setConfig`. `cfg_refresh_min` can re-fetch mid-show.
With `showlog_enabled` the screen also records every visual event (`ShowLog`: swaps with
their path, 10 Hz brightness + rms ticks, grid beats) and uploads it in gzipped parts.
`remote_config` (key/value, read at startup) is a third channel and is empty; `cachedRemoteConfigValue` (`lib/app/di.dart`) reads `'dsp_config_lkg_v1'` first and falls back to `'remote_config_cache'`.

### Group sync measurement (issue-23, M0 — all dark, config 0)

`SyncTelemetry` (`lib/core/sync_telemetry.dart`, pure) detects beat crossings of the shared grid
per frame and feeds `sync_ctx` / `sync_sum` / `grid_diag` fields in `SessionEventLogger`
(flag `sync_tel_enabled`). With `sync_click_enabled`, `BeatClickService` sends each beat's host
time to the native `BeatClickPlayer.kt`, which places a tone by `AudioTrack.getTimestamp`; the
laptop recording is read by `tools/sync_clicks.py` (per-beat phone-to-phone differences); only
devices listed in `sync_click_devices` click. A guest's `_onUdpPacket` feeds every copy of every
host sync tick (before the cross-channel dedupe) to `SyncRxStats` per channel; the host counts
ticks sent per channel in `GroupRepository.txTicks` (issue-24).
With `net_low_latency_enabled` (issue-29, default 0): (1) incoming UDP/NAN packets stamp
`BinaryPacket.receivedAtMs` at the socket/callback boundary (`UdpTransport` isolate,
`WifiAwarePlugin.kt`) and `TimeSync`/`ClockSync`/`SyncTelemetry` consume
that stamp instead of main-thread `DateTime.now()`, (2) client-to-host UDP (`timeSyncPing`,
`heartbeat`, `basicShow`, rejoin) sends unicast to the known host IPv4 alongside the broadcast
fallback, and (3) Android 13+ (API 33) enables NAN Instant Communication Mode on `publish`/`subscribe`.
Lock ownership: `NetworkLockService` is refcounted; Home/discovery `acquire()` = multicast lock,
the non-solo visualizer `acquire(show: true)` adds the Wi-Fi locks (`net_wifi_locks_enabled`);
`MainActivity` drops the Wi-Fi locks in onPause, retakes them in onResume, releases all in onDestroy.
With `ts2_skew_enabled` (issue-139, default 0), `TimeSync` (`lib/audio/time_sync.dart`) fits a
linear clock-drift slope (`ts2_max_skew_ppm`, default 300 ppm) via OLS over low-RTT samples in
the sliding window so `hostTime()` stays accurate across pong outages; with `native_ts_lpf_enabled`
(issue-139, default 0), `AudioReactivePlugin.kt` filters `AudioTimestamp` capture-latency readings
through a 16-sample lower-quartile ring (zero audio-thread allocations) to reject OS scheduling
jitter.
Details: work/issue-23.md, work/issue-29.md, work/issue-139.md.

### Tethering LAN & USB offline sync (issue-69)

`ConnectivityChecker.hasWifiNetwork()` accepts local tethering interfaces (`bt-pan`, `bnep*`, `rndis*`,
`usb*`, `bridge*` = an iPhone sharing its own hotspot) with RFC1918/link-local IPv4 alongside `wlan*`/`en*`/`eth*`/`ap*`, keeping cellular (`rmnet*`,
`ccmni*`, `pdp*`) excluded. `GroupRepository` fans out UDP broadcasts to both `255.255.255.255` and
the active `/24` directed subnet broadcasts (`x.y.z.255`) so tethered phones without Wi-Fi/NAN can host
and join group shows.

For offline test devices (release APKs without `run-as`), setting `outbox_keep_local=1` in the
device-only `probe_on` marker switches `SupabaseOutbox` to external app storage
(`/sdcard/Android/data/com.crowd.lightshow/files/supabase_outbox/`), and `SupabaseService.upsertShowLog()`
queues network failures in the outbox. `tools/device/usb_sync.py` pushes `probe_on` (`push-config`) and
pulls + replays `show_logs` and `supabase_outbox` in strict `<seq>` order over USB ADB (`pull-upload`).

### Non-blocking Android radio HAL & App Health Diagnostics (issue-70)

`MainActivity.kt` (`CrowdWifiLock`), `WifiAwarePlugin.kt` (`CrowdWifiAware`), and `BlePlugin.kt` (`CrowdBle`)
offload blocking Wi-Fi/NAN/Bluetooth HAL calls onto dedicated single-thread `HandlerThread`s with `Throwable`
protection, posting `MethodChannel.Result` callbacks back on `mainHandler`. `NetworkLockService`,
`WifiAwareChannel`, and `BleChannel` enforce explicit timeouts and feed `RadioCircuitBreaker` (`wifi_lock`,
`nan`, `ble`) inside `AppHealthDiagnostics` (`lib/core/app_health_diagnostics.dart`). When repeated native
stalls (`>= 400 ms` default), errors, or timeouts occur, the breaker opens for `cooldownMs` (`60 s`),
stopping `HomeScreen._autoRescan()` from repeatedly probing a dead radio HAL; `HeroBackground` likewise
pauses its gradient animation when non-visualizer `ui_degraded` frame jank is observed (kill switches:
`app_radio_breaker_enabled`, `app_home_anim_jank_guard`). Startup, Home UI frame jank, and per-probe radio
metrics are embedded into `app_sessions.report.app_health` via `SessionReport.compute`.
Adaptive discovery retries (`DiscoveryRescanSchedule`, kill switch `net_fast_discovery_enabled`, issue-72)
poll `refreshDiscovery` at 4 s for 32 s then 12 s while keeping NAN sessions intact between 16 s resubscribes,
`SetupScreen` surfaces `GroupRepository.networkWarnings`, and `BlePlugin.kt` serializes `startLocalOnlyHotspot`
and bounds per-device GATT retries.

### Cross-platform & legacy-device hotspot resilience (issue-90)

Two default-OFF dark-launch flags in `AppHealthDiagnostics` (`net_android_hotspot_join_enabled`,
`net_qr_hotspot_enabled`) harden offline and mixed Android ↔ iOS joins without disturbing passive Home discovery:
- **`net_qr_hotspot_enabled`:** When hosting offline via `LocalOnlyHotspot`, `SetupScreen` embeds validated hotspot
  credentials in the `Invite QR` URL fragment (`https://crowdapp.live/join/<CODE>#s=<ssid>&p=<passphrase>` via
  `buildCrowdJoinQrUrl` / `parseCrowdJoinPayload` in `lib/features/group_mode/join_code.dart`). Fragments never leave
  the scanner over HTTP, are excluded from `SharePlus` text links and external `app.dart` deep links, skip the 3 s
  discovery grace wait in `QRScannerScreen`, and trigger `GroupRepository.joinHotspotNetwork` in `EventInfoScreen`.
- **`net_android_hotspot_join_enabled`:** Caches passive BLE-discovered hotspot credentials in `GroupRepository`
  (`_bleHotspotByRoomId`, max 16) rather than triggering unsolicited OS Wi-Fi pickers on Home, and enables API 29+
  `ConnectivityManager.requestNetwork` (`WifiNetworkSpecifier`) in `BlePlugin.kt` (`joinNetworkApi29`, serialized on
  `workerHandler`, 20 s native / 25 s Dart timeout) solely on explicit user join, unbound by `leaveNetwork()` on
  `GroupRepository.stop()`.
- **Client-isolation diagnostics & NAN promotion:** `GroupRepository.udpRxCount` tracks received UDP packets so
  `EventInfoScreen` logs `wifi_isolated_suspect` (via `Analytics.groupJoinFailed`) when a 30 s Wi-Fi join timeout
  sees 0 UDP packets, while 6 s / 15 s resends promote to newly discovered matching NAN peers (`joinRoom`).

### Connection plan & free-Apple-ID iPhone LAN path (issue-110)

An iPhone signed with a free Apple ID (Sideloadly / `RunnerFree.entitlements`) has no Wi-Fi Aware, no
multicast and no hotspot-configuration entitlement. Without multicast iOS refuses UDP broadcast in both
directions, so the room beacon, broadcast JOIN and broadcast JOIN_ACK never arrive. Bonjour for the declared
`_crowd-sync._udp` type and UDP unicast need no entitlement.
- **`net_lan_direct_enabled`** (`AppHealthDiagnostics`, live 1; an iPhone always uses it, `di.dart`, because it
  has no other way): `GroupRepository` starts the Bonjour/NSD
  bridge itself (`WifiAwareChannel.startMdnsHost` / `startMdnsBrowse`) instead of only after a NAN publish /
  subscribe succeeded; the host adds its LAN IPv4 (`ConnectivityChecker.localLanIpv4`) to the TXT JSON as `ip`;
  `_handleMdnsRoom` uses it when the browser gives no IPv4 (`mdnsHostAddress`, private IPv4 only); Bonjour rooms are
  cached (max 16, 20 s since the last native sighting) and re-stamped on the 3 s refresh so the 8 s room TTL keeps
  them; guest→host heartbeats, pings, rejoins and code joins also go by unicast. Host→guest already unicasts.
- **iPhone side** (`WifiAwareStub.swift`): one advert, one browser, nothing else; every Wi-Fi Aware method answers
  "not there". The browser must be `.bonjourWithTXTRecord`: plain `.bonjour` never delivers the TXT record, and the
  room's id, name and address are only there. The TXT string is at most 255 bytes with its key, or Android drops it.
- **One way in per room** (`DiscoveredRoom.seenAgain`, `RoomRoute`): a host is heard on several channels at once. Name
  and colours come from the newest announcement (`v`), the address from the best way in that is not older than the
  room TTL (heard over UDP > announced over Bonjour > NAN peer > none), the latest between equals. The NAN peer is
  kept beside it (`nanPeer`) for a join that got no answer.
- **Refused packets** (`UdpTransport`): Dart closes a datagram socket after any failed send. Broadcast therefore has a
  socket of its own (any port, also listened on), an address that refuses is skipped for 3 s, and the main socket is
  reopened at once.
- **Crowds:** copies of one JOIN count once (`JoinRateLimiter.isCopy`), the broadcast JOIN_ACK is shared (one per
  250 ms), resends and rejoins wait a random moment. Over 12 guests a tick that changes the light (beat flag, byte 75)
  goes to everyone by unicast, the others take turns, 12 or a quarter per tick.
- **Host moved:** the host compares its own IPv4 with the advert every 3 s and advertises the new one; a rejoin asks at
  the old address and at the one Bonjour has now.
- **Background:** Home stops looking for rooms, but a room this phone hosts or joined stays
  (`GroupController.stopDiscovery`).
- **`ConnectionPlan`** (`lib/features/group_mode/connection_plan.dart`, pure Dart): from a `ConnectionProbe`
  (iOS?, on LAN, Android radio on, NAN available, data-path arm, may broadcast — `ConnectivityChecker.maySendBroadcast`,
  lan-direct flag) it lists the routes that can work, best first (`lanBroadcast`, `lanDirect`, `nanData`,
  `nanMessage`, `hotspot`), the `LinkTier` the setup card shows, and one `ConnFix` (`none`, `turnOnWifi`,
  `joinSameNetwork`). `SetupScreen._checkSignal` uses it in place of `linkTier()`. Transports are still all
  started in parallel; the plan decides what the person is told, not which channel carries packets.
- **`app_conn_guidance_enabled`** (default OFF): `connection_prompts.dart` shows the fix as a plain dialog (Android
  radio off → system Wi-Fi panel via `enableWifi`), Home shows "can't see other phones" for an iPhone without a LAN
  (it used to count cellular as a network and sat on "searching"), and before the first show (host Start, guest
  Connect) asks once for Do Not Disturb access (Android: `requestDndAccess`, after which `muteForVisualizer`
  enables DND itself; iOS: a tip, apps cannot set Focus). `CrowdConfirm` accepts a null cancel label for one-button
  notices.

### Careful mode (epilepsy switch)

One local switch (`carefulModeProvider`, Settings -> Comfort mode), off by default,
read when a show starts. When on: Flash stays Flash but its torch is slowed (`calm_torch.dart`,
at most one change per 2 s on a beat edge; no other effect is swapped) and
`FlashLimiter.carefulMode` tightens the screen budget to at most 2 flashes/s, >= 500 ms between
them, dL 0.05 (only ever stricter than the plain / remote limits; 2/s is Crowd's own margin under the
WCAG 2.2 SC 2.3.1 / ITU-R BT.1702 ceiling of 3/s). It is NOT passed on to other phones in a group, and telemetry does not record it.

With the switch on, the same page opens three finer options (`comfort*` prefs in `di.dart`). Nothing reads them yet, so they
show only in `DEMO_SHOWS` builds.

## 7. Privacy, GDPR Erasure & Supabase RLS (`MS-09`)

* **Strict opt-in parity:** Both `Analytics` (`Posthog().enable()` / `disable()`) and
  `SupabaseService.setTelemetryOptIn(bool)` default OFF and drop/clear background telemetry and
  `SupabaseOutbox` queues whenever `analytics_opt_in == false`. Functional reads (`dsp_config`,
  `lookup_event_public`, `validateOrgUsername`) and explicit user feedback stay active.
* **GDPR Art. 17 erasure:** `SettingsPage._requestDeletion` calls `SupabaseService.deleteAllDeviceData()`
  -> `public.delete_device_data(p_device_id)` RPC (purging Storage `show-logs` objects and all device
  rows), then wipes local `device_id`, outbox/`show_logs` files, and PostHog identity (`Analytics.resetIdentity()`).
* **RLS & append-only config:** `supabase/20261128_stage4_rls_and_gdpr.sql` revokes `anon SELECT`
  on `events`, `crash_reports`, `feedback`, `join_attempts`, and `beta_session_ratings`; scopes
  session/show-log row access via `x-crowd-device-id`; serves event previews through
  `lookup_event_public` (omitting `pin`); caps `show-logs` Storage parts at `2 MB`; and `tools/cfg_write.sh`
  appends validated rows with atomic `rollback`.
* **Release crash, permissions & signing (`MS-10`):** `CrashReporter` (`lib/core/crash_reporter.dart`,
  `sentry_flutter` EU) initializes only on opted-in release builds (`sendDefaultPii = false`, ANR +
  native crash handling enabled, immediate `Sentry.close()` on opt-out/GDPR wipe);
  `PermissionsService` requests `NEARBY_WIFI_DEVICES` + BLE without `ACCESS_FINE_LOCATION` on
  Android API 33+; `android/app/build.gradle.kts` refuses `bundleRelease` without
  `android/key.properties`; and `CrowdErrorSurface` replaces the prototype red `ErrorWidget`.
* **Group observability & monotonic telemetry (`MS-11`):** `SessionEventLogger` uses injectable
  monotonic `SessionClock.nowMs` (replacing wall-clock `DateTime.now()`), keeps
  `SessionEventLogger.protectedCapEvents` past `_maxEvents = 5000` with a per-type budget (500
  each; `beat_sample` 1500 = 4 h 10 min) — sync/lifecycle rows, `beat_sample` and the state
  changes (`calm_on/off`, `bpm_state_change`, `src_mismatch`, …; issue-95). The upload thinning
  `SupabaseService.capEvents` keeps the same set from the middle of the log and writes per-type
  `kept: {type: [kept, total]}` into its `events_downsampled` marker. Hosts share a UUIDv4 `groupSessionId` via `JoinAckCodec`
  (`lib/features/group_mode/join_ack_codec.dart`) persisted on `app_sessions.group_session_id`
  (`supabase/20261129_stage4_group_session_id.sql`).

## 8. Offline eval (`make eval`, tools/eval/README.md)

`corpus/<track>/audio.wav` → `tools/jvm-harness` (the unchanged `AudioReactivePlugin.kt` on
the JVM, via its own WAV file-run path) → `tools/eval/run_eval.dart` (unchanged
`AudioAnalyzer`, the screen's noise gate, unchanged `SwapEffect`; config applied at 700 ms
as on the phone; the `brt_env` brightness loop rebuilt from the screen's pure functions) →
event log → `tools/eval/metrics.py` against `reference.json` (beat_this + HPSS, overridable) →
`eval/score.json`, `eval/report.html`. What is modelled rather than run is listed under
"Fidelity" in the eval README. Older tools remain: `tools/native_sim.dart` (hand-written
Dart port of the Kotlin, now only a fallback), `tools/replay_show.dart` (replays without the
noise gate the screen applies), `run_golden.sh`, `run_field_trace.sh`.

## 9. Known sources of non-determinism

The colour decision runs on the **wall clock**: `SwapEffect.onAnalyzedAudio` gets
`nowMs = DateTime.now()` (`visualizer_screen.dart:2692`), not the audio frame timestamp, so the
same audio delivered with different jitter swaps at different times. Brightness uses the wall
clock too. Also: per-device learned overrides (`DspLearner`), the per-session A/B split, and a
mid-session config refresh. The audio analyzer itself is one per process
(`AudioReactiveController`, provider not autoDispose) and used to carry the previous show's config
and learned state into the next show; since issue-3 `AudioReactiveController.beginShow()` (called
in `VisualizerScreen.initState`) gives each show a new `AudioAnalyzer` when `show_fresh_analyzer`
is on, and `bpm_range_*` are per detector (were static). Still process-wide: `DspParams`, the
`clar*` globals, AbSplit, native config, and the org dash (no `beginShow`, v1 config only). Dark flag `se_audio_clock` hands the effect the frame's
timestamp instead (SPEC G10).
