-- Fix beta_dsp_log append trigger — 2026-07-26
--
-- `beta_dsp_log_append_arrays()` covered only 31 of the 58 array columns. Every
-- column it does NOT name is written by the plain UPDATE, i.e. **replaced** with
-- the newest 2-minute chunk instead of appended. After the first flush those
-- columns hold only the tail of the session and are shifted relative to
-- bpm/rms/swap_count — so every `unnest(bpm, gate_pass_pct)`-style timeline
-- query over a multi-flush session was silently wrong.
--
-- 27 columns added below. Element types differ (real[], float8[], smallint[],
-- integer[], text[]); the take-helpers only come in float8/int4/text/jsonb
-- flavours, so the narrow types are cast in and assigned back out.
--
-- No app change needed. Old rows stay truncated — they cannot be recovered.
--
-- Revert: re-apply the previous definition from git history.

create or replace function public.beta_dsp_log_append_arrays()
returns trigger
language plpgsql
set search_path to 'public', 'pg_catalog'
as $function$
declare n integer;
begin
  if tg_op = 'INSERT' then
    new.flush_offset := null;
    return new;
  end if;
  n := coalesce(new.flush_offset, 0);

  -- float8[] / real[] via float_arr_take
  new.t_s             := float_arr_take(old.t_s,            n) || coalesce(new.t_s,            '{}'::float[]);
  new.bpm             := float_arr_take(old.bpm,            n) || coalesce(new.bpm,            '{}'::float[]);
  new.bpm_conf        := float_arr_take(old.bpm_conf,       n) || coalesce(new.bpm_conf,       '{}'::float[]);
  new.is_beat_pct     := float_arr_take(old.is_beat_pct,    n) || coalesce(new.is_beat_pct,    '{}'::float[]);
  new.energy          := float_arr_take(old.energy,         n) || coalesce(new.energy,         '{}'::float[]);
  new.rms             := float_arr_take(old.rms,            n) || coalesce(new.rms,            '{}'::float[]);
  new.centroid        := float_arr_take(old.centroid,       n) || coalesce(new.centroid,       '{}'::float[]);
  new.agc_gain        := float_arr_take(old.agc_gain,       n) || coalesce(new.agc_gain,       '{}'::float[]);
  new.osf             := float_arr_take(old.osf,            n) || coalesce(new.osf,            '{}'::float[]);
  new.osf_max         := float_arr_take(old.osf_max,        n) || coalesce(new.osf_max,        '{}'::float[]);
  new.silent_pct      := float_arr_take(old.silent_pct,     n) || coalesce(new.silent_pct,     '{}'::float[]);
  new.rms_db          := float_arr_take(old.rms_db,         n) || coalesce(new.rms_db,         '{}'::float[]);
  new.bpm_vel_avg     := float_arr_take(old.bpm_vel_avg,    n) || coalesce(new.bpm_vel_avg,    '{}'::float[]);
  new.bpm_vel_max     := float_arr_take(old.bpm_vel_max,    n) || coalesce(new.bpm_vel_max,    '{}'::float[]);
  new.freeze_pct      := float_arr_take(old.freeze_pct,     n) || coalesce(new.freeze_pct,     '{}'::float[]);
  new.pulse_conf_avg  := float_arr_take(old.pulse_conf_avg, n) || coalesce(new.pulse_conf_avg, '{}'::float[]);
  new.locked_pct      := float_arr_take(old.locked_pct,     n) || coalesce(new.locked_pct,     '{}'::float[]);
  new.drifting_pct    := float_arr_take(old.drifting_pct,   n) || coalesce(new.drifting_pct,   '{}'::float[]);
  new.searching_pct   := float_arr_take(old.searching_pct,  n) || coalesce(new.searching_pct,  '{}'::float[]);
  new.steady_pct      := float_arr_take(old.steady_pct,     n) || coalesce(new.steady_pct,     '{}'::float[]);
  new.buildup_pct     := float_arr_take(old.buildup_pct,    n) || coalesce(new.buildup_pct,    '{}'::float[]);
  new.drop_pct        := float_arr_take(old.drop_pct,       n) || coalesce(new.drop_pct,       '{}'::float[]);
  new.break_pct       := float_arr_take(old.break_pct,      n) || coalesce(new.break_pct,      '{}'::float[]);
  new.pipeline_susp_pct := float_arr_take(old.pipeline_susp_pct, n) || coalesce(new.pipeline_susp_pct, '{}'::float[]);
  new.plugin_frozen_pct := float_arr_take(old.plugin_frozen_pct, n) || coalesce(new.plugin_frozen_pct, '{}'::float[]);

  -- added 2026-07-26 — these were being replaced, not appended
  new.a2v_lat_avg_ms       := float_arr_take(old.a2v_lat_avg_ms,       n) || coalesce(new.a2v_lat_avg_ms,       '{}'::float[]);
  new.a2v_lat_max_ms       := float_arr_take(old.a2v_lat_max_ms,       n) || coalesce(new.a2v_lat_max_ms,       '{}'::float[]);
  new.battery_pct          := float_arr_take(old.battery_pct,          n) || coalesce(new.battery_pct,          '{}'::float[]);
  new.frame_drop_pct       := float_arr_take(old.frame_drop_pct,       n) || coalesce(new.frame_drop_pct,       '{}'::float[]);
  new.frame_p95_ms         := float_arr_take(old.frame_p95_ms,         n) || coalesce(new.frame_p95_ms,         '{}'::float[]);
  new.gate_knee_margin_avg := float_arr_take(old.gate_knee_margin_avg, n) || coalesce(new.gate_knee_margin_avg, '{}'::float[]);
  new.gate_mask_avg        := float_arr_take(old.gate_mask_avg,        n) || coalesce(new.gate_mask_avg,        '{}'::float[]);
  new.gate_nf_avg          := float_arr_take(old.gate_nf_avg,          n) || coalesce(new.gate_nf_avg,          '{}'::float[]);
  new.gate_pass_pct        := float_arr_take(old.gate_pass_pct,        n) || coalesce(new.gate_pass_pct,        '{}'::float[]);
  new.gate_snr_avg         := float_arr_take(old.gate_snr_avg,         n) || coalesce(new.gate_snr_avg,         '{}'::float[]);
  new.bass_ratio_avg       := float_arr_take(old.bass_ratio_avg,       n) || coalesce(new.bass_ratio_avg,       '{}'::float[]);
  new.clarity              := float_arr_take(old.clarity,              n) || coalesce(new.clarity,              '{}'::float[]);
  new.fade_pct             := float_arr_take(old.fade_pct,             n) || coalesce(new.fade_pct,             '{}'::float[]);
  new.hpr                  := float_arr_take(old.hpr,                  n) || coalesce(new.hpr,                  '{}'::float[]);
  new.music_conf           := float_arr_take(old.music_conf,           n) || coalesce(new.music_conf,           '{}'::float[]);
  new.novelty              := float_arr_take(old.novelty,              n) || coalesce(new.novelty,              '{}'::float[]);
  new.onset_density        := float_arr_take(old.onset_density,        n) || coalesce(new.onset_density,        '{}'::float[]);
  new.presence_avg         := float_arr_take(old.presence_avg,         n) || coalesce(new.presence_avg,         '{}'::float[]);
  new.rms_range            := float_arr_take(old.rms_range,            n) || coalesce(new.rms_range,            '{}'::float[]);

  -- integer[] / smallint[] via int_arr_take
  new.swap_count           := int_arr_take(old.swap_count,           n) || coalesce(new.swap_count,           '{}'::integer[]);
  new.freeze_escapes       := int_arr_take(old.freeze_escapes,       n) || coalesce(new.freeze_escapes,       '{}'::integer[]);
  new.kick_refractories    := int_arr_take(old.kick_refractories,    n) || coalesce(new.kick_refractories,    '{}'::integer[]);
  new.soft_resets          := int_arr_take(old.soft_resets,          n) || coalesce(new.soft_resets,          '{}'::integer[]);
  new.boredom_force_events := int_arr_take(old.boredom_force_events, n) || coalesce(new.boredom_force_events, '{}'::integer[]);
  new.boredom_soft_events  := int_arr_take(old.boredom_soft_events,  n) || coalesce(new.boredom_soft_events,  '{}'::integer[]);
  new.a2v_lat_samples      := int_arr_take(old.a2v_lat_samples,      n) || coalesce(new.a2v_lat_samples,      '{}'::integer[]);
  new.force_swaps          := int_arr_take(old.force_swaps,          n) || coalesce(new.force_swaps,          '{}'::integer[]);
  new.latency_ms           := int_arr_take(old.latency_ms,           n) || coalesce(new.latency_ms,           '{}'::integer[]);
  new.tg_rejects           := int_arr_take(old.tg_rejects,           n) || coalesce(new.tg_rejects,           '{}'::integer[]);
  new.transitions          := int_arr_take(old.transitions,          n) || coalesce(new.transitions,          '{}'::integer[]);
  new.beat_state           := int_arr_take(old.beat_state::integer[], n) || coalesce(new.beat_state::integer[], '{}'::integer[]);
  new.thermal              := int_arr_take(old.thermal::integer[],    n) || coalesce(new.thermal::integer[],    '{}'::integer[]);

  -- text[] / jsonb
  new.effect_rec := text_arr_take(old.effect_rec, n) || coalesce(new.effect_rec, '{}'::text[]);
  new.bands      := jsonb_take(old.bands, n) || coalesce(new.bands, '[]'::jsonb);

  new.flush_offset := null;
  return new;
end $function$;
