# DSP modules — what each one does and whether it runs

Pipeline reference. Concrete configured values are in [DSP_CONFIG.md](DSP_CONFIG.md),
history in [CHANGELOG.md](CHANGELOG.md), dark-launch state in [ab_flags.md](ab_flags.md).

> **Incomplete, verified 2026-09-13.** The tables below were written against 1.4.7 on
> 2026-08-14 and never caught up. Thirteen modules that exist in `lib/audio/` are missing
> from them, including `color_metronome.dart` — which commits 21–25 % of all colour swaps
> and owns the cadence rate. Do not read an absence here as "does not exist"; check
> `ls lib/audio/` first. Modules known missing:
>
> `accent_profile` · `analyzed_noise_gate` · `audio_features` · `audio_reactive_bridge` ·
> `audio_reactive_controller` · `basic_show` · `basic_show_link` · `color_metronome` ·
> `onset_density_cadence` · `onset_peak_goff` · `quality_profile` · `session_clock` ·
> `simulated_audio_source`
>
> Also missing from `lib/features/visualizer/`: `flash_limiter` (WCAG guard, last step of
> the render chain, `fl_enabled`), `swap_cadence`, `visual_state_machine`, `main_beat_gate`.
>
> Filling these in is queued behind the `GridEngine` work, which will delete or absorb
> several of them — writing the rows now would document a pipeline that is about to change.

Legend for the **default** column:
- **always** — the module has no enable flag, it always runs.
- **kill switch (ON)** — enabled by default in Dart; config can only **turn it off** (`0.0`).
- **dark (OFF)** — disabled by default in Dart; config can **turn it on** (`>= 0.5`).

---

## Beat core — always running

| module | prefix | default | what it does |
|---|---|---|---|
| `beat_detector.dart` | `bd_`, `hb_fold_` | always | IOI tempo histogram (250–2000 ms, 5 ms resolution). Holds the TempoOctaveArbiter and blends with the native PLL. |
| `AudioReactivePlugin.kt` resonator bank | `nb_v2*` | always (v2 dark) | Native tempo: shipped bank = 29 candidates in 5-BPM steps, one lag each; `nb_v2` = 71 candidates in 2-BPM steps, fractional 1/2/3-period comb, kick band mixed in, winner hysteresis. Feeds the PLL, the arbiter, and (as a hint) the Dart IOI peak choice. With `trace_on` the plugin also records the microphone (`audio_<n>.pcm`, 16 kHz) for `native_sim`. |
| `beat_clock.dart` | `bc_` | always | Phase flywheel 0–1 with three states (locked / drifting / searching). P-correction, TransientGuard, GridPhaseBias. |
| `transient_guard.dart` | `tg_` | always | Requires 2 prior events with matching phase before accepting an off-beat event from the native PLL. Blocks clapping. |
| `pulse_detector.dart` | `pd_` | always | Three-stage detection: per-band energy difference, histogram of the dominant interval, tempo-phase gate. |
| `unified_beat_chain.dart` | — | always | A single FIRE / COAST / RESET chain instead of eight overlapping paths to a colour swap. |
| `adaptive_fire_lead.dart` | — | always | Closed loop: `lead = targetTotalEarlyMs + emaGoff`, clamped. Compensates the audio→visual lag. |
| `grid_flip_floor.dart` | `gs_flip_floor_enabled` | dark (OFF) | Hard 334 ms photosensitivity floor for shared-grid flips (`applyHostSwap`). Defers valid targets, cancels rapid intra-floor A→B→A flapping. |

## Adaptation to sound and device — always running

This is the layer that actually delivers "the app adapts to any sound and device".

