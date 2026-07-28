-- Unlock the remaining DspParams registry keys — 2026-07-26
--
-- Rule: nothing in the DSP may be hard-locked. A registry key with no column
-- in dsp_version_config is pinned to its Dart default in the field and cannot
-- be tuned without an app release — functionally hard-locked even though the
-- param "exists".
--
-- After the 07-25 loudness migration, 76 of the registry keys were still in
-- that state. This adds a column for every one of them.
--
-- ZERO behaviour change: all columns are added NULL, and applyMap() only
-- applies values that arrive as numbers, so a NULL column is identical to
-- "not present". fetchDspVersionConfig() selects *, so no app change is
-- needed for the new columns to be picked up once a value is set.
--
-- Setting any of these is a live change — one lever at a time, with guard
-- metrics, revert being: update dsp_version_config set <key> = null
--   where app_version = '<version>';

alter table public.dsp_version_config
  add column if not exists bd_snap_conf_floor                     double precision,
  add column if not exists bd_snap_confirm_windows                double precision,
  add column if not exists bd_emit_arm_conf                       double precision,
  add column if not exists bd_emit_disarm_conf                    double precision,
  add column if not exists bd_env_gate                            double precision,
  add column if not exists bd_adaptive_ceiling                    double precision,
  add column if not exists bd_onset_gap_frac                      double precision,
  add column if not exists bd_mem_match_tol                       double precision,
  add column if not exists pd_factor_min                          double precision,
  add column if not exists pd_factor_max                          double precision,
  add column if not exists pd_flux_thresh_mult                    double precision,
  add column if not exists pd_strong_bypass_mult                  double precision,
  add column if not exists pd_conf_delta_w                        double precision,
  add column if not exists pd_conf_flux_w                         double precision,
  add column if not exists pd_conf_rhythm_w                       double precision,
  add column if not exists pd_prefer_slow_ratio                   double precision,
  add column if not exists pd_sub_bass_gate                       double precision,
  add column if not exists pd_refractory_lock_mult                double precision,
  add column if not exists ag_attack                              double precision,
  add column if not exists ag_release                             double precision,
  add column if not exists ag_max_change                          double precision,
  add column if not exists ag_peak_clip                           double precision,
  add column if not exists aa_sub_bass_boost                      double precision,
  add column if not exists aa_energy_attack                       double precision,
  add column if not exists aa_energy_release                      double precision,
  add column if not exists aa_beat_conf_min                       double precision,
  add column if not exists aa_phase_int_conf                      double precision,
  add column if not exists aa_bpm_src_hyst_enabled                double precision,
  add column if not exists aa_beat_intensity_floor                double precision,
  add column if not exists aa_beat_intensity_fallback_floor       double precision,
  add column if not exists aa_beat_intensity_halflife_ms          double precision,
  add column if not exists aa_peak_release_per_sec                double precision,
  add column if not exists se_rel_osf_mult                        double precision,
  add column if not exists se_phase_proximity                     double precision,
  add column if not exists sc_raise_half                          double precision,
  add column if not exists sc_raise_bar                           double precision,
  add column if not exists sc_lower_half                          double precision,
  add column if not exists sc_lower_full                          double precision,
  add column if not exists ae_masked_multiplier                   double precision,
  add column if not exists mbg_side_gap_beats                     double precision,
  add column if not exists mbg_main_min_gap_ms                    double precision,
  add column if not exists mbg_unknown_fallback                   double precision,
  add column if not exists pe_min_hold_ms                         double precision,
  add column if not exists pe_centroid_lerp                       double precision,
  add column if not exists pe_impact_decay_k                      double precision,
  add column if not exists pe_speed                               double precision,
  add column if not exists pe_thickness                           double precision,
  add column if not exists fe_flash_every_n                       double precision,
  add column if not exists fe_min_toggle_gap_ms                   double precision,
  add column if not exists vs_pre_beat_phase                      double precision,
  add column if not exists vs_beat_flash_decay_k                  double precision,
  add column if not exists vs_adaptive_beat_base                  double precision,
  add column if not exists ps_max_ms                              double precision,
  add column if not exists ps_system_latency_ms                   double precision,
  add column if not exists ps_fire_window_ms                      double precision,
  add column if not exists ps_schedule_bias_ms                    double precision,
  add column if not exists ms_beats_per_bar                       double precision,
  add column if not exists ms_drop_energy_delta                   double precision,
  add column if not exists ms_drop_sub_bass_delta                 double precision,
  add column if not exists ms_break_rms_mult                      double precision,
  add column if not exists ms_break_min_bars                      double precision,
  add column if not exists sr_osf_gate_lo                         double precision,
  add column if not exists sr_osf_gate_mid                        double precision,
  add column if not exists sr_osf_gate_hi                         double precision,
  add column if not exists native_bass_veto_min                   double precision,
  add column if not exists native_refractory_pct                  double precision,
  add column if not exists native_refractory_min_ms               double precision,
  add column if not exists native_octave_fix_enabled              double precision,
  add column if not exists native_alt_ratio                       double precision,
  add column if not exists native_alt_min_bpm                     double precision,
  add column if not exists native_alt_beats                       double precision,
  add column if not exists native_octave_sticky_frames            double precision,
  add column if not exists native_ts_comp_enabled                 double precision,
  add column if not exists native_whitening_enabled               double precision,
  add column if not exists native_adaptive_osf_enabled            double precision,
  add column if not exists native_alt_bass_ratio                  double precision;

