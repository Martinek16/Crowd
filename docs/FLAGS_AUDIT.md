# FLAGS_AUDIT — every `dsp_version_config` column, classified

> **Since 2026-09-30 the live config is one table:** `dsp_config` row 10 carries the
> complete merged config below (+ `cfg_source_v2_only`), and `dsp_version_config` is
> frozen. The classification still holds key by key; "the row" below now means that v2 row.

Snapshot **2026-09-30**. Code: worktree `crowd_merge`, branch `feat/ui-redesign-plus-audio`, `515c52d` (1.6.7+102). Database: prod `imnamasuyayjhpnujrdj`, read-only (anon REST). Nothing was deleted or changed.

## What "live" means here

The phone builds its config from **two tables**, merged in `visualizer_screen.dart:1147` (`{...dsp_version_config row, ...dsp_config v2 params}` — v2 wins):

1. `dsp_version_config` row `app_version = 1.6.7` (185 of 504 columns non-NULL). The newest sessions in `app_sessions` report `1.6.7` (last one 2026-09-29 19:01 UTC).
2. `dsp_config` v2, newest active row whose `min_app_version <= 1.6.7` — row **id 8**: `{"bl_heard": 1, "tc_period": 1, "tc_consensus": 1, "bl_phase_live": 1, "bpm_range_min": 80, "evidence_gate": 0}`. `dsp_config` has 8 rows (owner, service access); the anon key sees the 2 active ones. Row id 1 (`bpm_range_min 80`, min 1.4.7) is shadowed by id 8. Phase 3 makes one table the single source of truth.

A NULL column means the Dart default in the reading module applies. For boolean flags the Dart default was extracted from the field initialiser; for numeric keys the default is not listed (it lives next to the `applyRemoteConfig` line in the module, see `docs/DSP_CONFIG.md`).

## Classes

| class | meaning | count |
|---|---|---|
| **ACTIVE** | code reads it and the live config sets it, or it is a flag that is effectively ON | 180 |
| **DEFAULT** | code reads it, live config leaves it NULL → the Dart default runs | 240 |
| **DISABLED** | flag, effectively OFF now, but ON in some earlier row (a retired arm) or a pulled kill switch | 4 |
| **NEVER-ENABLED** | flag, Dart default OFF, never ≥ 0.5 in any of the 24 rows nor in v2 | 23 |
| **DEAD** | no code in lib/, android/, ios/ reads the value | 54 |
| **META** | row bookkeeping (`app_version`, `first_seen_at`, `notes`) | 3 |

Plus **31** ACTIVE/DEFAULT keys marked *inert* because their parent flag is off (they are read, but by a module that does not run), and **319** columns that are NULL in all 24 rows.

**Duplicate** is a tag, not a class — a key can be ACTIVE *and* part of a mechanism another mechanism already covers. Tags in the `dup` column:

| tag | overlapping mechanism | keys |
|---|---|---|
| **T** | Tempo publication. Up to 12 stages overwrite the same `effectiveBpm` in sequence in `AudioAnalyzer.analyze` (source arbiter + native octave guard → BEX takeover → half-tempo fold → dwell + floor guard → octave release → bank veto → bp_tempo_hold → tc_consensus), plus toa/hb_fold inside BeatDetector. With `bex_tempo_src = 1` the arbiter's answer is overwritten as soon as BEX was stable once, so `aa_bpm_src_hyst_*` / `noct_*` only decide the first seconds of a session. | 61 |
| **C** | Colour cadence of the pre-BarCadence stack (UnifiedBeatChain colour stride, ColorMetronome stride, phase-guard park, parity, fold, anchor). With `cm_bar_lock = 1` BarCadence returns early whenever the clock is in scope or coasting; these rules only run when it is not. `swap_hearing_probe.dart` header: path `bl` = 99.6 % of swaps on 2b6e9cd5 / 858272d3. | 60 |
| **P** | "Is a pulse heard?" — at least six detectors answer it independently: evidence_gate, bl_heard, bl_density_heard (retired; `bl_dh_rate` since 2026-10-04), the chain's weak/sustained/forced grace, the beat-less regime (regime hysteresis + textural novelty), AcousticEvidence silence, the RMS gate. | 27 |
| **B** | Brightness. Panel brightness has three writers (legacy energy LPF + drop boost, `brt_stepped`, `brt_env`), multiplied by the evidence-gate and bl_heard dims; the in-canvas white pulse (`se_pulse_gain`, `se_hold_pulse`, `pulse_cap`, `se_pulse_saturate`) is a fourth, and is at gain 0 live. | 17 |
| **F** | Which phase BarCadence follows: native PLL, onset phase tracker, phase-source selector, two anti-phase testers, unified clock. | 7 |
| **L** | Alignment against `goff`: adaptive fire lead, lead target, pre-schedule, latency calibration, shared group lead, grid phase bias, ugoff probe, onset-peak goff. (Earlier field analysis: goff tracks `avg_thresh`, r = −0.707, so these may be steering on a detector-threshold artefact.) | 27 |
| **G** | GridEngine: runs in shadow beside the live path and draws nothing (`grid_shadow`); `grid_engine.dart` header says PARTIAL IMPLEMENTATION. | 12 |
| **S** | Group clock offset: one-way `ClockSync` (live) vs two-way `TimeSync` (`ts2_*`, off). | 8 |

## Findings worth a decision (nothing changed)

1. **`se_min_gap_ms = 550` is set live and read by nothing.** The only reference is the telemetry echo `'mgp': cfgNum('se_min_gap_ms')` (`visualizer_screen.dart:1307`). Anyone reading the row believes a 550 ms colour floor is in force.
2. **The live config is split across two tables.** Four behaviour flags that are ON for 1.6.7 (`bl_heard`, `bl_phase_live`, `tc_consensus`, `tc_period`) exist only in `dsp_config.params`; `dsp_version_config` has no column for them. A `select` on the version row does not show what runs. A third channel, `remote_config` (key/value, read at startup), is empty (0 rows, owner-verified with service access). A fourth, the beat-probe marker file, is debug-only.
3. **77 keys are read by code but have no column** (table at the end). They can only be switched through `dsp_config` v2. `supabase/20260928_bph_v2.sql` and `supabase/20260926_nb_v2.sql` exist as files, but `bph_*` and `nat_salience_*` are not columns in prod — the migrations were not applied (or were applied to v2 only). Owner, 2026-09-30: do **not** apply them; they are cleanup candidates.
4. **54 columns are dead**: 33 have no reference anywhere (`bc_antiphase_rolling` since issue-17, 2026-10-03), 20 are registered in `DspParams` whose value no module reads (e.g. `se_groove_*`, `se_flywheel_*`, `vs_*`, `ps_max_ms`), 1 is echo-only (`se_min_gap_ms`). `grid_enabled` is set to 0 on all 24 rows and nothing reads it.
5. **`se_pulse_gain = 0` on the live row** makes the whole in-canvas beat-pulse path invisible — `_commitUnifiedPulse`, `se_hold_pulse`, `pulse_cap`, `se_pulse_saturate`, `se_pulse_warmup_floor` all still run and log, but paint nothing. Janitor candidate together with `se_min_gap_ms` (owner, 2026-09-30); not deleted yet.
6. **`se_phase_guard_enabled` has an A/B split** (`ab_split`, NULL live) that can overwrite the row value per session (`visualizer_screen.dart:1171`). With `ab_split` NULL the row value (1) runs.
7. **319 columns are NULL on every one of the 24 rows** — they have never carried a value; their only effect is the Dart default.

## Method and limits

* Read = the column name appears as a quoted literal on a non-comment line in `lib/`, `android/app/src/main`, or `ios/Runner`, inside a read expression (`cfg['k']`, `fin('k')`, `args["k"]`, `cfgBool(cfg, 'k')` …), or its `DspParams` field is used outside the registry. Keys built dynamically would be missed; none were found (`startsWith` / string interpolation search).
* Flag defaults were read from the initialiser of the field the flag assigns; spot-checked by hand for the ambiguous ones. A handful of numeric keys that sit on the same line as a flag were excluded.
* "Inert" follows a fixed parent table (e.g. `ts2_*` → `ts2_enabled`); it does not trace every call path. "Duplicate" tags are by mechanism, from reading `AudioAnalyzer.analyze` and `SwapEffect.onAnalyzedAudio`, not measured — Phase 5 should confirm each with `make eval`.
* History covers the 24 prod rows and the 2 v2 rows only. The paused beta project (`opgnspbhyatctxbtwpkx`) held the earlier A/B arms — e.g. `native_superflux_enabled` was on there and retired 2026-07-30 — so NEVER-ENABLED means never on prod, not never tried. `docs/ab_flags.md` → Retired has the rest.
* Reproduce: the scripts used live in the session scratchpad, not in the repo; the queries are `GET /rest/v1/dsp_version_config?select=*` and `GET /rest/v1/dsp_config?select=*`.

