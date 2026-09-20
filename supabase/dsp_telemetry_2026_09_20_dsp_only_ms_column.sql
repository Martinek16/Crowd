-- Log the native DSP cost that is actually the DSP cost — 2026-09-20
--
-- `avg_dsp_ms` has never measured processing on Android. AudioReactivePlugin
-- takes its start timestamp BEFORE the blocking `AudioRecord.read`, so the
-- figure is dominated by the ~10.667 ms hop wait (512 samples at 48 kHz) and is
-- approximately constant whatever the DSP does. Nothing could be concluded from
-- it, and nothing was: there is no number today that says how much of the audio
-- thread's per-buffer budget the pipeline spends.
--
-- `dsp_only_ms` is that number. It is timed from inside `processFrame`, covers
-- the whole frame (sub-bass FFT, 512-point FFT, bands, OSF, flux, tempo
-- tracking and the feature emit) and excludes the read. Held against the
-- 10.667 ms hop it states the headroom directly: a window mean near 10 ms means
-- the thread is out of room, and everything in PERFORMANCE.md that proposes to
-- make the native path cheaper (#5 Goertzel sub-bass, #11 twiddle table) is
-- gated on reading this first.
--
-- `avg_dsp_ms` is left exactly as it is — it keeps its history and its meaning,
-- such as that meaning is. On iOS `dsp_only_ms` stays 0: capture there runs in
-- an `installTap` callback with no blocking read, so `avg_dsp_ms` is already
-- processing time.
--
-- ZERO behaviour change: additive nullable array column, same shape as the other
-- per-window parallel arrays. Old app versions simply never write it.
--
-- Revert:
--   alter table public.beta_dsp_log drop column if exists dsp_only_ms;

alter table public.beta_dsp_log
  add column if not exists dsp_only_ms double precision[];

comment on column public.beta_dsp_log.dsp_only_ms is
  'Per-2s-window average of the native processFrame time in ms/buffer, measured '
  'WITHOUT the blocking capture read (Android only; 0/null on iOS and on builds '
  'before 1.6.4). The per-buffer budget is 10.667 ms at 48 kHz / 512. Parallel '
  'to bpm/rms/swap_count — unnest together. Not to be confused with avg_dsp_ms, '
  'which on Android includes the hop wait and is not a processing figure.';

-- The append trigger must name the column too. Every array column it does NOT
-- name is REPLACED by the newest chunk on each mid-session flush instead of
-- appended, which would leave dsp_only_ms holding only the tail of the session
-- and shifted relative to bpm/rms/swap_count (the 2026-07-26 migration exists
-- because 27 columns were in exactly that state). Definition below is the live
-- one with a single line added.

CREATE OR REPLACE FUNCTION public.beta_dsp_log_append_arrays()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare n integer;
begin
  if tg_op = 'INSERT' then
    new.flush_offset := null;
    return new;
  end if;
  n := coalesce(new.flush_offset, 0);

  new.t_s             := float_arr_take(old.t_s,            n) || coalesce(new.t_s,            '{}'::float[]);
  new.bpm             := float_arr_take(old.bpm,            n) || coalesce(new.bpm,            '{}'::float[]);
  new.bpm_conf        := float_arr_take(old.bpm_conf,       n) || coalesce(new.bpm_conf,       '{}'::float[]);
  new.is_beat_pct     := float_arr_take(old.is_beat_pct,    n) || coalesce(new.is_beat_pct,    '{}'::float[]);
  new.src_nat         := float_arr_take(old.src_nat,        n) || coalesce(new.src_nat,        '{}'::float[]);
  new.dart_bpm        := float_arr_take(old.dart_bpm,       n) || coalesce(new.dart_bpm,       '{}'::float[]);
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

  new.a2v_lat_avg_ms       := float_arr_take(old.a2v_lat_avg_ms,       n) || coalesce(new.a2v_lat_avg_ms,       '{}'::float[]);
  new.a2v_lat_max_ms       := float_arr_take(old.a2v_lat_max_ms,       n) || coalesce(new.a2v_lat_max_ms,       '{}'::float[]);
  new.battery_pct          := float_arr_take(old.battery_pct,          n) || coalesce(new.battery_pct,          '{}'::float[]);
  new.frame_drop_pct       := float_arr_take(old.frame_drop_pct,       n) || coalesce(new.frame_drop_pct,       '{}'::float[]);
  new.frame_p95_ms         := float_arr_take(old.frame_p95_ms,         n) || coalesce(new.frame_p95_ms,         '{}'::float[]);
  new.gate_knee_margin_avg := float_arr_take(old.gate_knee_margin_avg, n) || coalesce(new.gate_knee_margin_avg, '{}'::float[]);
  new.gate_mask_avg        := float_arr_take(old.gate_mask_avg,        n) || coalesce(new.gate_mask_avg,        '{}'::float[]);
  new.gate_nf_avg          := float_arr_take(old.gate_nf_avg,          n) || coalesce(new.gate_nf_avg,          '{}'::float[]);
  new.gate_pass_pct        := float_arr_take(old.gate_pass_pct,        n) || coalesce(new.gate_pass_pct,        '{}'::float[]);
  new.dsp_only_ms          := float_arr_take(old.dsp_only_ms,          n) || coalesce(new.dsp_only_ms,          '{}'::float[]);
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

  new.effect_rec := text_arr_take(old.effect_rec, n) || coalesce(new.effect_rec, '{}'::text[]);
  new.bands      := jsonb_take(old.bands, n) || coalesce(new.bands, '[]'::jsonb);

  new.flush_offset := null;
  return new;
end $function$;