| module | prefix | default | what it does |
|---|---|---|---|
| `auto_gain.dart` | `ag_` | always | RMS normalization with two windows (fast / long), O(1) ring buffer. Gain target from the VenueCalibrator. |
| `venue_calibrator.dart` | — | always | Automatic room profile (quiet / medium / loud) from the first ~5 s of RMS. Re-calibrates every 60 s if the ambient drifts by more than 2×. |
| `noise_floor_gate.dart` | — | always | Adaptive RMS gate: slow rise (tau 10 s), fast fall. A hold window prevents flapping mid-beat. |
| `device_threshold_normalizer.dart` | `dtn_` | always | Per-device EMA baseline of OSF and sub-bass plus a running maximum → triggers relative to the device. |
| `clarity_estimator.dart` | `clar_` | always | Clarity 0–1 = loud × tempo-reliable. `gridTrust` decays when the lock is lost. |
| `musical_section.dart` | — | always | Coarse classifier into 4 states (calm / build / drop / breakdown) from a pair of energy EMAs plus sub-bass observation. |
| `signal_memory.dart` | `sm_` | always | Sliding window of 90 frames (~2 s) of BPM and confidence. Detects steady state and suppresses the heuristic pulse path. Used in SwapEffect. |

## Never-dark / never-static safeguards

| module | prefix | default | what it does |
|---|---|---|---|
| `pipeline_watchdog.dart` | — | always | Supervisor that prevents the visual from stalling during music. |
| `textural_novelty.dart` | — | always | Streaming Foote novelty from 7 timbral features. Provides a timeline when there are no beats — beat-less takeover. |
| `visual_boredom_detector.dart` | — | always | Notices "the music changed but the visual did not". Emits a hint for a soft or forced rotation. |
| `silence_detector.dart` | — | always | Startup only: detects silence. Once sound has been heard, the overlay never shows again. |

## Colour swap discipline