## All columns

`value` = effective live value (row 1.6.7, or v2 where noted). Empty = NULL.

### `aa_*` (24)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `aa_beat_conf_min` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_beat_intensity_fallback_floor` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_beat_intensity_floor` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_beat_intensity_halflife_ms` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_bpm_src_hyst_enabled` | ACTIVE |  | T | audio_analyzer | on (Dart default) |
| `aa_dwell_bypass_conf` | ACTIVE | 0.95 | T | audio_analyzer, tempo_dwell | set |
| `aa_energy_attack` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_energy_release` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_native_gate_clarity` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_native_gate_conf` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_native_gate_enabled` | ACTIVE |  |  | audio_analyzer | on (Dart default) |
| `aa_nf_abs_min` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_nf_adapt_enabled` | ACTIVE |  |  | audio_analyzer | on (Dart default) |
| `aa_nf_floor_mult` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_ng_knee` | ACTIVE | 0.6 |  | audio_analyzer | set |
| `aa_ng_slope` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_peak_release_per_sec` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_phase_int_conf` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_pulse_win_hi` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_pulse_win_lo` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_pulse_win_mid` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_railed_ioi_guard` | DISABLED | 0 | T | audio_analyzer | off, was on in an earlier row |
| `aa_sub_bass_boost` | DEFAULT |  |  | audio_analyzer | Dart default |
| `aa_tempo_dwell_enabled` | ACTIVE |  | T | audio_analyzer, tempo_dwell | on (Dart default) |

### `ab_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ab_split` | DEFAULT |  |  | visualizer_screen | Dart default |

### `ae_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ae_masked_multiplier` | DEFAULT |  | P | acoustic_evidence | Dart default |
| `ae_presence_thresh` | DEFAULT |  | P | acoustic_evidence | Dart default |
| `ae_silence_thresh` | DEFAULT |  | P | acoustic_evidence | Dart default |

### `afl_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `afl_lag_enabled` | ACTIVE | 1 | L | visualizer_effects | on (set) |
| `afl_lag_max_ms` | ACTIVE | 25 | L | visualizer_effects | set |
| `afl_min_lead_ms` | DEFAULT |  | L | visualizer_effects | Dart default |
| `afl_slow_alpha` | ACTIVE | 0.005 | L | visualizer_effects | set |
| `afl_window_frac` | ACTIVE | 0.18 | L | visualizer_effects | set |

### `ag_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ag_attack` | DEFAULT |  |  | auto_gain | Dart default |
| `ag_max_change` | DEFAULT |  |  | auto_gain | Dart default |
| `ag_peak_clip` | DEFAULT |  |  | auto_gain | Dart default |
| `ag_release` | DEFAULT |  |  | auto_gain | Dart default |

### `ant_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ant_echo_margin_ms` | ACTIVE | 45 |  | beat_anticipator | set |
| `ant_enabled` | ACTIVE | 1 |  | beat_anticipator | on (set) |
| `ant_lead_ms` | ACTIVE | 75 |  | beat_anticipator | set |
| `ant_min_gap_ms` | ACTIVE | 120 |  | beat_anticipator | set |

### `ap_*` (7)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ap_alpha` | DEFAULT |  | C | accent_profile | Dart default |
| `ap_enabled` | ACTIVE | 1 | C | accent_profile | on (set) |
| `ap_hold_ms` | DEFAULT |  | C | accent_profile | Dart default |
| `ap_max_slot_gap_ms` | DEFAULT |  | C | accent_profile | Dart default |
| `ap_min_beats` | DEFAULT |  | C | accent_profile | Dart default |
| `ap_min_contrast` | DEFAULT |  | C | accent_profile | Dart default |
| `ap_switch_margin` | DEFAULT |  | C | accent_profile | Dart default |

### `app_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `app_version` | META | 1.6.7 |  |  |  |

### `atk_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `atk_decay_frac` | ACTIVE | 0.5 | G | attack_detector | set; inert: `atk_enabled` is off |
| `atk_enabled` | NEVER-ENABLED | 0 | G | attack_detector | off |
| `atk_floor` | ACTIVE | 0.25 | G | attack_detector | set; inert: `atk_enabled` is off |
| `atk_median_mult` | ACTIVE | 1.6 | G | attack_detector | set; inert: `atk_enabled` is off |

### `bank_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bank_veto` | NEVER-ENABLED |  | T | bank_veto | off |
| `bank_veto_min_conf` | DEFAULT |  | T | bank_veto | Dart default; inert: `bank_veto` is off |
| `bank_veto_stable_ms` | DEFAULT |  | T | bank_veto | Dart default; inert: `bank_veto` is off |

### `bc_*` (49)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bc_accent_alpha` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_accent_margin` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_accent_stable_bars` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_antiphase` | ACTIVE | 1 | F | antiphase_guard | on (set) |
| `bc_antiphase_ratio` | DEFAULT |  | F | antiphase_guard | Dart default |
| `bc_antiphase_rolling` | DEAD |  | F |  | no reference in lib/, android/, ios/ (rolling mode removed 2026-10-03, issue-17) |
| `bc_bias_ema_alpha` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_bias_enabled` | ACTIVE | 1 | L | grid_phase_bias | on (set) |
| `bc_bias_gain` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_bias_max_ms` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_bias_max_step_ms` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_bias_min_samples` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_bias_stale_ms` | DEFAULT |  | L | grid_phase_bias | Dart default |
| `bc_blend_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_blend_locked` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_blend_searching` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_bpm_max` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_bpm_min` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_confirm_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_confirm_onset` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_confirm_searching` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_consensus_agree_bpm` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_consensus_boost` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_consensus_disagree_bpm` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_consensus_min_conf` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_consensus_suppress` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_corr_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_corr_locked` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_corr_searching` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_downbeat_anchor` | ACTIVE |  |  | beat_clock | on (Dart default) |
| `bc_fast_relock_conf` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_locked_corr_disagree` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_miss_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_miss_locked` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_octave_min_conf` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_onset_thresh_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_onset_thresh_locked` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_onset_thresh_searching` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_refractory_pct` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_same_tempo_prior` | NEVER-ENABLED |  |  | beat_clock | off |
| `bc_soft_confirm_delta` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_soft_miss_bonus` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_steer_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_steer_locked` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_steer_searching` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_velocity_alpha` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_warmup_confirm_drifting` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_warmup_ms` | DEFAULT |  |  | beat_clock | Dart default |
| `bc_warmup_music_anchored` | ACTIVE | 1 |  | beat_clock | on (set) |

### `bd_*` (8)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bd_adaptive_ceiling` | ACTIVE | 0.46 |  | beat_detector | set |
| `bd_emit_arm_conf` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_emit_disarm_conf` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_env_gate` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_mem_match_tol` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_onset_gap_frac` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_snap_conf_floor` | DEFAULT |  |  | beat_detector | Dart default |
| `bd_snap_confirm_windows` | DEFAULT |  |  | beat_detector | Dart default |

### `bdm_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bdm_lock_loss_ms` | DEFAULT |  |  | beat_drift_monitor | Dart default |
| `bdm_min_samples` | DEFAULT |  |  | beat_drift_monitor | Dart default |
| `bdm_nudge_ms` | DEFAULT |  |  | beat_drift_monitor | Dart default |

### `bex_*` (12)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bex_enabled` | ACTIVE | 1 | T | beat_explanation | on (set) |
| `bex_min_events` | ACTIVE | 4 | T | beat_explanation | set |
| `bex_oct_beats` | DEFAULT |  | T | octave_release | Dart default |
| `bex_oct_release` | ACTIVE | 1 | T | octave_release | on (set) |
| `bex_score_floor` | ACTIVE | 0.55 | T | beat_explanation | set |
| `bex_sigma` | ACTIVE | 1.1 | T | beat_explanation | set |
| `bex_stable_n` | ACTIVE | 8 | T | beat_explanation | set |
| `bex_stable_tol` | ACTIVE | 0.02 | T | beat_explanation | set |
| `bex_tempo_src` | ACTIVE | 1 | T | audio_analyzer | on (set) |
| `bex_tol_div` | ACTIVE | 12 | T | beat_explanation | set |
| `bex_weighted` | ACTIVE | 1 | T | beat_explanation | on (set) |
| `bex_window_ms` | ACTIVE | 8000 | T | beat_explanation | set |

