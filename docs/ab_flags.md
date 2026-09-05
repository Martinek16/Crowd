# A/B Flags & Dark-Launch Register

Single list of remote-config flags. Activation is set per `app_version` in the
`dsp_version_config` table, and since 2026-08-14 also via `dsp_config.params` (v2, JSONB, no
migration — on conflict v2 wins).

**Reading rule:** `null` in the database = use the Dart default value. **About half of the flags
default to ON**, so `null` does NOT mean "off". Enable is numeric: `>= 0.5` ⇒ ON.

**House convention:** a new module in `lib/audio/` is dark-launched with `_enabled = false`. Flags in
`visualizer_effects.dart` are mostly historical and default to `true` — there the flag is a kill
switch, not an experiment.

**Snapshot: 2026-08-14.** Live version **1.4.7** (B arm), **1.4.6** is the A arm. For the fresh state
run the query at the bottom.

---

## Explicitly set on 1.4.7

All of the below are written in the database; without a record the Dart default in the "Dart" column would apply.

| Flag | Dart | 1.4.7 | Module | What it does |
|---|---|---|---|---|
| `noct_enabled` | OFF | **1** | `native_octave_guard.dart` | Marks the native PLL as octave-wrong when 30 consecutive frames report ~2× the Dart IOI tempo, and takes the grid away from it |
| `toa_enabled` | OFF | **1** | `tempo_octave_arbiter.dart` | Time-hysteresis choice of the tempo octave |
| `htg_enabled` | OFF | **1** | `half_tempo_guard.dart` | Halves the grid above `htg_min_bpm`=160 on a weak onset |
| `hb_fold_enabled` | OFF | **1** | `beat_detector.dart` | Half-beat folding for fast tracks; `hb_fold_min_frac`=0.2 |
| `tfg_enabled` | OFF | **1** | `tempo_floor_guard.dart` | Lower tempo bound safeguard |
| `nsb_enabled` | OFF | **1** | `audio_analyzer.dart:394` | Substitutes missing sub-bass with the spectral kick ratio, `nsb_blend`=0.7 |
| `rgm_hyst_enabled` | OFF | **1** | `regime_hysteresis.dart` | Time hysteresis on the chain↔textural path boundary |
| `dgi_enabled` | OFF | **1** | `degradation_index.dart` | The degradation index loosens thresholds in proportion to signal deterioration |
| `dtn_ext_enabled` | OFF | **1** | `device_threshold_normalizer.dart` | Extended per-device threshold normalization |
| `ant_enabled` | OFF | **1** | `beat_anticipator.dart` | Early firing, `ant_lead_ms`=75 |
| `afl_lag_enabled` | OFF | **1** | `adaptive_fire_lead.dart` | Adds the measured lag between decision and colour swap to the loop, clamp `afl_lag_max_ms`=60 |
| `afl_window_frac` | 0 | **0.25** | `adaptive_fire_lead.dart` | Rejects a `goff` sample farther from the grid than a quarter of a beat — otherwise the EMA averages across both humps and lands in the valley |
| `bc_bias_enabled` | OFF | **1** | `grid_phase_bias.dart` | The integral leg closes the systematic grid-early bias |
| `ugoff_enabled` | OFF | **1** | `grid_offset_probe.dart` | `goff` measurement in the chain |
| `swq_enabled` | OFF | **1** | `swap_quality_monitor.dart` | Measures swap timing and coverage; **the only metrologically clean source of swap phase** (`off_mean`) |
| `sat_enabled` | OFF | **1** | `audio_analyzer.dart:455` | Input saturation detection, `sat_gain_mult`=0.5 |
| `vcal_recal_enabled` | OFF | **1** | `venue_calibrator.dart` | Venue recalibration during silence |
| `gs_shared_lead_enabled` | OFF | **1** | `visualizer_effects.dart:423` | In a group, clients adopt the host's lead, ±30 ms |
| `se_ucm_pulse_only` | OFF | **1** | `visualizer_effects.dart:1211` | On a grid-forced trigger holds the colour, fires the pulse only |
| `native_whitening_enabled` | OFF | **1** | native | Adaptive per-bin whitening on the native OSF |
| `native_stale_enabled` | OFF | **1** | native | Staleness detector for the native tempo |
| `se_phase_guard_enabled` | ON | **1** | `visualizer_effects.dart` | Parks the colour when the phase sits mid-beat until the next grid edge. Killed 2026-07-30 (a half-tempo grid put the real beat at phase 0.5, so the guard blocked exactly the right beats); restored 2026-08-17 once NativeOctaveGuard fixed the octave and session 3dfdf2f2 showed the predicted mid-beat smear on a correct grid |
| `native_superflux_enabled` | ON | **0** | native | See "Retired" |
| `learn_score_v2` | 0 | **1** | `dsp_learner.dart` | The learner optimizes the consistency score instead of the old one |
| `learn_score_v3` | 0 | **1** | `dsp_learner.dart` | Adds swap phase dispersion (`goff_sd` / beat) to the score; requires `learn_score_v2` |
| `se_color_anchor_downbeat` | 0 | **1** | `swap_color_gate.dart` | Colour cadence is anchored to the first beat of the bar |
| `se_wd_respect_hold` | 0 | **1** | `visualizer_effects.dart:373` | A deliberate chain hold silences watchdog rescue |
| `aa_railed_ioi_guard` | 0 | **0** | `audio_analyzer.dart` | On a railed histogram hands the grid to the native source. Recorded as 0 = deliberately disabled |
| `se_pulse_saturate` | 0 | **0** | `visualizer_effects.dart:1287` | The pulse would consume HSV headroom instead of blending towards white. Tested, left disabled |
| `native_mic_src` | 0 | **0** | native | Capture source order. 1 = VOICE_RECOGNITION is a **killed arm** (Samsung AGC) |
| `native_mic_field_dim` | 0 | **0** | native | Android "mic zoom", −1 wide … 1 zoom. Next arm for distance |
| `se_pulse_warmup_floor` | 1.0 | **0.4** | `visualizer_effects.dart` | Brightness pulse at 40 % amplitude while the grid is untrusted, continuously back to 100 % at `bpmConfidence` 0.28. Rendering only — no metric may move |
| `se_color_anchor_fold_ms` | 0 | **380** | `visualizer_effects.dart` | The floor of the anchored stride drops from 2 to 1 as long as the beat is ≥ 380 ms (≤ 158 BPM). Always paired with `se_color_fold_min_ms` at the same value — otherwise the two limits multiply |
| `se_color_fold_min_ms` | 0 | **380** | `swap_color_gate.dart` | The colour interval never drops below 380 ms, regardless of the grid octave. Inactive on older builds (the hard floor of 2 beats it) |