comment on column public.dsp_version_config.bd_snap_conf_floor is
  'Min histogram confidence to consider a big tempo snap. Dart default 0.62, clamp [0.50, 0.80].';
comment on column public.dsp_version_config.bd_snap_confirm_windows is
  'Consecutive agreeing windows before a tempo snap commits. Dart default 3, clamp [2, 6].';
comment on column public.dsp_version_config.bd_emit_arm_conf is
  'BPM confidence above which beat emission arms. Dart default 0.42, clamp [0.30, 0.60].';
comment on column public.dsp_version_config.bd_emit_disarm_conf is
  'BPM confidence below which beat emission disarms. Dart default 0.25, clamp [0.10, 0.40].';
comment on column public.dsp_version_config.bd_env_gate is
  'Onset must exceed envelope × this fraction to count. Dart default 0.30, clamp [0.15, 0.60].';
comment on column public.dsp_version_config.bd_adaptive_ceiling is
  'Upper clamp of the adaptive onset threshold. Dart default 0.55, clamp [0.40, 0.80].';
comment on column public.dsp_version_config.bd_onset_gap_frac is
  'Min onset gap as fraction of beat interval. Dart default 0.45, clamp [0.30, 0.60].';
comment on column public.dsp_version_config.bd_mem_match_tol is
  'Interval-ratio tolerance for BPM-memory fast re-lock. Dart default 0.12, clamp [0.06, 0.20].';
comment on column public.dsp_version_config.pd_factor_min is
  'Pulse adaptive factor lower bound (steady audio). Dart default 1.3, clamp [1.0, 1.6].';
comment on column public.dsp_version_config.pd_factor_max is
  'Pulse adaptive factor upper bound (chaotic audio). Dart default 2.0, clamp [1.6, 3.0].';
comment on column public.dsp_version_config.pd_flux_thresh_mult is
  'Multiplier on flux mean for flux gate. Dart default 1.25, clamp [1.05, 1.80].';
comment on column public.dsp_version_config.pd_strong_bypass_mult is
  'Energy delta ratio that bypasses anti-spam. Dart default 2.0, clamp [1.5, 3.0].';
comment on column public.dsp_version_config.pd_conf_delta_w is
  'Confidence weight for energy delta term. Dart default 0.35, clamp [0.10, 0.60].';
comment on column public.dsp_version_config.pd_conf_flux_w is
  'Confidence weight for flux term. Dart default 0.25, clamp [0.10, 0.60].';