### `bl_*` (27)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bl_acq_beats` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_acq_phase_gain` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_acq_tempo_alpha` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_coast_ms` | ACTIVE | 8000 |  | bar_cadence | set |
| `bl_fast_bpm` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_freq_gain` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_grid_gain_kick` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_hold_ms` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_octave_stride` | DARK | 0 |  | bar_cadence | issue-137: octave flip = stride 2↔4 / 2↔1, no re-seed |
| `bl_jump_beats` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_jump_min_conf` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_jump_pct` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_kick_gain` | ACTIVE | 0 |  | bar_cadence | set |
| `bl_kick_thresh` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_kick_window` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_onset_band` | DEFAULT |  | F | onset_phase_tracker | Dart default; inert: `bl_onset_phase` is off |
| `bl_onset_conf_min` | DEFAULT |  | F | onset_phase_tracker | Dart default; inert: `bl_onset_phase` is off |
| `bl_onset_mem_beats` | DEFAULT |  | F | onset_phase_tracker | Dart default; inert: `bl_onset_phase` is off |
| `bl_onset_phase` | NEVER-ENABLED |  | F | onset_phase_tracker | off |
| `bl_phase_gain` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_slow_bpm` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_src_consistency` | NEVER-ENABLED |  |  | bar_cadence | off |
| `bl_src_tol` | DEFAULT |  |  | bar_cadence | Dart default; inert: `bl_src_consistency` is off |
| `bl_steady_gain` | ACTIVE | 1 |  | bar_cadence | on (set) |
| `bl_steady_phase_gain` | DEFAULT |  |  | bar_cadence | Dart default |
| `bl_stride_per_song` | NEVER-ENABLED |  |  | bar_cadence | off |
| `bl_stride_split` | DEFAULT |  |  | bar_cadence | Dart default; inert: `bl_stride_per_song` is off |

### `bp_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bp_hold_bars` | DEFAULT |  | T | bp_tempo_hold | Dart default |
| `bp_hold_low` | DEFAULT |  | T | bp_tempo_hold | Dart default |
| `bp_tempo_hold` | ACTIVE | 1 | T | bp_tempo_hold | on (set) |

### `bpm_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `bpm_decay_default` | ACTIVE | 0.94 |  | audio_analyzer | set |
| `bpm_max_missed` | ACTIVE | 6 |  | audio_analyzer | set |
| `bpm_range_max` | ACTIVE | 192 |  | beat_detector | set |
| `bpm_range_min` | ACTIVE | 80 |  | beat_detector | set; value from dsp_config v2 |
| `bpm_smoothing` | DEAD | 0.8 |  |  | no reference in lib/, android/, ios/ |

### `brand_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `brand_amplitude` | DEFAULT |  |  | visualizer_screen | Dart default |
| `brand_enabled` | DISABLED | 0 |  | visualizer_screen | kill switch pulled (Dart default on) |

### `brt_*` (12)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `brt_decay_depth` | DEFAULT | 0.30 | B | brightness_breathing | hold decay depth fraction |
| `brt_decay_enabled` | DEFAULT | 0 | B | brightness_breathing | dynamic breathing hold-dimming (Issue 59) |
| `brt_decay_tau_ms` | DEFAULT | 2500 | B | brightness_breathing | hold decay time constant ms |
| `brt_dwell_ms` | ACTIVE | 12000 | B | brightness_steps | set; inert: `brt_stepped` is off |
| `brt_env` | ACTIVE | 1 | B | visualizer_screen | on (set) |
| `brt_hysteresis` | ACTIVE | 0.08 | B | brightness_steps | set; inert: `brt_stepped` is off |
| `brt_max_step` | NEVER-ENABLED | 0 | B | brightness_steps | issue-92: cap per auto write (0 = off) |
| `brt_level_low` | ACTIVE | 0.35 | B | brightness_steps | set; inert: `brt_stepped` is off |
| `brt_levels` | ACTIVE | 4 | B | brightness_steps | set; inert: `brt_stepped` is off |
| `brt_ramp_ms` | ACTIVE | 3000 | B | brightness_steps | set; inert: `brt_stepped` is off |
| `brt_stepped` | NEVER-ENABLED | 0 | B | brightness_steps | off |
| `brt_write_eps` | ACTIVE | 0.005 | B | brightness_steps | set |

### `btd_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `btd_ioi_tol` | DEFAULT |  | C | beat_twin_detector | Dart default |
| `btd_loud_tol` | DEFAULT |  | C | beat_twin_detector | Dart default |
| `btd_min_main` | DEFAULT |  | C | beat_twin_detector | Dart default |
| `btd_min_side` | DEFAULT |  | C | beat_twin_detector | Dart default |
| `btd_warmup_allow` | ACTIVE |  | C | beat_twin_detector | on (Dart default) |

### `clar_*` (10)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `clar_dgi_relief` | ACTIVE | 0.3 |  | visualizer_effects | set |
| `clar_enabled` | ACTIVE |  |  | visualizer_effects | on (Dart default) |
| `clar_grid_trust_decay_ms` | DEFAULT |  |  | audio_analyzer | Dart default |
| `clar_grid_trust_min` | DEFAULT |  |  | visualizer_effects | Dart default |
| `clar_high_clarity` | DEFAULT |  |  | visualizer_effects | Dart default |
| `clar_icon_bad` | DEFAULT |  |  | visualizer_screen | Dart default; inert: `clar_icon_enabled` is off |
| `clar_icon_enabled` | NEVER-ENABLED |  |  | visualizer_screen | off |
| `clar_icon_good` | DEFAULT |  |  | visualizer_screen | Dart default; inert: `clar_icon_enabled` is off |
| `clar_loud_snr` | DEFAULT |  |  | visualizer_effects | Dart default |
| `clar_quiet_snr` | DEFAULT |  |  | visualizer_effects | Dart default |

### `cm_*` (15)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `cm_accent` | NEVER-ENABLED |  | C | color_metronome | off |
| `cm_bar_lock` | ACTIVE | 1 |  | visualizer_effects | on (set) |
| `cm_break_stride` | ACTIVE | 1 | C | color_metronome | set |
| `cm_burst_ms` | DEFAULT |  | C | color_metronome | Dart default |
| `cm_drifting` | ACTIVE | 1 |  | visualizer_effects | on (set) |
| `cm_drop_break` | ACTIVE |  | C | color_metronome | on (Dart default) |
| `cm_enabled` | ACTIVE | 1 |  | color_metronome | on (set) |
| `cm_min_conf` | DEFAULT |  |  | color_metronome | Dart default |
| `cm_min_gap_frac` | ACTIVE | 0.75 | C | color_metronome | set |
| `cm_quiet_gain_knee` | DEFAULT |  | C | color_metronome | Dart default |
| `cm_slow_ms` | DEFAULT |  | C | color_metronome | Dart default |
| `cm_stride_hold_ms` | DEFAULT |  | C | color_metronome | Dart default |
| `cm_stride_two` | NEVER-ENABLED |  | C | color_metronome | off |
| `cm_target_ms` | ACTIVE | 1100 | C | color_metronome | set |
| `cm_weak_osf_knee` | ACTIVE | 0.5 | C | color_metronome | set |

### `conf_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `conf_accept` | DEFAULT |  |  | audio_analyzer | Dart default |