| module | prefix | default | what it does |
|---|---|---|---|
| `swap_color_gate.dart` | — | always | Pure logic: absolute minimum spacing of 250 ms plus beat-relative spacing. Prevents strobing. |
| `octave_release.dart` | `bex_oct_*` | dark | Releases a held tempo (BEX hold + dwell) when BEX live and IOI agree for 8 beats on its octave; with `bex_oct_ioi_conf` releases on high-confidence unrailed IOI when BEX is unstable (16 beats or native corroboration). |
| `tempo_range_fold.dart` | `trf_enabled` | dark | Folds a published tempo outside `bpm_range_min`/`max` back inside by octaves (44 -> 88); last stage after `tjh_*`. issue-111. |
| `tempo_support_gate.dart` | `tsg_enabled` | dark | A published tempo may not jump (> `tsg_jump`) to a value only one detector reports while the current one has more detectors behind it; between `tjh_*` and `trf`. issue-115. |
| `show_clock.dart` | `shc_enabled` | dark | Basic's beat chain as one object (issue-123): BarCadence, AntiphaseGuard, four OnsetPhaseTrackers, PhaseSourceSelector, PhaseResolver, KickEdge, coast/searching bookkeeping. Basic drives it (`tickBasic`, bit-identical); with `shc_enabled` Pulse / Flash read its beat. |
| `effect_beat_grid.dart` | `egb_enabled` | dark | One steady beat for Pulse / Flash through `MusicalConductor`: a private BarCadence (Basic's `bl_*` config) reporting every flywheel beat, phase from the last heard native tick, bar anchored once. issue-117. |
| `tempo_dwell.dart` | `tdw_*` | dark | Guard on fused tempo against metrical alias flapping; `tdw_support_sources_only` ensures Leg D support checks independent sources, and `tdw_low_clar_mult` scales dwell times when clarity < 0.40. |
| `section_level.dart` | `sl_*` | dark | Section intensity per bar (raw RMS, bands 0+1, onset density vs a ~30 s baseline) → colour-jump size small/medium/large + hard cut / crossfade, changed on bar boundaries with hysteresis. Only how a swap looks, never when (+82: only palette colours A/B, OKLab blend). Host → clients in sync byte 99. Its second, stricter level track (`sl_stride`) is RETIRED since +89 — the colour RATE is `evidence_gate`'s now; the track is telemetry only. |
| `beat_presence.dart` | — | always (telemetry) | Per bar, how much of a regular beat is there: OSF edges, tempo- and grid-free period, two regular in a row. Feeds `bp_*` telemetry, `brt_env` and — per frame, as `regularEdge` / `onsetEdge` — `evidence_gate`. |
| `evidence_gate.dart` | `evidence_gate` | dark (off) | Per PREDICTED beat: was a REGULAR onset (`BeatPresence.regularEdge`) heard within ±70 ms? A hears / B filling / C no beat (stride 8, tempo held; dims only when the room is quiet, so a build-up brightens) / D quiet (silence or beat-less AND under `eg_quiet_i` — colour stands still, watchdog included). Out of C/D on `eg_return_onsets` onset gaps that agree, measured here so a new tempo never waits for the old grid. Replaces the deleted `target_gap.dart`. Telemetry `eg_a`…`eg_d`, `eg_cf`, events `eg_state`. |
| `swap_hearing_probe.dart` | — | always (telemetry) | Per BarCadence swap: was an onset heard within ±80 ms of its beat (any onset edge, and a regular one separately), the signed offset of the nearest onset within ±250 ms, and the path (`in` / `fw` / `co`). Decides nothing. Telemetry `hear`, `hear_miss`, `hoff*`. |
| `onset_phase_tracker.dart` | `bl_onset_*` | dark | Beat phase from the onsets: bands 0+1 rise folded into 16 bins at the arbiter tempo, 10-beat memory, parabolic peak, peak/mean confidence. Replaces the native PLL phase for BarCadence when on. |
| `phase_source_selector.dart` | `bl_phase_live`, `bl_pl_*` | dark (off) | Which phase drives BarCadence: the first confident onset tracker in the order bass > b01 > osf > nb (nb only while native conf ≤ 0.45), else the native PLL only while it is live (conf ≥ 0.3, tempo within 3 %), else nobody (free flywheel on the published tempo). Per-source bias. Telemetry `bl_ps`. |
| `pulse_periodicity.dart` | — | shared | OSF autocorrelation over a 10 ms ring: clarity + best lag (300–1000 ms, side-lag baseline). Used by `density_heard` and the `tc_period` voter. |
| `tempo_consensus.dart` | `tc_consensus`, `tc_tol`, `tc_agree_ms`, `tc_period`, `tc_period_min_clar`, `tc_fast_ms`, `tc_fast_clar` | dark (off) | Last word on the published tempo: when two of {native bank, Dart IOI (not railed), BEX while stable} agree ±4 % for 4 s and the published tempo does not, the pair's mean is published (BEX's held value and the dwell follow) — unless it is a metrical alias of a BEX that was stable in the last 2 s. With `tc_period` the OSF periodicity (clarity ≥ 0.5) votes too, and a pair it backs (clarity ≥ 0.5) is confirmed after 1 s instead of 4 (latched while the pair lasts). |
| `density_heard.dart` | `bl_dh_rate`, `bl_dh_rate_hi/_lo/_lo2/_hold_ms/_up_ms/_cap_ms`, `bl_dh_ev`, `bl_dh_ev3`, `bl_dh_ev2`, `bl_dh_release_ms` | dark (off); clarity measured always (telemetry) | Colour RATE level (v3, issue-18): pulse clarity = native OSF autocorrelation at the best lag 300–1000 ms minus its side lags, over 8 / 3 / 2 s → level tempo / half / bar / twoBars (graded by 8 s clarity vs `_hi` 0.45 / `_lo` 0.30 / `_lo2` 0.15; slower step only after 24 s since the last change, faster after 4 s of evidence). Reaches BarCadence only through `SwapEffect.sectionStrideOverride` (half = stride 2, bar and twoBars = 4; twoBars is a telemetry level); never a hold. While on: PulseState calm stands aside, off-grid paths held below the tempo level (wd/txm stay), grid edges count as heard, `blh` only ≥ 4 beats after the last colour change. v2 (every beat / bar / HOLD, `densityStride`) retired 2026-10-04. Logged `clar_10/50/90`, `dh` (shadow level 1/2/4/8), `dh_rate` bar event, `remote_cfg.bdhr`. |
| `heard_gate.dart` | `bl_heard`, `bl_heard_beats`, `bl_heard_dim` | dark (off) | No heard onset, no BarCadence swap: an onset (native OSF or isBeat edge) within the last 2 beats; an onset after a gap swaps at once and snaps the grid; the watchdog fires only on a heard onset; brightness dims after 2 quiet beats. |
| `antiphase_guard.dart` | `bc_antiphase`, `bc_antiphase_ratio` | dark | Tests which half of the beat the grid is on (onset of bands 0+1 at beat vs "and", 8 beats) after a (re)lock, a break or a re-seed, and adds 0 / 0.5 to the PLL phase BarCadence follows. One-shot only (the rolling mode was removed 2026-10-03, issue-17). |
| `phase_resolver.dart` | `bl_pr`, `bl_pr_ratio`, `bl_pr_hold_beats` | dark (off) | Side (0 / ½ beat) of an nb / osf leader, from a whitened sum of rises in bands 1–4 folded in an OnsetPhaseTracker; flip needs hold + histogram ratio + 5 of 8 beat votes; new leader or tempo > 3 % resets; a flip snaps phase-only. work/issue-17.md |
| `bar_cadence.dart` | `bl_` (+ `cm_bar_lock`) | dark (ON on 1.6.7) | One rule for WHEN the colour changes: a flywheel on the grid phase (period from smoothed tempo, 15 % pull per observed crossing) fires once per beat; every 1st beat below 120 BPM, every 2nd above 140, dead band keeps; bar-aligned at (re)start only. Bypasses metronome tick, chain colour and phase-guard park. |
| `onset_density_cadence.dart` | `se_density_cadence`, `se_density_alpha`, `se_density_hysteresis`, `se_density_min_dwell_ms` | dark (off) | Note-density driven colour stride adaptation: counts gated onsets per beat and walks stride 1→2→4 (Für Elise piano / guitar strumming); overrides BarCadence stride. |
| `pulse_state.dart` | `calm_enabled`, `calm_require_bass`, `calm_fast_bass`, `calm_broad_bands` | dark (off) | CONFIDENT PULSE vs NO PULSE from broadband attack periodicity; `calm_require_bass` requires low-end rise (bands 0/1) so guitar strums without kicks stay in NO PULSE. |
| `host_grid_steer.dart` | `hgs_enabled`, `hgs_max_step_ms`, `hgs_fire_lead_ms` | dark (off) | Slewed shared-grid steering for host; `hgs_fire_lead_ms` subtracts anticipation lead to eliminate display pipeline lag. |
| `adaptive_fire_lead.dart` | `afl_lag_enabled`, `afl_lag_max_ms` | dark (off) | Adaptive fire lead with feed-forward commit-lag compensation so screen swap lands on time with acoustic transients. |
| `beat_drift_monitor.dart` | `bdm_` | always | O(1) signed per-beat deviation (actual vs. predicted) via a 4-sample ring. |
| `beat_twin_detector.dart` | `btd_` | always | Separates the main beat profile from off-beat hits (snare, clapping). Allows a double swap only if the secondary one is strong enough. |
| `latency_calibration.dart` | `se_lat_cal_` | kill switch (ON) | Self-calibration via loopback: 12 tone bursts → HAL latency. Feeds `SwapEffect.calibrationLatencyLeadMs`. |