Non-boolean values (`se_weak_grace_beats`, `se_lead_target_early_ms`, `bpm_range_min` …) are in
[DSP_CONFIG.md](DSP_CONFIG.md); that file also holds the full list of 94 keys for version 1.4.7.

## NULL in the database, but **default ON** — these run even though they are not in the table

The most common source of misreading the table. All of the below are `null` on 1.4.7 and **are working**.

| Flag | Where the default lives | What it does |
|---|---|---|
| `grid_sync_enabled` | `visualizer_screen.dart:314` | SP2 shared beat grid, the host drives the swaps. Inverted on purpose — the code must be reachable |
| `se_unified_chain_enabled` | `visualizer_effects.dart:329` | Unified FIRE/COAST/RESET chain; while it runs it is the **only** authority over swaps |
| `se_watchdog_enabled` | `visualizer_effects.dart:364` | NEVER-FREEZE safeguard, `se_watchdog_max_hold_ms`=4500 |
| `se_textural_novelty_enabled` | `visualizer_effects.dart:346` | Textural takeover in beat-less passages |
| `se_beatless_lowconf_enabled` | `visualizer_effects.dart:368` | The "drifting with low conf" regime reroutes to the textural path |
| `se_grid_quant_enabled` | `visualizer_effects.dart:1106` | Swap limiter tied to the beat (`se_grid_quant_min_ms`=600) — without it the cadence would be a flat 330 ms |
| `se_min_gap_enabled` | `visualizer_effects.dart` | Perceptual minimum gap (`se_min_gap_ms`=550) |
| `se_color_min_gap_enabled` | `visualizer_effects.dart:469` | Tempo-relative minimum colour gap (`se_color_min_gap_frac`=0.9) |
| `se_color_stride_enabled` | `visualizer_effects.dart:460` | "Every N beats" cadence |
| `se_stride_enabled` | `visualizer_effects.dart:826` | Colour offset pattern across beats |
| `se_groove_enabled` | `visualizer_effects.dart:770` | Flywheel swaps when the OSF is quiet |
| `se_energy_pulse_enabled` | `visualizer_effects.dart:571` | Energy-driven colour transitions in beat-less passages |
| `se_rms_gate_enabled` | `visualizer_effects.dart:501` | Adaptive silence gate instead of a fixed threshold |
| `se_v2_rescue_enabled` | `visualizer_effects.dart:860` | Rescue path at low BPM |
| `se_lead_auto_enabled` | `visualizer_effects.dart:401` | Closed loop for the lead (`AdaptiveFireLead`); without it a fixed 40 ms applies |
| `se_lat_cal_enabled` | `visualizer_effects.dart:409` | Loopback calibration of device latency |
| `clar_enabled` | `visualizer_effects.dart:39` | Clarity gating in `beatTrigger()`, `clar_dgi_relief`=0.30 |
| `dtn_enabled` | `visualizer_effects.dart:703` | Device-normalized thresholds instead of absolute constants |
| `aa_bpm_src_hyst_enabled` | `audio_analyzer.dart:513` | Schmitt hysteresis of the tempo source arbiter. **There is no remote key here for the 0.12/0.08 thresholds** — which is why a new build was needed for `NativeOctaveGuard` |
| `aa_tempo_dwell_enabled` | `audio_analyzer.dart:547` | A BPM change must persist before it propagates further |
| `aa_native_gate_enabled` | `audio_analyzer.dart:593` | Gate for the native onset in the analyzer |
| `aa_nf_adapt_enabled` | `audio_analyzer.dart:491` | Adaptive noise floor, learned from quiet passages |
| `native_band_norm_enabled` | `dsp_params.dart:768` | Per-band normalization on the native side |
| `native_octave_fix_enabled` | `dsp_params.dart:673` | Octave demotion on the native resonator (alternation-based) |
| `native_adaptive_osf_enabled` | `dsp_params.dart:712` | Adaptive onset threshold on the native side |
| `native_ts_comp_enabled` | `dsp_params.dart:698` | `AudioTimestamp` latency compensation |
| `brand_enabled` | `visualizer_screen.dart:143` | Brand overlay and metadata |
| `telemetry_heavy_enabled` | `beta_telemetry_service.dart:417` | Heavy telemetry (breakdowns, OSF details) |