### `dgi_*` (8)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `dgi_enabled` | ACTIVE | 1 |  | degradation_index | on (set) |
| `dgi_fire_relief` | ACTIVE | 0.3 |  | visualizer_effects | set |
| `dgi_max_step_per_s` | ACTIVE | 0.25 |  | degradation_index | set |
| `dgi_native_relief` | ACTIVE | 0.3 |  | audio_analyzer | set |
| `dgi_onset_relief` | ACTIVE | 0.12 |  | audio_analyzer | set |
| `dgi_w_clar` | ACTIVE | 1 |  | degradation_index | set |
| `dgi_w_sharp` | ACTIVE | 1 |  | degradation_index | set |
| `dgi_w_snr` | ACTIVE | 1 |  | degradation_index | set |

### `dtn_*` (10)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `dtn_clar_floor` | ACTIVE | 0.25 |  | device_threshold_normalizer | set |
| `dtn_clar_percentile` | ACTIVE | 0.85 |  | device_threshold_normalizer | set |
| `dtn_conf_floor` | ACTIVE | 0.08 |  | device_threshold_normalizer | set |
| `dtn_conf_percentile` | ACTIVE | 0.85 |  | device_threshold_normalizer | set |
| `dtn_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `dtn_ext_enabled` | ACTIVE | 1 |  | device_threshold_normalizer | on (set) |
| `dtn_min_samples` | ACTIVE | 300 |  | device_threshold_normalizer | set |
| `dtn_nf_percentile` | ACTIVE | 0.1 |  | device_threshold_normalizer | set |
| `dtn_osf_floor` | DEFAULT |  |  | audio_analyzer | Dart default |
| `dtn_osf_percentile` | DEFAULT |  |  | audio_analyzer | Dart default |

### `fast_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `fast_start` | ACTIVE | 1 |  | visualizer_effects | on (set) |

### `fe_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `fe_flash_every_n` | DEFAULT |  |  | visualizer_effects | Dart default |
| `ui_native_bars` | ACTIVE |  |  | visualizer_screen | issue-105, Dart default 1 (kill 0) |
| `brt_os_floor` | DARK |  |  | visualizer_screen, content_dim | issue-105, default 0 |
| `fe_tempo_stride` | DARK |  |  | flash_stride | issue-104, default 0 |
| `fe_screen_black` | DEAD |  |  | — | issue-151: the Flash screen is always black; the key is no longer read |
| `fe_fade` | DARK |  |  | flash_fade | issue-119, default 0 (+ fe_fade_beats/min_ms/max_ms/gap_ms) |
| `fe_kick_anchor` | DARK |  |  | accent_selector, musical_conductor, flash_stride, visualizer_effects | issue-132, default 0, logged `feka` (+ fe_kick_margin) |
| `fe_basic_cadence` | DARK |  |  | show_clock, musical_conductor, visualizer_effects (FlashEffect) | issue-134, default 0, logged `febc` (+ fe_bc_min_gap_ms) |
| `fe_bc_min_beats` | DARK |  |  | visualizer_effects (FlashEffect) | issue-136, default 0 (off), 1.0–4.0 beats, logged `febcb` |
| `fe_bc_defer` | DARK |  |  | visualizer_effects (FlashEffect) | issue-136, default 0, logged `febcd` |
| `pe_clean_rings` | DARK |  |  | musical_conductor, visualizer_effects (PulseEffectV2), visualizer_screen (brightness) | issue-134, default 0, logged `pecr` |
| `pe_cr_area` | DARK | 0 |  | visualizer_effects | issue-138: clean rings even in screen area → constant B share |
| `pe_cr_b_share` | DARK | 0.40 |  | visualizer_effects | issue-138: B share of the screen, 0.25–0.50 |
| `fe_punch` | DARK |  |  | flash_punch, visualizer_effects | issue-128, default 0, logged `fep` (+ fe_accent_thresh, fe_hold_frac/min_ms/max_ms, fe_fade_frac, fe_punch_fade_min_ms/max_ms, fe_punch_gap_ms/no_pulse_grace_ms, fe_torch_lead_ms, fe_punch_tick_ms (issue-130); fe_hold_accent_max_ms no longer read) |
| `pe_v2` | DARK |  |  | pulse_v2_engine, visualizer_effects | issue-129 (look redesigned issue-130), default 0, logged `pev2` |
| `pe_v2_bg` | DARK |  |  | pulse_v2_engine, visualizer_effects | issue-129, default 0, logged `pev2bg`; inert since issue-130 |
| `pe_adapt` | DARK |  |  | pulse_ring_plan | issue-131 (was issue-120), default 0, needs pe_sharp (+ pe_adapt_rings_slow/rings_fast) |
| `fe_tempo_min_hold_ms` | DARK |  |  | flash_stride | issue-104, default 800 |
| `fe_no_pulse_grace_ms` | DARK |  |  | visualizer_effects | issue-114, default 0 (suggested 8000) |
| `pe_sharp` | DARK |  |  | visualizer_effects | issue-104, default 0 |
| `grp_invert_enabled` | DARK |  |  | visualizer_screen, setup_screen | issue-104, default 0 |
| `alag_enabled` | DARK |  |  | acoustic_lag, visualizer_screen | issue-106, default 0 |
| `alag_window` | DARK |  |  | acoustic_lag | issue-106, default 64 |
| `alag_edge_k` | DARK |  |  | acoustic_lag | issue-106, default 2.5 |
| `fe_min_toggle_gap_ms` | DEFAULT |  |  | visualizer_effects | Dart default |
| `fe_trust_conf_min` | DEFAULT |  | P | visualizer_effects | Dart default |
| `fe_trust_gate` | ACTIVE |  | P | visualizer_effects | on (Dart default) |
| `fe_untrusted_gap_ms` | DEFAULT |  | P | visualizer_effects | Dart default |

### `first_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `first_seen_at` | META | 2026-09-22T0… |  |  |  |

### `fl_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `fl_delta_l` | ACTIVE | 0.1 | B | flash_limiter | set; inert: `fl_enabled` is off |
| `fl_enabled` | DISABLED | 0 | B | flash_limiter | kill switch pulled (Dart default on) |
| `fl_max_per_s` | ACTIVE | 3 | B | flash_limiter | set; inert: `fl_enabled` is off |

### `grid_*` (9)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `grid_coast_stale_ms` | DEAD | 30000 | G |  | no reference in lib/, android/, ios/ |
| `grid_enabled` | DEAD | 0 | G |  | no reference in lib/, android/, ios/ |
| `grid_min_interval_ms` | ACTIVE | 600 | G | grid_engine | set |
| `grid_phase_corr_frac` | DEAD | 0.04 | G |  | no reference in lib/, android/, ios/ |
| `grid_reanchor_cooldown_ms` | DEAD | 10000 | G |  | no reference in lib/, android/, ios/ |
| `grid_rupture_signals` | DEAD | 2 | G |  | no reference in lib/, android/, ios/ |
| `grid_shadow` | ACTIVE | 1 | G | grid_shadow | on (set) |
| `grid_sync_enabled` | DISABLED | 0 |  | visualizer_screen | off (Dart default + remote 0) |
| `grid_tempo_slew_bpm_s` | DEAD | 2 | G |  | no reference in lib/, android/, ios/ |

### `gs_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `gs_shared_lead_enabled` | ACTIVE | 1 | L | visualizer_effects | on (set) |
| `gs_shared_lead_max_dev_ms` | ACTIVE | 30 | L | visualizer_effects | set |

### `hb_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `hb_fold_enabled` | ACTIVE | 1 | T | beat_detector | on (set) |
| `hb_fold_half_max` | DEFAULT |  | T | beat_detector | Dart default |
| `hb_fold_half_min` | DEFAULT |  | T | beat_detector | Dart default |
| `hb_fold_min_bpm` | DEFAULT |  | T | beat_detector | Dart default |
| `hb_fold_min_frac` | ACTIVE | 0.2 | T | beat_detector | set |

### `htg_*` (9)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `htg_enabled` | ACTIVE | 1 | T | half_tempo_guard | on (set) |
| `htg_hold_ms` | ACTIVE | 6000 | T | half_tempo_guard | set |
| `htg_min_bpm` | ACTIVE | 160 | T | half_tempo_guard | set |
| `htg_onset_min` | ACTIVE | 0.45 | T | half_tempo_guard | set |
| `htg_refractory_ms` | DEFAULT |  | T | half_tempo_guard | Dart default |
| `htg_strong` | ACTIVE | 0.65 | T | half_tempo_guard | set |
| `htg_weak` | ACTIVE | 0.3 | T | half_tempo_guard | set |
| `htg_win_frac` | DEFAULT |  | T | half_tempo_guard | Dart default |
| `htg_window_beats` | DEFAULT |  | T | half_tempo_guard | Dart default |

