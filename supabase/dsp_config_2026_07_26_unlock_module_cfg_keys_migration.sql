-- Unlock module-level remote config keys — 2026-07-26
--
-- The earlier registry unlock covered the 136 keys in `DspParams`. It did NOT
-- cover keys that modules read straight out of the raw cfg map in their own
-- `applyRemoteConfig()` (same pattern as `clar_icon_*`): a generator that walks
-- the registry cannot see them.
--
-- 83 such keys had no column, i.e. they were hard-locked to their Dart default
-- and untunable in the field. Among them the whole `toa_*` tempo-octave
-- arbiter, `tg_*` transient guard, `bdm_*` drift monitor, the `bc_bias_*` gains
-- (only `bc_bias_enabled` existed), and `se_color_min_gap_*` / `se_color_stride_enabled`.
--
-- Source of truth: grep -rhoE "cfg\['[a-z0-9_]+'\]" lib  minus  existing columns.
--
-- Additive only. Every new column is NULL, and `applyMap()` ignores NULL, so
-- this changes no behaviour on any device.
--
-- Revert: alter table dsp_version_config drop column if exists <name>;

alter table public.dsp_version_config
  add column if not exists aa_nf_abs_min double precision,
  add column if not exists aa_nf_adapt_enabled double precision,
  add column if not exists aa_nf_floor_mult double precision,
  add column if not exists bc_accent_alpha double precision,
  add column if not exists bc_accent_margin double precision,
  add column if not exists bc_accent_stable_bars double precision,
  add column if not exists bc_bias_ema_alpha double precision,
  add column if not exists bc_bias_gain double precision,
  add column if not exists bc_bias_max_ms double precision,
  add column if not exists bc_bias_max_step_ms double precision,
  add column if not exists bc_bias_min_samples double precision,
  add column if not exists bc_bias_stale_ms double precision,
  add column if not exists bc_consensus_agree_bpm double precision,
  add column if not exists bc_consensus_boost double precision,
  add column if not exists bc_consensus_disagree_bpm double precision,
  add column if not exists bc_consensus_min_conf double precision,
  add column if not exists bc_consensus_suppress double precision,
  add column if not exists bc_downbeat_anchor double precision,
  add column if not exists bc_fast_relock_conf double precision,
  add column if not exists bc_locked_corr_disagree double precision,
  add column if not exists bc_octave_min_conf double precision,
  add column if not exists bc_soft_confirm_delta double precision,
  add column if not exists bc_soft_miss_bonus double precision,
  add column if not exists bc_warmup_confirm_drifting double precision,
  add column if not exists bc_warmup_ms double precision,
  add column if not exists bc_warmup_music_anchored double precision,
  add column if not exists bdm_lock_loss_ms double precision,
  add column if not exists bdm_min_samples double precision,
  add column if not exists bdm_nudge_ms double precision,
  add column if not exists brand_amplitude double precision,
  add column if not exists brand_enabled double precision,
  add column if not exists btd_ioi_tol double precision,
  add column if not exists btd_loud_tol double precision,
  add column if not exists btd_min_main double precision,
  add column if not exists btd_min_side double precision,
  add column if not exists btd_warmup_allow double precision,
  add column if not exists conf_accept double precision,
  add column if not exists se_beatless_lowconf_enabled double precision,
  add column if not exists se_color_min_gap_enabled double precision,
  add column if not exists se_color_min_gap_frac double precision,
  add column if not exists se_color_stride_enabled double precision,
  add column if not exists se_energy_pulse_enabled double precision,
  add column if not exists se_energy_pulse_min_gap_ms double precision,
  add column if not exists se_fire_lead_ms double precision,
  add column if not exists se_freeze_hard_force double precision,
  add column if not exists se_freeze_hard_mult double precision,
  add column if not exists se_grid_quant_enabled double precision,
  add column if not exists se_grid_quant_margin double precision,
  add column if not exists se_grid_quant_min_ms double precision,
  add column if not exists se_lat_cal_enabled double precision,
  add column if not exists se_lead_auto_enabled double precision,
  add column if not exists se_locked_free_run_enabled double precision,
  add column if not exists se_locked_grid_drives double precision,
  add column if not exists se_pulse_gain double precision,
  add column if not exists se_rms_gate_abs_floor double precision,
  add column if not exists se_rms_gate_close_k double precision,
  add column if not exists se_rms_gate_enabled double precision,
  add column if not exists se_rms_gate_open_k double precision,
  add column if not exists se_rms_gate_rise_tau_ms double precision,
  add column if not exists se_strict_onbeat double precision,
  add column if not exists se_stride_anchor_downbeat double precision,
  add column if not exists se_stride_band_min_ms double precision,
  add column if not exists se_stride_enabled double precision,
  add column if not exists se_stride_hyst_ms double precision,
  add column if not exists se_unified_chain_enabled double precision,
  add column if not exists se_v2_rescue_enabled double precision,
  add column if not exists se_watchdog_enabled double precision,
  add column if not exists se_watchdog_max_hold_ms double precision,
  -- These three are NOT read as `num`: the two flags are compared as
  -- `?.toString() != 'false'` and the pct goes through `int.tryParse`. A
  -- double column would stringify as "0" / "50.0" and never match, so they get
  -- boolean / integer types instead.
  add column if not exists telemetry_heavy_enabled boolean,
  add column if not exists telemetry_pause_flush boolean,
  add column if not exists telemetry_sample_pct integer,
  add column if not exists tg_phase_tol double precision,
  add column if not exists tg_required double precision,
  add column if not exists tg_window_ms double precision,
  add column if not exists toa_enabled double precision,
  add column if not exists toa_gap_ms double precision,
  add column if not exists toa_hold_ms double precision,
  add column if not exists toa_min_conf double precision,
  add column if not exists toa_refractory_ms double precision,
  add column if not exists toa_tol double precision,
  add column if not exists tx_takeover_hold_ms double precision,
  add column if not exists ugoff_onset_min double precision;