## NULL in the database and **default OFF** — these do not run

| Flag | Where the default lives | Why it is not enabled yet |
|---|---|---|
| `ts2_enabled` | `time_sync.dart:45` | Two-way (NTP) clock sync in a group. Has not been measured since group mode was reworked |
| `clar_icon_enabled` | `visualizer_screen.dart` | Audio quality coaching icon. Read outside the registry, thresholds `clar_icon_good`=0.6 / `clar_icon_bad`=0.3 |
| `se_locked_free_run_enabled` | `visualizer_effects.dart` | Predictive free run in the locked state |

## Retired (tested, failed, we do not repeat it)

| Flag | Where tested | Why it failed |
|---|---|---|
| `native_superflux_enabled` | 1.2.3 (parked), 1.4.1 (2026-07-29) | At the same loudness it halves the normalized OSF distribution (p95 0.42 → 0.22) with no gain in sharpness; `goff_sd` locked 100.7 → 161.6 ms, BPM jumps 0.38 → 0.67/min, `good_ratio` 0.43 → 0.335. Same signature in two independent tests. Android-only key; iOS never read it |
| `native_mic_src=1` (VOICE_RECOGNITION) | 1.4.5, 2026-08-06 | Samsung AGC: input −7.7 dBFS and compressed, AutoGain and threshold railed, ~5 min of dead visuals. The adapters are trained on raw input, so source arms need separate learned state |
| `afl_lag_max_ms` raise | 1.4.5 | Rejected, stayed at 60 |
| `se_ucm_pulse_only=0` | 1.4.1, 2026-07-30 | Revert; on 1.4.7 it is 1 again |

## Dead keys — the column exists, the reader does not

| Key | 1.4.7 | State |
|---|---|---|
| `se_warmup_hold_color` | 0 | Code removed 2026-08-14 ("retire warm-up hold and settle window"). The database record now has no effect |
| `se_warmup_settle_ms` | 0 | Same |

Check: `grep -rn "se_warmup_hold_color" lib` returns nothing.

---

## Fresh state from the database

Prod is `imnamasuyayjhpnujrdj`; beta (`opgnspbhyatctxbtwpkx`) is paused and not used.

All non-NULL flags of the selected version:

```sql
select e.key, e.value::text
from public.dsp_version_config t, jsonb_each(to_jsonb(t)) e
where t.app_version = '1.4.7'
  and e.value <> 'null'::jsonb
  and e.key like '%enabled%'
order by e.key;
```

Difference between the A and B arms:

```sql
with x as (
  select t.app_version, e.key, e.value::text as v
  from public.dsp_version_config t, jsonb_each(to_jsonb(t)) e
  where t.app_version in ('1.4.6','1.4.7')
    and e.key not in ('app_version','first_seen_at','notes')
)
select key,
  max(v) filter (where app_version='1.4.6') as a,
  max(v) filter (where app_version='1.4.7') as b
from x group by key
having max(v) filter (where app_version='1.4.6')
   is distinct from max(v) filter (where app_version='1.4.7')
order by key;
```

Active v2 rows:

```sql
select id, min_app_version, rollout_pct, params, note
from public.dsp_config where active order by id desc;
```