## Group mode

| module | prefix | default | what it does |
|---|---|---|---|
| `clock_sync.dart` | — | always | One-way clock offset estimate (host→client) via min-RTT over a sliding window. |
| `grid_descriptor.dart` | — | always | Wire format: host time, anchor, swap stride, palette seed, epoch. |
| `swap_scheduler.dart` | — | always | The host decides: the next swap time and palette index from the grid descriptor. Pure function. |
| `time_sync.dart` | `ts2_` | **dark (OFF)** | Two-way NTP-style synchronization. Min-RTT selection plus rate-limited slew. Backup for ClockSync. |

## Kill switches in `audio_analyzer.dart` — ENABLED by default

Important: these are **not** dark launches. They run until you explicitly turn them off with `0.0`.

| key | default | what it does |
|---|---|---|
| `aa_native_gate_enabled` | ON | Gate for the native PLL (`aa_native_gate_conf`, `aa_native_gate_clarity`). |
| `aa_bpm_src_hyst_enabled` | ON | Hysteresis when choosing the BPM source (native vs. IOI). |
| `aa_tempo_dwell_enabled` | ON | Tempo dwell safeguard — blocks jumps, has no opinion about the octave. |
| `aa_nf_adapt_enabled` | ON | Noise floor adaptation. |

## Dark launch — all of these are ALREADY ENABLED on 1.4.7