comment on column public.dsp_version_config.pd_conf_rhythm_w is
  'Confidence weight for rhythm score. Dart default 0.40, clamp [0.10, 0.80].';
comment on column public.dsp_version_config.pd_prefer_slow_ratio is
  'Score ratio (secondary/primary) at which dominant interval switches to the slower 2× bin. Lower = more aggressive slower-beat preference. Dart default 0.40, clamp [0.20, 0.70].';
comment on column public.dsp_version_config.pd_sub_bass_gate is
  'Sub-bass/upper-band ratio floor below which non-strong pulses are rejected. 0 disables the gate (e.g. for saturating mics). Dart default 0.80, clamp [0.0, 1.50].';
comment on column public.dsp_version_config.pd_refractory_lock_mult is
  'Multiplier of the dominant interval used as refractory when the beat flywheel is locked. Tighter when higher. Dart default 0.55, clamp [0.35, 0.80].';
comment on column public.dsp_version_config.ag_attack is
  'AutoGain attack smoothing (volume up). Dart default 0.65, clamp [0.40, 0.90].';
comment on column public.dsp_version_config.ag_release is
  'AutoGain release smoothing (volume down). Dart default 0.94, clamp [0.80, 0.995].';
comment on column public.dsp_version_config.ag_max_change is
  'Max gain change per frame (pump rate limit). Dart default 0.04, clamp [0.01, 0.15].';
comment on column public.dsp_version_config.ag_peak_clip is
  'Normalized peak above which gain is forced down. Dart default 1.2, clamp [1.0, 1.8].';
comment on column public.dsp_version_config.aa_sub_bass_boost is
  'Sub-bass multiplier added to fallback onset. Dart default 0.45, clamp [0.0, 1.0].';
comment on column public.dsp_version_config.aa_energy_attack is
  'Energy smoothing alpha when rising. Dart default 0.25, clamp [0.10, 0.60].';
comment on column public.dsp_version_config.aa_energy_release is
  'Energy smoothing alpha when falling. Dart default 0.08, clamp [0.02, 0.30].';
comment on column public.dsp_version_config.aa_beat_conf_min is
  'Min confidence for phase-crossing beat detection. Dart default 0.30, clamp [0.15, 0.55].';
comment on column public.dsp_version_config.aa_phase_int_conf is
  'Min confidence to emit phaseIntensity. Dart default 0.15, clamp [0.05, 0.40].';
comment on column public.dsp_version_config.aa_bpm_src_hyst_enabled is
  'BPM source arbiter hysteresis (2026-07-06): enter native tempo above conf 0.18, leave below 0.08, max one switch per 3s. Fixes the two-value BPM ping-pong (native vs Dart IOI alias) when nativeConf hovers at the old single 0.12 threshold. 0 = legacy selector. Dart default 1.0, clamp [0.0, 1.0].';
comment on column public.dsp_version_config.aa_beat_intensity_floor is
  'Minimum beatIntensity emitted on a confirmed real beat. Higher keeps weak beats visually lively; too high compresses dynamics. Dart default 0.55, clamp [0.30, 0.80].';
comment on column public.dsp_version_config.aa_beat_intensity_fallback_floor is
  'Minimum beatIntensity emitted on a fallback-only pulse (no real beat). Dart default 0.35, clamp [0.15, 0.60].';
comment on column public.dsp_version_config.aa_beat_intensity_halflife_ms is
  'Half-life (ms) of beatIntensity decay between beat events. Dart default 220.0, clamp [80.0, 600.0].';
comment on column public.dsp_version_config.aa_peak_release_per_sec is
  'Release rate (per second) of the running peak composite used to normalise beat intensity. Higher = faster decay. Dart default 0.173, clamp [0.05, 0.70].';
comment on column public.dsp_version_config.se_rel_osf_mult is
  'OSF / local-EMA multiplier for adaptive strong beat. Dart default 1.6, clamp [1.15, 3.0].';