### `learn_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `learn_score_v2` | ACTIVE | 1 |  | dsp_learner | set |
| `learn_score_v3` | ACTIVE | 1 |  | dsp_learner | set |

### `mbg_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `mbg_main_min_gap_ms` | DEFAULT |  | C | main_beat_gate | Dart default |
| `mbg_side_gap_beats` | DEFAULT |  | C | main_beat_gate | Dart default |
| `mbg_unknown_fallback` | DEFAULT |  | C | main_beat_gate | Dart default |

### `ms_*` (6)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ms_beats_per_bar` | DEFAULT |  |  | beat_clock | Dart default |
| `ms_break_min_bars` | DEFAULT |  |  | musical_section | Dart default |
| `ms_break_rms_mult` | DEFAULT |  |  | musical_section | Dart default |
| `ms_break_strict` | ACTIVE | 1 |  | musical_section | set |
| `ms_drop_energy_delta` | DEFAULT |  |  | musical_section | Dart default |
| `ms_drop_sub_bass_delta` | DEFAULT |  |  | musical_section | Dart default |

### `native_*` (25)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `native_adaptive_osf_enabled` | ACTIVE |  |  | AudioReactivePlugin | on (Dart default) |
| `native_adaptive_osf_floor` | ACTIVE | 0.28 |  | AudioReactivePlugin | set |
| `native_adaptive_osf_ios` | ACTIVE | 1 |  | AudioReactivePlugin | on (set) |
| `native_adaptive_osf_k` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_alt_bass_ratio` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_alt_beats` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_alt_min_bpm` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_alt_ratio` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_band_norm_enabled` | ACTIVE |  |  | AudioReactivePlugin | on (Dart default) |
| `native_bass_veto_min` | DEFAULT |  |  | AudioReactivePlugin, dsp_learner | Dart default |
| `native_input_gain` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_mic_field_dim` | ACTIVE | 0 |  | AudioReactivePlugin | set |
| `native_mic_src` | ACTIVE | 0 |  | AudioReactivePlugin | set |
| `native_octave_fix_enabled` | ACTIVE |  |  | AudioReactivePlugin | on (Dart default) |
| `native_octave_sticky_frames` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_osf_beat_thresh` | ACTIVE | 0.55 |  | AudioReactivePlugin, dsp_learner | set |
| `native_pcm_float` | NEVER-ENABLED |  |  | AudioReactivePlugin | off |
| `native_reblend_conf` | ACTIVE | 0.3 |  | AudioReactivePlugin | set |
| `native_refractory_min_ms` | DEFAULT |  |  | AudioReactivePlugin | Dart default |
| `native_refractory_pct` | DEFAULT |  |  | AudioReactivePlugin, dsp_learner | Dart default |
| `native_silence_rms` | ACTIVE | 0.002 |  | AudioReactivePlugin | set |
| `native_stale_enabled` | ACTIVE | 1 |  | AudioReactivePlugin | on (set) |
| `native_superflux_enabled` | NEVER-ENABLED | 0 |  | AudioReactivePlugin | off |
| `native_ts_comp_enabled` | ACTIVE |  |  | AudioReactivePlugin | on (Dart default) |
| `native_whitening_enabled` | ACTIVE | 1 |  | AudioReactivePlugin | on (set) |

### `nb_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `nb_v2` | ACTIVE | 1 |  | AudioReactivePlugin, bank_veto | on (set) |
| `nb_v2_kick_mix` | DEFAULT |  |  | AudioReactivePlugin | Dart default |

### `noct_*` (9)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `noct_enabled` | ACTIVE | 1 | T | native_octave_guard | on (set) |
| `noct_high_ratio` | ACTIVE | 0.35 | T | native_octave_guard | set |
| `noct_jitter` | ACTIVE | 0.25 | T | native_octave_guard | set |
| `noct_jitter_ms` | ACTIVE | 8000 | T | native_octave_guard | set |
| `noct_min_dart_conf` | DEFAULT |  | T | native_octave_guard | Dart default |
| `noct_min_frames` | DEFAULT |  | T | native_octave_guard | Dart default |
| `noct_ratio_15` | ACTIVE | 1 | T | native_octave_guard | on (set) |
| `noct_ratio_any` | ACTIVE | 0.1 | T | native_octave_guard | set |
| `noct_ratio_tol` | DEFAULT |  | T | native_octave_guard | Dart default |

### `notes_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `notes` | META | clone of 1.6… |  |  |  |

### `nsb_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `nsb_blend` | ACTIVE | 0.7 |  | audio_analyzer | set |
| `nsb_enabled` | ACTIVE | 1 |  | audio_analyzer | on (set) |

### `opg_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `opg_enabled` | ACTIVE | 1 | L | onset_peak_goff | on (set) |
| `opg_max_lag_frac` | DEFAULT |  | L | onset_peak_goff | Dart default |

### `pd_*` (10)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `pd_conf_delta_w` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_conf_flux_w` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_conf_rhythm_w` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_factor_max` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_factor_min` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_flux_thresh_mult` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_prefer_slow_ratio` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_refractory_lock_mult` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_strong_bypass_mult` | DEFAULT |  |  | pulse_detector | Dart default |
| `pd_sub_bass_gate` | DEFAULT |  |  | pulse_detector | Dart default |

### `pe_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `pe_centroid_lerp` | DEFAULT |  |  | visualizer_effects | Dart default |
| `pe_impact_decay_k` | DEFAULT |  |  | visualizer_effects | Dart default |
| `pe_min_hold_ms` | DEFAULT |  |  | visualizer_effects | Dart default |
| `pe_speed` | DEFAULT |  |  | visualizer_effects | Dart default |
| `pe_thickness` | DEFAULT |  |  | visualizer_effects | Dart default |

### `phase_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `phase_correction` | ACTIVE | 0.5 |  | audio_analyzer | set |
| `phase_snap_win` | ACTIVE | 0.15 |  | audio_analyzer | set |

### `pll_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `pll_kick_phase` | NEVER-ENABLED |  |  | AudioReactivePlugin | off |
| `pll_tempo_inject` | NEVER-ENABLED |  | T | AudioReactivePlugin, visualizer_screen | off |

### `ps_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ps_fire_window_ms` | DEFAULT |  | L | visualizer_effects | Dart default |
| `ps_max_ms` | DEAD |  | L | dsp_params (registry only) | registered in DspParams, value never read |
| `ps_schedule_bias_ms` | DEFAULT |  | L | visualizer_effects | Dart default |
| `ps_system_latency_ms` | DEFAULT |  | L | dsp_learner | Dart default |

### `pulse_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `pulse_cap` | ACTIVE | 1 | B | visualizer_effects | on (set); inert: `se_pulse_gain` is off |

### `rgm_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `rgm_hyst_delta` | ACTIVE | 0.05 | P | regime_hysteresis | set |
| `rgm_hyst_enabled` | ACTIVE | 1 | P | regime_hysteresis | on (set) |
| `rgm_hyst_ms` | ACTIVE | 1500 | P | regime_hysteresis | set |

### `sat_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `sat_enabled` | ACTIVE | 1 |  | audio_analyzer | on (set) |
| `sat_gain_mult` | ACTIVE | 0.5 |  | audio_analyzer | set |
| `sat_max_hold_ms` | ACTIVE | 4000 |  | audio_analyzer | set |

### `sc_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `sc_lower_full` | DEFAULT |  | C | swap_cadence | Dart default |
| `sc_lower_half` | DEFAULT |  | C | swap_cadence | Dart default |
| `sc_raise_bar` | DEFAULT |  | C | swap_cadence | Dart default |
| `sc_raise_half` | DEFAULT |  | C | swap_cadence | Dart default |