This section used to list what was still pending. On 1.4.7 only `ts2_` is pending (see Group mode).

| module | key | what it does | since |
|---|---|---|---|
| `grid_phase_bias.dart` | `bc_bias_enabled` | Integral term for persistent phase deviation: EMA goff → per-beat phase nudge. Locked only, requires a minimum sample count, freezes on stale data. | 1.3.0, lost in 1.3.1, restored in 1.3.2 |
| `grid_offset_probe.dart` | `ugoff_enabled` | Measures the grid↔music offset, independent of the effect. | Same |
| `effect_event_probe.dart` | `efx_tel_enabled` | Was a Pulse ring / Flash change heard on the beat (`hoffr*`); the screen also routes those events through the swap telemetry. | Same |
| `tempo_octave_arbiter.dart` | `toa_enabled` | Time hysteresis for octave folding (1/3, 1/2, 2/3, 1.5, 2, 3). The challenger must dominate for 8 s, then a 30 s cooldown. | 1.4.4, 2026-08-05 — BPM jumps −85 % |
| `tempo_floor_guard.dart` | `tfg_enabled` | Suppresses tempo collapse toward the lower bound during breakdowns. | 1.4.x |
| `swap_quality_monitor.dart` | `swq_enabled` | Swap quality telemetry: deviation (early / on time / late in ms) and a histogram of spacing in beats. Measurement only. | 1.4.1, 2026-07-30 |
| `beat_detector` high-band fold | `hb_fold_enabled` | Octave folding in the detector's histogram path, `hb_fold_min_frac`=0.2. | 1.4.5 |
| `half_tempo_guard.dart` | `htg_enabled` | Folds a doubled grid (≥160 BPM) in half via the parity of onset support. | 1.4.0, 2026-07-29 |

Historical note on `htg_`: it used to be disabled because at low SNR it halved a correct
grid. The cause was not the module but `htg_onset_min=0.5` being **above** the measured `osf_avg` of
0.18–0.33 — real intermediate hits were not counted. Today it is 0.45.

Rule #6 in CLAUDE.md (EVIDENCE-FIRST) replaced the old EVERY-BEAT requirement on 2026-07-29. That is why
folding a doubled grid in half is now **allowed** — it used to be forbidden, and that is exactly what
kept `hb_fold_`/`htg_` disabled.

## Octave defence — five layers, all enabled

Order from the most blunt to the most specific:

| module | key | what it defends against |
|---|---|---|
| `native_octave_guard.dart` | `noct_` | **Tempo source arbiter.** When the Dart IOI is a credible reference (not at the clamp, `conf ≥ 0.25`) and 30 consecutive frames report ~2× the native tempo, the native source loses the grid until 30 frames agree again. The latch only looks at the ×2 ratio, so a 3:2 alias does not bite. New 2026-08-14 (1.4.7) |
| `tempo_octave_arbiter.dart` | `toa_` | Octave folding with time hysteresis in the detector |
| `half_tempo_guard.dart` | `htg_` | Doubled grid above 160 BPM via onset parity |
| `beat_detector` hb_fold | `hb_fold_` | Octave in the histogram path |
| `bpm_range_min` / `_max` | — | Zeroes out out-of-range bins **before** the peak search; a peak below the bound can no longer be picked |