comment on column public.dsp_version_config.se_phase_proximity is
  'Max |phase-0| or |phase-1| allowed for non-edge swaps. Dart default 0.18, clamp [0.08, 0.35].';
comment on column public.dsp_version_config.sc_raise_half is
  'Density above which cadence shifts to half-time. Dart default 1.8, clamp [1.0, 4.0].';
comment on column public.dsp_version_config.sc_raise_bar is
  'Density above which cadence shifts to bar-only. Dart default 3.0, clamp [1.5, 6.0].';
comment on column public.dsp_version_config.sc_lower_half is
  'Density below which bar-only relaxes to half-time. Dart default 2.2, clamp [1.0, 5.0].';
comment on column public.dsp_version_config.sc_lower_full is
  'Density below which half-time relaxes to full. Dart default 1.2, clamp [0.5, 3.0].';
comment on column public.dsp_version_config.ae_masked_multiplier is
  'Beat periods since last PLL beat before we call it masked. Dart default 1.5, clamp [1.0, 3.0].';
comment on column public.dsp_version_config.mbg_side_gap_beats is
  'Beat intervals between last swap and a side-beat swap (1.0 = rate floor only, 1.5 = strict half-time). Dart default 1.0, clamp [0.5, 4.0].';
comment on column public.dsp_version_config.mbg_main_min_gap_ms is
  'Absolute min gap (ms) between main-beat swaps. Dart default 200, clamp [80, 500].';
comment on column public.dsp_version_config.mbg_unknown_fallback is
  'Fallback gap (ms) for side swaps when BPM is unknown. Dart default 400, clamp [150, 900].';
comment on column public.dsp_version_config.pe_min_hold_ms is
  'PulseEffect VSM min hold. Dart default 220, clamp [120, 400].';
comment on column public.dsp_version_config.pe_centroid_lerp is
  'PulseEffect centroid smoothing alpha. Dart default 0.12, clamp [0.04, 0.40].';
comment on column public.dsp_version_config.pe_impact_decay_k is
  'Impact flash decay (exp -k·dt). Dart default 14.0, clamp [6.0, 30.0].';
comment on column public.dsp_version_config.pe_speed is
  'PulseEffect ring expansion speed; higher = faster, fewer overlapping rings. Dart default 1.0, clamp [0.5, 2.0].';
comment on column public.dsp_version_config.pe_thickness is
  'PulseEffect ring band width multiplier (soft, borderless band). Dart default 1.0, clamp [0.4, 2.5].';
comment on column public.dsp_version_config.fe_flash_every_n is
  'FlashEffect cadence: toggle flash state every N qualifying beats. Dart default 2.0, clamp [1.0, 8.0].';
comment on column public.dsp_version_config.fe_min_toggle_gap_ms is
  ' Dart default 700.0, clamp [334.0, 5000.0].';
comment on column public.dsp_version_config.vs_pre_beat_phase is
  'Beat phase at which pre-beat flash starts ramping. Dart default 0.82, clamp [0.70, 0.95].';
comment on column public.dsp_version_config.vs_beat_flash_decay_k is
  'Beat-flash overlay decay (exp -k·dt). Dart default 7.0, clamp [3.0, 15.0].';
comment on column public.dsp_version_config.vs_adaptive_beat_base is
  'AdaptiveBeatThreshold base value. Dart default 0.45, clamp [0.30, 0.75].';
comment on column public.dsp_version_config.ps_max_ms is
  'Max lookahead window for pre-scheduled swap. Dart default 120.0, clamp [40.0, 250.0].';
comment on column public.dsp_version_config.ps_system_latency_ms is
  'Target audio→screen delay for pre-fire (ms). Learned from telemetry a2v samples. Dart default 40.0, clamp [0.0, 120.0].';
comment on column public.dsp_version_config.ps_fire_window_ms is
  'Pre-schedule band width in ms. Wider = fewer 30Hz misses, slightly looser lock. Dart default 28.0, clamp [10.0, 55.0].';