### `se_*` (99)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `se_beat_gap_mult` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_beat_refractory` | ACTIVE | 0 | C | visualizer_effects | set |
| `se_beatless_lowconf_enabled` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_color_anchor_downbeat` | ACTIVE | 1 | C | visualizer_effects | on (set) |
| `se_color_anchor_fold_ms` | ACTIVE | 600 | C | visualizer_effects | set |
| `se_color_fold_min_ms` | ACTIVE | 340 | C | visualizer_effects | set |
| `se_color_min_gap_enabled` | ACTIVE |  | C | visualizer_effects | on (Dart default) |
| `se_color_min_gap_frac` | ACTIVE | 0.55 | C | visualizer_effects | set |
| `se_color_stride_beats` | DEFAULT |  | C | visualizer_effects | Dart default |
| `se_color_stride_enabled` | ACTIVE |  | C | visualizer_effects | on (Dart default) |
| `se_density_alpha` | DEFAULT |  | C | onset_density_cadence | Dart default |
| `se_density_cadence` | ACTIVE | 1 | C | onset_density_cadence | on (set) |
| `se_density_dwell_ms` | DEFAULT |  | C | onset_density_cadence | Dart default |
| `se_density_hysteresis` | DEFAULT |  | C | onset_density_cadence | Dart default |
| `se_energy_pulse_enabled` | ACTIVE |  | P | visualizer_effects | on (Dart default) |
| `se_energy_pulse_min_gap_ms` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_fire_lead_ms` | DEFAULT |  | L | visualizer_effects | Dart default |
| `se_flywheel_high` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_flywheel_low` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_fold_locked_only` | ACTIVE | 1 | C | visualizer_effects | on (set) |
| `se_forced_grace_beats` | ACTIVE | 4 | P | visualizer_effects | set |
| `se_freeze_escape_clarity_min` | DEFAULT |  |  | visualizer_effects | Dart default |
| `se_freeze_escape_energy` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_freeze_escape_gated` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_freeze_escape_ms` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_freeze_hard_force` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_freeze_hard_mult` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_gap_floor_locked` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_gap_floor_searching` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_grid_commit` | NEVER-ENABLED |  | C | visualizer_effects | off |
| `se_grid_quant_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_grid_quant_margin` | DEFAULT |  |  | visualizer_effects | Dart default |
| `se_grid_quant_min_ms` | ACTIVE | 340 |  | visualizer_effects | set |
| `se_groove_enabled` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_groove_intensity_scale` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_groove_min_stability` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_hold_pulse` | ACTIVE |  | B | visualizer_effects | on (Dart default); inert: `se_pulse_gain` is off |
| `se_kick_boost_max` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_kick_refractory_ms` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_lat_cal_enabled` | DISABLED | 0 | L | visualizer_effects | kill switch pulled (Dart default on) |
| `se_lat_cal_max_ms` | ACTIVE | 300 | L | visualizer_effects | set |
| `se_lead_auto_enabled` | ACTIVE |  | L | visualizer_effects | on (Dart default) |
| `se_lead_target_early_ms` | ACTIVE | 90 | L | visualizer_effects | set |
| `se_live_onset_real` | ACTIVE | 1 |  | visualizer_effects | on (set) |
| `se_locked_free_run_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_locked_grid_drives` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_min_gap_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_min_gap_ms` | DEAD | 550 |  |  | only echoed into telemetry |
| `se_ongrid_evidence` | ACTIVE | 1 |  | visualizer_effects | on (set) |
| `se_onset_domain_fix` | NEVER-ENABLED |  |  | visualizer_effects | off |
| `se_onset_refresh_frac` | ACTIVE | 0.35 | P | visualizer_effects | set |
| `se_pg_drifting` | NEVER-ENABLED | 0 | C | visualizer_effects | off |
| `se_pg_lag_skip_parked` | ACTIVE | 1 | C | visualizer_effects | on (set) |
| `se_pg_window_lead` | ACTIVE | 1 | C | visualizer_effects | on (set) |
| `se_pg_window_margin_ms` | ACTIVE | 10 | C | visualizer_effects | set |
| `se_phase_guard_enabled` | ACTIVE | 1 | C | visualizer_effects, visualizer_screen | on (set) |
| `se_phase_guard_expiry` | DEFAULT |  | C | visualizer_effects | Dart default |
| `se_phase_guard_prox` | ACTIVE | 0.15 | C | visualizer_effects | set |
| `se_phase_guard_prox_late` | DEFAULT |  | C | visualizer_effects | Dart default |
| `se_phase_proximity` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_presence_damp_scale` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_presence_damp_thresh` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_pulse_conf_thresh` | DEAD |  | B | dsp_params (registry only) | registered in DspParams, value never read |
| `se_pulse_gain` | ACTIVE | 0 | B | visualizer_effects | set |
| `se_pulse_saturate` | NEVER-ENABLED | 0 | B | visualizer_effects | off |
| `se_pulse_warmup_floor` | ACTIVE | 0.4 | B | visualizer_effects | set; inert: `se_pulse_gain` is off |
| `se_rel_osf_mult` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_rms_gate_abs_floor` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_rms_gate_close_k` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_rms_gate_enabled` | ACTIVE |  | P | visualizer_effects | on (Dart default) |
| `se_rms_gate_open_k` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_rms_gate_rise_tau_ms` | DEFAULT |  | P | visualizer_effects | Dart default |
| `se_startup_band` | NEVER-ENABLED |  | C | visualizer_effects | off |
| `se_strict_onbeat` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_stride_anchor_downbeat` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_stride_band_min_ms` | ACTIVE | 560 | C | visualizer_effects | set |
| `se_stride_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_stride_hyst_ms` | ACTIVE | 40 | C | visualizer_effects | set |
| `se_strong_conf` | ACTIVE | 0 |  | dsp_learner | set |
| `se_strong_min_gap` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `se_strong_osf` | DEFAULT |  |  | dsp_learner | Dart default |
| `se_strong_sub_bass` | DEFAULT |  |  | dsp_learner | Dart default |
| `se_sustained_grace` | ACTIVE | 3 | P | visualizer_effects | set |
| `se_textural_novelty_enabled` | ACTIVE |  | P | visualizer_effects | on (Dart default) |
| `se_uc_locked_only` | NEVER-ENABLED | 0 | C | visualizer_effects | off |
| `se_ucm_grid_anchor` | ACTIVE |  | C | visualizer_effects | on (Dart default) |
| `se_ucm_max_hold_fires` | DEFAULT |  | C | visualizer_effects | Dart default |
| `se_ucm_pulse_only` | ACTIVE | 1 | C | visualizer_effects | on (set) |
| `se_unified_chain_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_v2_rescue_enabled` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_warmup_conf_thresh` | DEFAULT |  |  | visualizer_effects | Dart default |
| `se_warmup_hold_color` | DEAD | 0 |  |  | no reference in lib/, android/, ios/ |
| `se_warmup_settle_ms` | DEAD | 0 |  |  | no reference in lib/, android/, ios/ |
| `se_warmup_stride` | DEAD |  |  |  | no reference in lib/, android/, ios/ |
| `se_watchdog_enabled` | ACTIVE |  |  | visualizer_effects | on (Dart default) |
| `se_watchdog_max_hold_ms` | ACTIVE | 4500 |  | visualizer_effects | set |
| `se_wd_respect_hold` | ACTIVE | 1 |  | visualizer_effects | on (set) |
| `se_weak_grace_beats` | ACTIVE | 12 | P | visualizer_effects | set |
| `se_weak_stride` | ACTIVE | 1 | C | visualizer_effects | on (set) |

### `sl_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `sl_hold_bars` | DEFAULT |  |  | section_level | Dart default; inert: `sl_jump` is off |
| `sl_jump` | NEVER-ENABLED |  |  | section_level | off |
| `sl_stride` | NEVER-ENABLED |  |  | section_level | off |
| `sl_stride_l` | DEFAULT |  |  | section_level | Dart default; inert: `sl_stride` is off |

### `sm_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `sm_max_variance` | DEFAULT |  |  | signal_memory | Dart default |
| `sm_min_conf_mean` | DEFAULT |  |  | signal_memory | Dart default |

### `sr_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `sr_osf_gate_hi` | DEFAULT |  |  | session_report | Dart default |
| `sr_osf_gate_lo` | DEFAULT |  |  | session_report | Dart default |
| `sr_osf_gate_mid` | DEFAULT |  |  | session_report | Dart default |
| `sr_osf_gate_rel_k` | ACTIVE | 1 |  | session_report | set |