Why `noct_` was needed: the first four layers sit in the **detector**. Session `d3c08138` (4 h)
showed that the Dart detector was right the whole time (121–123 BPM) while the grid ran at half
whenever the arbiter picked the native source. The arbiter could not rescue itself — entry requires EMA > 0.12,
exit < 0.08, and limbo requires staleness, while a halved native tempo is confident and alive. Both thresholds
are hard-coded with no remote key, so a new build was required.

**Lesson for next time:** when `src_nat` is high **and** `dbpm/avg_bpm ≈ 2`, look at the arbiter, not the detector.

---

## Added in 1.4.0 / 1.4.1

| module | key | default | what it does |
|---|---|---|---|
| `degradation_index.dart` | `dgi_` | dark (OFF), **enabled for 1.4.0** | Continuous index 0–1 (0 = near/sharp, 1 = far/smeared) from gateSnr + OSF sharpness (p95/median) + clarity. Rate-limited change. Consumers relax thresholds proportionally; at index 0 everything is bit-identical. |
| `regime_hysteresis.dart` | `rgm_` | dark (OFF), **enabled** | Time hysteresis on the chain↔textural boundary so that conf around `kChainResetBpmConf` does not flip the regime every few frames. |
| `no_sub_bass.dart` | `nsb_` | dark (OFF), **enabled** | When sub-bass is missing (small speakers), kick evidence and downbeat accent bleed continuously onto bands[1] + flux. On a healthy device k = 0 and nothing changes. |
| `beat_anticipator.dart` | `ant_` | dark (OFF), **enabled** | Shares **only the timing edge** with Pulse and Flash, which previously fired reactively and were therefore late by the entire microphone→pixel path. Each effect has its own instance, its own gates and its own look. Flow is deliberately not wired in — it runs on the bar grid. |
| sustained tone in `unified_beat_chain.dart` | `se_sustained_grace`, `se_wd_respect_hold` | dark (OFF), **both enabled** | Loudness does not count as beat evidence if there has been no onset for N beats; a deliberate chain hold is exempt from the watchdog. Fixes "the trumpet holds a note but the colour keeps changing". |
| learner score | `learn_score_v2` | dark (OFF), **enabled** | `DspLearner` optimizes tempo stability + on-beat events instead of a score that is always 97–100 in the field. |
| relief in `beatTrigger()` | `clar_dgi_relief` | dark (0.0 = no effect), **0.30 for 1.4.1 (2026-07-30)** | The low-tier thresholds (`clar_high_clarity`, `clar_grid_trust_min`) relax proportionally with degradation — the same rule as `dgi_fire_relief` in the chain. Closes the gap where Basic still fired at a distance while Pulse and Flash went quiet. Capped at 0.6, so the threshold never drops below 0.2. **Fixed alongside this:** `clar_*` were wired only into `SwapEffect`, so Pulse/Flash sessions never received them. |

**Observational, no flag:** `src_nat` and `dart_bpm` in `beta_dsp_log` — they tell you which
estimator (native resonator or Dart IOI) commits the octave error. Both are also in the
`beta_dsp_log_append_arrays()` trigger; a field missing there gets overwritten instead of
appended on flush and ends up shifted.

---

## Sector 3 — Festival Robustness (Issue 34, Dark-launched)