comment on column public.dsp_version_config.ps_schedule_bias_ms is
  'Added to system latency. Positive nudges pre-fire earlier (less perceived lag). Dart default 0.0, clamp [-12.0, 24.0].';
comment on column public.dsp_version_config.ms_beats_per_bar is
  'Beats per bar (4/4 default). Dart default 4, clamp [3, 8].';
comment on column public.dsp_version_config.ms_drop_energy_delta is
  'Energy rise vs buildup avg that counts as a drop. Dart default 0.35, clamp [0.15, 0.80].';
comment on column public.dsp_version_config.ms_drop_sub_bass_delta is
  'Sub-bass rise that counts as a drop. Dart default 0.25, clamp [0.10, 0.70].';
comment on column public.dsp_version_config.ms_break_rms_mult is
  'RMS multiplier of noise floor that ends a break. Dart default 1.5, clamp [1.0, 3.0].';
comment on column public.dsp_version_config.ms_break_min_bars is
  'Bars of low energy to classify as break. Dart default 2, clamp [1, 8].';
comment on column public.dsp_version_config.sr_osf_gate_lo is
  'Good-beat OSF gate when bass_ratio < 0.35 (score only). Dart default 0.62, clamp [0.40, 0.90].';
comment on column public.dsp_version_config.sr_osf_gate_mid is
  'Good-beat OSF gate when 0.35 ≤ bass_ratio < 0.50 (score only). Dart default 0.72, clamp [0.40, 0.90].';
comment on column public.dsp_version_config.sr_osf_gate_hi is
  'Good-beat OSF gate when bass_ratio ≥ 0.50 (score only). Dart default 0.79, clamp [0.40, 0.95].';
comment on column public.dsp_version_config.native_bass_veto_min is
  'bands[1] floor; below vetoes nativeIsBeat. 0 disables. Dart default 0.13, clamp [0.0, 0.40].';
comment on column public.dsp_version_config.native_refractory_pct is
  'Fraction of beat period as native PLL refractory. Dart default 0.60, clamp [0.30, 0.85].';
comment on column public.dsp_version_config.native_refractory_min_ms is
  'Absolute floor on native PLL refractory (ms). Dart default 280, clamp [150, 450].';
comment on column public.dsp_version_config.native_octave_fix_enabled is
  'Enables alternation-based octave demotion (0 disables). Dart default 1, clamp [0, 1].';
comment on column public.dsp_version_config.native_alt_ratio is
  'weak/strong beat-OSF EMA ratio below which the lock is judged a 2x octave error. Dart default 0.55, clamp [0.30, 0.80].';
comment on column public.dsp_version_config.native_alt_min_bpm is
  'Demotion only considered at/above this BPM. Dart default 130, clamp [110, 160].';
comment on column public.dsp_version_config.native_alt_beats is
  'Beats of alternation evidence required before demoting. Dart default 8, clamp [4, 32].';
comment on column public.dsp_version_config.native_octave_sticky_frames is
  'Consecutive frames a clean 2x/0.5x challenger must persist before the output blend accepts it (~3 s at 45 Hz). Dart default 135, clamp [45, 450].';
comment on column public.dsp_version_config.native_ts_comp_enabled is
  'AudioTimestamp capture-latency compensation of emitted feature timestamps (0 disables). Dart default 1, clamp [0, 1].';
comment on column public.dsp_version_config.native_whitening_enabled is
  'Per-bin adaptive whitening before the OSF diff (0 disables). Dart default 0, clamp [0, 1].';
comment on column public.dsp_version_config.native_adaptive_osf_enabled is
  ' Dart default 1, clamp [0, 1].';
comment on column public.dsp_version_config.native_alt_bass_ratio is
  'Octave demotion additionally requires bass alternation: weak-parity bass < ratio x strong-parity bass. 1.0 = guard off (default since 2026-07-06: sustained basslines defeat the level-based guard and pin the grid at 2x tempo). Dart default 1.0, clamp [0.2, 1.0].';

-- No values set: this migration only unlocks.