### `swq_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `swq_enabled` | ACTIVE | 1 |  | swap_quality_monitor | on (set) |
| `swq_min_conf` | DEFAULT |  |  | swap_quality_monitor | Dart default |
| `swq_tol_ms` | DEFAULT |  |  | swap_quality_monitor | Dart default |

### `tjh_*` (6) — issue-92, octave keys issue-102

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tjh_enabled` | NEVER-ENABLED | 0 | T | tempo_jump_hold | hold 3:2 / 4:3 jumps of a stable tempo |
| `tjh_hold_ms` | DEFAULT | 4000 | T | tempo_jump_hold | candidate must hold this long |
| `tjh_stable_ms` | DEFAULT | 8000 | T | tempo_jump_hold | published tempo protected after this |
| `tjh_scope` | DEFAULT | 0 | T | tempo_jump_hold | 0 aliases, 1 + octaves, 2 any > 15 % |
| `tjh_oct_hold_ms` | NEVER-ENABLED | 0 | T | tempo_jump_hold | octave hold (scope >= 1); 0 = tjh_hold_ms |
| `tjh_oct_stable_ms` | NEVER-ENABLED | -1 | T | tempo_jump_hold | octave stability; < 0 = tjh_stable_ms |

### `trf_*` (1) — issue-111

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `trf_enabled` | NEVER-ENABLED | 0 | T | tempo_range_fold | fold a published tempo outside bpm_range_min/max back in by octaves |

### `egb_*` (1) — issue-117

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `egb_enabled` | NEVER-ENABLED | 0 | - | effect_beat_grid, musical_conductor | Pulse / Flash beat edges from a steady flywheel instead of `a.isBeat` |

### `shc_*` (1) — issue-123

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `shc_lead_auto` | NEVER-ENABLED | 0 | - | show_clock, musical_conductor | Standalone ShowClock uses Basic's closed-loop fire lead (issue-123 step 4) |
| `shc_enabled` | NEVER-ENABLED | 0 | - | show_clock, musical_conductor | Pulse / Flash read Basic's beat chain (ShowClock); precedence over `egb_enabled` |

### `tsg_*` (5) — issue-115

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tsg_enabled` | NEVER-ENABLED | 0 | T | tempo_support_gate | hold a jump to a tempo only one detector reports |
| `tsg_jump` | DEFAULT | 0.12 | T | tempo_support_gate | smallest ratio change the gate looks at (0.05-0.5) |
| `tsg_tol` | DEFAULT | 0.04 | T | tempo_support_gate | a detector supports a tempo within this ratio (0.01-0.1) |
| `tsg_grace_ms` | DEFAULT | 2500 | T | tempo_support_gate | adopt once the held tempo had no more backing this long (500-20000) |
| `tsg_max_hold_ms` | DEFAULT | 30000 | T | tempo_support_gate | cap on one excursion (1000-120000) |

### `alt_*` (2) — issue-92

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `alt_period_min` | NEVER-ENABLED | 0 | — | alt_split | in-session A/B block, minutes |
| `alt_b` | NEVER-ENABLED | — | — | alt_split | JSON object laid over the row on odd blocks; keys must be in the row |

### `tdw_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tdw_accumulate` | ACTIVE | 1 | T | tempo_dwell | on (set) |
| `tdw_alias_tol` | ACTIVE | 0.04 | T | tempo_dwell | set |
| `tdw_earned_only` | ACTIVE | 1 | T | tempo_dwell | on (set) |
| `tdw_release_ms` | ACTIVE | 20000 | T | tempo_dwell | set |

### `telemetry_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `telemetry_heavy_enabled` | ACTIVE |  |  | beta_telemetry_service | on (Dart default) |
| `telemetry_pause_flush` | DEFAULT |  |  | visualizer_screen | Dart default |
| `telemetry_sample_pct` | DEFAULT |  |  | beta_telemetry_service | Dart default |

### `tfg_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tfg_drop_ratio` | DEFAULT |  | T | tempo_floor_guard | Dart default |
| `tfg_enabled` | ACTIVE | 1 | T | tempo_floor_guard | on (set) |
| `tfg_max_hold_ms` | DEFAULT |  | T | tempo_floor_guard | Dart default |
| `tfg_min_hold_ms` | DEFAULT |  | T | tempo_floor_guard | Dart default |
| `tfg_release_frac` | DEFAULT |  | T | tempo_floor_guard | Dart default |

### `tg_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tg_phase_tol` | DEFAULT |  |  | transient_guard | Dart default |
| `tg_required` | DEFAULT |  |  | transient_guard | Dart default |
| `tg_window_ms` | DEFAULT |  |  | transient_guard | Dart default |

### `thresh_*` (7)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `thresh_bad_max_pct` | DEAD | 0.45 |  |  | no reference in lib/, android/, ios/ |
| `thresh_bad_min_pct` | DEAD | 0.08 |  |  | no reference in lib/, android/, ios/ |
| `thresh_base` | ACTIVE | 0.45 |  | audio_analyzer | set |
| `thresh_max` | DEAD | 0.55 |  |  | no reference in lib/, android/, ios/ |
| `thresh_min` | DEAD | 0.3 |  |  | no reference in lib/, android/, ios/ |
| `thresh_nudge` | DEAD | 0.03 |  |  | no reference in lib/, android/, ios/ |
| `thresh_window_n` | DEAD | 20 |  |  | no reference in lib/, android/, ios/ |

### `toa_*` (6)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `toa_enabled` | ACTIVE | 1 | T | tempo_octave_arbiter | on (set) |
| `toa_gap_ms` | DEFAULT |  | T | tempo_octave_arbiter | Dart default |
| `toa_hold_ms` | DEFAULT |  | T | tempo_octave_arbiter | Dart default |
| `toa_min_conf` | DEFAULT |  | T | tempo_octave_arbiter | Dart default |
| `toa_refractory_ms` | DEFAULT |  | T | tempo_octave_arbiter | Dart default |
| `toa_tol` | DEFAULT |  | T | tempo_octave_arbiter | Dart default |

### `ts2_*` (8)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ts2_burst_count` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_burst_spacing_ms` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_enabled` | NEVER-ENABLED |  | S | time_sync | off |
| `ts2_interval_ms` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_jump_ms` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_max_rtt_ms` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_slew_ms_per_s` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |
| `ts2_window_ms` | DEFAULT |  | S | time_sync | Dart default; inert: `ts2_enabled` is off |

### `tx_*` (5)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tx_max_hold_ms` | DEFAULT |  | P | visualizer_effects | Dart default |
| `tx_min_hold_ms` | DEFAULT |  | P | visualizer_effects | Dart default |
| `tx_peak_k` | DEFAULT |  | P | visualizer_effects | Dart default |
| `tx_ring` | DEFAULT |  | P | visualizer_effects | Dart default |
| `tx_takeover_hold_ms` | DEFAULT |  | P | visualizer_effects | Dart default |

### `efx_*` (1)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `efx_tel_enabled` | DEFAULT |  | - | effect_event_probe, visualizer_screen | issue-112, telemetry only, dark |

### `tel_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `tel_delta_enabled` | DEFAULT |  | - | supabase_service, beta_telemetry_service | issue-135, checkpoints send only new entries, dark |
| `tel_offload_enabled` | DEFAULT |  | - | visualizer_screen | issue-135, partial report off UI isolate + 30 s stagger, dark |

### `ugoff_*` (2)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `ugoff_enabled` | ACTIVE | 1 | L | grid_offset_probe | on (set) |
| `ugoff_onset_min` | DEFAULT |  | L | grid_offset_probe | Dart default |

### `vcal_*` (3)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `vcal_recal_enabled` | ACTIVE | 1 |  | venue_calibrator | on (set) |
| `vcal_recal_max_step` | ACTIVE | 0.005 |  | venue_calibrator | set |
| `vcal_recal_min_silence_ms` | ACTIVE | 2000 |  | venue_calibrator | set |

### `vs_*` (4)

| key | class | value | dup | read by | note |
|---|---|---|---|---|---|
| `vs_adaptive_beat_base` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `vs_beat_flash_decay_k` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `vs_noise_gate_cutoff` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |
| `vs_pre_beat_phase` | DEAD |  |  | dsp_params (registry only) | registered in DspParams, value never read |