| module | key | default | what it does |
|---|---|---|---|
| `acoustic_clipping_reconstructor.dart` | `acr_enabled`, `acr_*` | dark (OFF) | High SPL (110+ dB) & mic clipping: detects waveform squaring via crest factor ceiling $\le 1.18$ and peak saturation $\ge 0.98$. Expands low-frequency sub-bass flux into synthetic onset impulses so downstream beat tracking never starves during loudest festival moments. |
| `muffled_mic_compensator.dart` | `mmc_enabled`, `mmc_*` | dark (OFF) | Palm over mic or phone in pocket: detects acoustic low-pass filtering via spectral tilt $\le 0.08$ and centroid $\le 0.22$. Dynamically boosts sub-bass onset weighting ($2.2\times$) and relaxes noise gate ($0.30$) to prevent false silence. |
| `vocal_scream_gate.dart` | `vsg_enabled`, `vsg_*` | dark (OFF) | Crowd cheering & screams during breakdowns: detects mid-band vocal formant concentration (300–2500 Hz, `midRatio > 0.65`) in absence of sub-bass (< 0.12). Suppresses false vocal onsets ($0.15\times$) from perturbing IOI histogram and PLL phase. |
| `drop_recovery.dart` | `drop_rec_enabled`, `drop_rec_*` | dark (OFF) | Breakdown-to-drop transition: detects $\ge 1200$ ms calm/breakdown followed by massive sub-bass surge ($\Delta \text{sub} \ge 0.45$, $\Delta \text{rms} \ge 0.35$). Instantly snaps grid phase to 0.0 on the first drop beat with 2000 ms refractory lockout. |

---

## How the layers build on one another

Order matters; each layer assumes the one below it works.

```
sound
 └─ VenueCalibrator ─ room profile
     └─ AutoGain ─ normalizes the level
         └─ NoiseFloorGate ─ decides what counts as signal at all
             └─ DeviceThresholdNormalizer ─ device-relative thresholds
                 └─ BeatDetector + native PLL ─ tempo
                     └─ (octave defence: toa / hb_fold / htg / tfg)
                         └─ BeatClock ─ grid phase
                             └─ (alignment: bc_bias / ugoff / TransientGuard)
                                 └─ UnifiedBeatChain ─ FIRE / COAST / RESET
                                     └─ SwapColorGate + BeatTwin + BeatDrift
                                         └─ effect
```

Two safeguards run in parallel and can take over whenever the chain above has no beat:
**TexturalNovelty** (a beat-less timeline) and **VisualBoredomDetector** + **PipelineWatchdog**
(the visual must not stop).

Practical consequence with quiet or distant sound: the onset layer gives way first, not the tempo layer.
That is why low-SNR failures **look** like a wrong tempo even though the cause is lower down — exactly what
happened with `half_tempo_guard`.

## Enablement order — one lever at a time

1. ~~`swq_enabled`~~ — enabled 2026-07-30 (1.4.1). The meter everything else rests on.
2. ~~Octave defence (`toa_`, `tfg_`, `hb_fold_`, `htg_`)~~ — enabled in 1.4.0–1.4.5.
3. ~~`noct_`~~ — enabled 2026-08-14 (1.4.7). The last missing layer.
4. **Open:** `native_mic_field_dim` (distance), then float capture. Capture-source arms
   need **separate learned state per source** — the adapters are trained on raw input.
5. `ts2_` only when we tackle group mode.

**Retired 2026-07-30:** `native_superflux_enabled`. At the same loudness it halved even the
normalized OSF distribution (p95 0.42 → 0.22) without improving sharpness; `goff_sd` when locked went
100.7 → 161.6 ms, BPM jumps 0.38 → 0.67/min. Same signature as the parked v1.2.3 test — two
independent tests, so we are not repeating it. Important consequence: those four OSF thresholds
(`native_osf_beat_thresh`, `native_adaptive_osf_floor`, `htg_onset_min`, `sr_osf_gate_*`)
**did not need recalibrating** — turning it off returns the scale to the old one.

Before every step, a changelog entry: which metric, in which direction, and the revert line.

## Test gaps

No test file of their own: `beat_drift_monitor`, `beat_twin_detector`, `signal_memory`,
`silence_detector`, `musical_section`, `swap_scheduler` (only partially covered via
`swap_scheduler_test.dart`). `transient_guard` is covered indirectly via `beat_clock_test.dart`, `venue_calibrator`
via `venue_recal_test.dart`, and `pipeline_watchdog` has its own file.

`test/audio/` has 44 files (2026-08-14). Every new module gets its own — `native_octave_guard_test.dart`
has 14 tests, written to try to break the module (3:2 alias, flapping, Dart at the clamp).