## Keys read by code with no column

| key | state | dup | read by |
|---|---|---|---|
| `aa_time_based` | Dart default off |  | audio_analyzer, venue_calibrator |
| `aa_unified_clock` | Dart default off | F | audio_analyzer |
| `ap_comparable` | Dart default off | C | accent_profile |
| `basic_calm_ms` | Dart default value |  | basic_show |
| `basic_lead_ms` | Dart default value |  | basic_show |
| `basic_min_gap_ms` | Dart default value |  | basic_show |
| `basic_show_enabled` | Dart default off |  | basic_show |
| `basic_target_ms` | Dart default value |  | basic_show |
| `bc_confirm_window_frac` | Dart default value |  | beat_clock |
| `bank_veto_oct` | Dart default off (issue-19, dark) | T | bank_veto |
| `bank_veto_down` | Dart default off (issue-19, dark; ×2 only, independent of bank_veto_oct) | T | bank_veto |
| `bank_veto_override_ms` | Dart default 200 = legacy (issue-124, dark; 200–20000 ms window for an override to start the cooldown) | T | bank_veto, audio_analyzer |
| `bank_veto_cooldown_ms` | Dart default 0 (issue-71, dark; conflict-triggered backoff 0–60000 ms) | T | bank_veto, audio_analyzer |
| `bl_density_heard` | DEAD (retired 2026-10-04, issue-18; wires to nothing) | P | density_heard |
| `bl_dh_ev` | Dart default value | P | density_heard |
| `bl_dh_ev2` | Dart default value | P | density_heard |
| `bl_dh_ev3` | Dart default value | P | density_heard |
| `bl_dh_fresh` | DEAD (retired 2026-10-04, issue-18; wires to nothing) | P | density_heard |
| `bl_dh_hold` | DEAD (retired 2026-10-04, issue-18; wires to nothing) | P | density_heard |
| `bl_dh_hold_bp` | DEAD (retired 2026-10-04, issue-18; wires to nothing) | P | density_heard |
| `bl_dh_release_ms` | Dart default value | P | density_heard |
| `bl_dh_rate` | Dart default off (v3, dark) | P | density_heard |
| `bl_dh_rate_cap_ms` | Dart default value | P | density_heard |
| `bl_dh_rate_hi` | Dart default value | P | density_heard |
| `bl_dh_rate_hold_ms` | Dart default value | P | density_heard |
| `bl_dh_rate_lo` | Dart default value | P | density_heard |
| `bl_dh_rate_lo2` | Dart default value | P | density_heard |
| `bl_dh_rate_up_ms` | Dart default value | P | density_heard |
| `bl_heard` | ON via dsp_config v2 | P | heard_gate |
| `bl_heard_beats` | Dart default value | P | heard_gate |
| `bl_heard_dim` | Dart default value | B | heard_gate |
| `bl_op_warm` | Dart default off |  | visualizer_effects |
| `bl_phase_live` | ON via dsp_config v2 | F | phase_source_selector |
| `bl_pl_conf_min` | Dart default value | F | phase_source_selector |
| `bl_pl_pll_conf` | Dart default value | F | phase_source_selector |
| `bl_pl_pll_tol` | Dart default value | F | phase_source_selector |
| `bl_pl_bias_bass_ms` | Dart default value | F | phase_source_selector |
| `bl_pr` | Dart default off | F | phase_resolver |
| `bl_pr_hold_beats` | Dart default value | F | phase_resolver |
| `bl_pr_ratio` | Dart default value | F | phase_resolver |
| `bl_snap_hold_freq` | Dart default off |  | bar_cadence |
| `bl_stride_cap` | Dart default off |  | bar_cadence |
| `bl_stride_cap_bpm` | Dart default value |  | bar_cadence |
| `bl_symmetry_guard` | Dart default off |  | bar_cadence, visualizer_effects |
| `drop_band_combo` | Dart default off |  | audio_analyzer |
| `bph_alias_release` | Dart default off | T | bp_tempo_hold |
| `bph_max_bars` | Dart default value | T | bp_tempo_hold |
| `bph_miss_bars` | Dart default value | T | bp_tempo_hold |
| `bph_no_stale_jump` | Dart default off (issue-71, dark; drops dead-zone stale BPM + wires reset/adopt) | T | bp_tempo_hold, audio_analyzer |
| `bph_stable_bars` | Dart default value | T | bp_tempo_hold |
| `bph_v2` | Dart default off | T | bp_tempo_hold |
| `calm_broad_bands` | Dart default value |  | pulse_state |
| `calm_dim` | Dart default value |  | visualizer_effects |
| `calm_energy_thresh` | Dart default value |  | visualizer_effects | acoustic calm energy gate (Issue 59) |
| `calm_enabled` | Dart default off |  | pulse_state |
| `calm_fast_beats` | Dart default value |  | pulse_state |
| `calm_fast_min_ms` | Dart default value |  | pulse_state |
| `calm_fast_refractory_ms` | Dart default value |  | pulse_state |
| `calm_fast_tol` | Dart default value |  | pulse_state |
| `calm_hi` | Dart default value |  | pulse_state |
| `calm_hold_ms` | Dart default value |  | pulse_state |
| `calm_lo` | Dart default value |  | pulse_state |
| `calm_rise` | Dart default value |  | pulse_state |
| `calm_start` | Dart default value |  | pulse_state |
| `calm_window_ms` | Dart default value |  | pulse_state |
| `cm_evidence_gate` | Dart default off | C | color_metronome |
| `cm_park_keep_parity` | Dart default off | C | visualizer_effects |
| `eg_chain_tol` | Dart default value | P | evidence_gate |
| `eg_cold_beats` | Dart default value | P | evidence_gate |
| `eg_confirm_min` | Dart default value | P | evidence_gate |
| `eg_dim` | Dart default value | PB | evidence_gate |
| `eg_quiet_beats` | Dart default value | P | evidence_gate |
| `eg_quiet_i` | Dart default value | P | evidence_gate |
| `eg_return_onsets` | Dart default value | P | evidence_gate |
| `eg_silence_ms` | Dart default value | P | evidence_gate |
| `eg_stride` | Dart default value | P | evidence_gate |
| `eg_window_ms` | Dart default value | P | evidence_gate |
| `evidence_gate` | off via dsp_config v2 | P | evidence_gate |
| `grid_hold_clarity` | Dart default value | G | grid_engine |
| `grid_hold_nobeat_ms` | Dart default value | G | grid_engine |
| `nat_salience_lock` | Dart default off | T | beat_clock |
| `nat_salience_min` | Dart default value | T | beat_clock |
| `ng_floor_rms` | Dart default value (0.020) |  | analyzed_noise_gate, visualizer_screen |
| `net_wifi_locks_enabled` | Dart default off; row 10 = 0 (issue-23) |  | network_lock_service |
| `net_fast_discovery_enabled` | Dart default ON (1); kill switch 0 restores 20 s rescan (issue-72) |  | app_health_diagnostics, home_screen |
| `sync_tel_enabled` | Dart default off; row 10 = 0 (issue-23) |  | sync_telemetry |
| `sync_click_enabled` | Dart default off; row 10 = 0 (issue-23) |  | sync_telemetry, beat_click_service |
| `sync_click_devices` | Dart default empty (no device clicks); row 10 = [] (issue-24) |  | sync_telemetry |
| `se_silent_adaptive` | Dart default off |  | visualizer_effects |
| `show_fresh_analyzer` | Dart default off |  | audio_analyzer, audio_reactive_controller |
| `sl_dyn` (+ `sl_dyn_*`) | Dart default off |  | section_level |
| `tc_agree_ms` | Dart default value | T | tempo_consensus |
| `tc_consensus` | ON via dsp_config v2 | T | tempo_consensus |
| `tc_fast_clar` | Dart default value | T | tempo_consensus |
| `tc_fast_ms` | Dart default value | T | tempo_consensus |
| `tc_period` | ON via dsp_config v2 | T | tempo_consensus |
| `tc_period_min_clar` | Dart default value | T | tempo_consensus |
| `tc_tol` | Dart default value | T | tempo_consensus |
