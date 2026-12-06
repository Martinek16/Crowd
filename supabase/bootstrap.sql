-- =============================================================================
-- Crowd — full database bootstrap (single-run schema)
-- =============================================================================
-- Stands up an empty Supabase/Postgres project to the exact schema the app +
-- webapp expect: tables, indexes, helper/trigger functions, array-append
-- triggers, analytics views, RLS + policies. Data is NOT included — schema only.
--
-- Usage (fresh project): run this once in the SQL editor (or `supabase db`).
-- Idempotent-ish: uses IF NOT EXISTS / CREATE OR REPLACE so a re-run is safe.
--
-- This file supersedes the ~35 incremental supabase/*.sql migrations. Generated
-- from the live schema on 2026-07-17. Keep it as the single source of truth;
-- new columns append here (and in a dated migration if applied to a live DB).
-- =============================================================================

create extension if not exists pgcrypto;

-- =============================================================================
-- 1. Helper functions (array/jsonb slicers used by the append triggers)
-- =============================================================================

create or replace function public.float_arr_take(arr double precision[], n integer)
returns double precision[] language plpgsql immutable set search_path to 'public' as $$
declare k integer := greatest(coalesce(n, 0), 0);
begin
  if arr is null or k = 0 then return '{}'::float[]; end if;
  return arr[1:k];
end;
$$;

create or replace function public.int_arr_take(arr integer[], n integer)
returns integer[] language plpgsql immutable set search_path to 'public' as $$
declare k integer := greatest(coalesce(n, 0), 0);
begin
  if arr is null or k = 0 then return '{}'::integer[]; end if;
  return arr[1:k];
end;
$$;

create or replace function public.text_arr_take(arr text[], n integer)
returns text[] language plpgsql immutable set search_path to 'public' as $$
declare k integer := greatest(coalesce(n, 0), 0);
begin
  if arr is null or k = 0 then return '{}'::text[]; end if;
  return arr[1:k];
end;
$$;

create or replace function public.jsonb_take(arr jsonb, n integer)
returns jsonb language sql immutable set search_path to 'public' as $$
  select case
    when arr is null                   then '[]'::jsonb
    when n   is null or n <= 0          then '[]'::jsonb
    when n  >= jsonb_array_length(arr)  then arr
    else coalesce(
      (select jsonb_agg(e order by i)
         from jsonb_array_elements(arr) with ordinality t(e, i)
        where i <= n),
      '[]'::jsonb)
  end;
$$;

-- =============================================================================
-- 2. Utility functions
-- =============================================================================

create or replace function public.get_db_size_bytes()
returns bigint language sql stable security definer set search_path to 'public' as $$
  select pg_database_size(current_database());
$$;

create or replace function public.exec_sql_audit(query text)
returns jsonb language plpgsql security definer
set search_path to 'public', 'pg_catalog', 'information_schema' as $$
declare
  result jsonb;
  trimmed text;
begin
  trimmed := lower(btrim(query));
  if not (trimmed like 'select%' or trimmed like 'with%' or trimmed like 'explain%') then
    raise exception 'Only SELECT / WITH / EXPLAIN queries are allowed (got: %)', left(trimmed, 40);
  end if;
  execute 'SELECT COALESCE(to_jsonb(array_agg(row_to_json(t))), ''[]''::jsonb) FROM (' || query || ') t'
    into result;
  return result;
end $$;

-- Auto-enable RLS on any new public table (defence in depth).
create or replace function public.rls_auto_enable()
returns event_trigger language plpgsql security definer set search_path to 'pg_catalog' as $$
declare cmd record;
begin
  for cmd in
    select * from pg_event_trigger_ddl_commands()
    where command_tag in ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      and object_type in ('table','partitioned table')
  loop
    if cmd.schema_name = 'public' then
      begin
        execute format('alter table if exists %s enable row level security', cmd.object_identity);
      exception when others then
        raise log 'rls_auto_enable: failed on %', cmd.object_identity;
      end;
    end if;
  end loop;
end $$;

-- Admin-only SECURITY DEFINER helpers must not be RPC-callable by app roles.
-- Postgres grants EXECUTE to PUBLIC by default, so revoke from public (covers anon/authenticated).
revoke execute on function public.get_db_size_bytes()  from public;
revoke execute on function public.exec_sql_audit(text) from public;
revoke execute on function public.rls_auto_enable()    from public;

-- =============================================================================
-- 3. Trigger functions (array-append on flush)
-- =============================================================================

create or replace function public.beta_beat_events_append_arrays()
returns trigger language plpgsql set search_path to 'public' as $$
declare n integer;
begin
  if tg_op = 'INSERT' then
    new.flush_offset := null;
    return new;
  end if;
  n := coalesce(new.flush_offset, 0);
  new.t_s      := float_arr_take(old.t_s,      n) || coalesce(new.t_s,      '{}'::float[]);
  new.osf      := float_arr_take(old.osf,      n) || coalesce(new.osf,      '{}'::float[]);
  new.bpm_conf := float_arr_take(old.bpm_conf, n) || coalesce(new.bpm_conf, '{}'::float[]);
  new.bpm      := float_arr_take(old.bpm,      n) || coalesce(new.bpm,      '{}'::float[]);
  new.bass     := float_arr_take(old.bass,     n) || coalesce(new.bass,     '{}'::float[]);
  new.treble   := float_arr_take(old.treble,   n) || coalesce(new.treble,   '{}'::float[]);
  new.bands    := jsonb_take(old.bands, n)        || coalesce(new.bands,    '[]'::jsonb);
  new.section  := text_arr_take(old.section, n)   || coalesce(new.section,  '{}'::text[]);
  new.clk      := text_arr_take(old.clk,     n)   || coalesce(new.clk,      '{}'::text[]);
  new.flush_offset := null;
  return new;
end $$;

create or replace function public.beta_dsp_log_append_arrays()
returns trigger language plpgsql set search_path to 'public' as $$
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
  new.swap_count           := int_arr_take(old.swap_count,           n) || coalesce(new.swap_count,           '{}'::integer[]);
  new.freeze_escapes       := int_arr_take(old.freeze_escapes,       n) || coalesce(new.freeze_escapes,       '{}'::integer[]);
  new.kick_refractories    := int_arr_take(old.kick_refractories,    n) || coalesce(new.kick_refractories,    '{}'::integer[]);
  new.soft_resets          := int_arr_take(old.soft_resets,          n) || coalesce(new.soft_resets,          '{}'::integer[]);
  new.boredom_force_events := int_arr_take(old.boredom_force_events, n) || coalesce(new.boredom_force_events, '{}'::integer[]);
  new.boredom_soft_events  := int_arr_take(old.boredom_soft_events,  n) || coalesce(new.boredom_soft_events,  '{}'::integer[]);
  -- added 2026-07-26 — these 27 were missing, so every flush replaced them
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
  new.a2v_lat_samples      := int_arr_take(old.a2v_lat_samples,      n) || coalesce(new.a2v_lat_samples,      '{}'::integer[]);
  new.force_swaps          := int_arr_take(old.force_swaps,          n) || coalesce(new.force_swaps,          '{}'::integer[]);
  new.latency_ms           := int_arr_take(old.latency_ms,           n) || coalesce(new.latency_ms,           '{}'::integer[]);
  new.tg_rejects           := int_arr_take(old.tg_rejects,           n) || coalesce(new.tg_rejects,           '{}'::integer[]);
  new.transitions          := int_arr_take(old.transitions,          n) || coalesce(new.transitions,          '{}'::integer[]);
  new.beat_state           := int_arr_take(old.beat_state::integer[], n) || coalesce(new.beat_state::integer[], '{}'::integer[]);
  new.thermal              := int_arr_take(old.thermal::integer[],    n) || coalesce(new.thermal::integer[],    '{}'::integer[]);
  new.effect_rec := text_arr_take(old.effect_rec, n) || coalesce(new.effect_rec, '{}'::text[]);
  new.bands := jsonb_take(old.bands, n) || coalesce(new.bands, '[]'::jsonb);
  new.flush_offset := null;
  return new;
end $$;

-- =============================================================================
-- 4. Tables
-- =============================================================================

create table if not exists public.app_sessions (
  id uuid primary key default gen_random_uuid(),
  session_id text unique not null,
  device_id text not null,
  platform text check (platform = any (array['android','ios'])),
  app_version text,
  app_build text,
  role text check (role = any (array['solo','host','client'])),
  effect_style text,
  palette text,
  event_code text,
  peak_members integer,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  duration_s integer,
  venue_profile text,
  device_grade text,
  has_native_dsp boolean,
  device_model text,
  os_version text,
  cpu_score integer,
  refresh_rate double precision,
  events jsonb default '[]'::jsonb,
  frame_p95_ms real,
  frame_drop_pct real,
  report jsonb,
  battery_start real,
  battery_end real,
  battery_drain_pct_hr real,
  thermal_peak text,
  low_power_mode boolean,
  audio_sample_rate integer,
  audio_buffer_size integer,
  audio_source text,
  telemetry_tier integer,
  heavy_reasons text[],
  manufacturer text,
  api_level integer,
  group_session_id text
);

create index if not exists idx_app_sessions_group_session_id
  on public.app_sessions (group_session_id)
  where group_session_id is not null;

create table if not exists public.feedback (
  id uuid primary key default gen_random_uuid(),
  device_id text not null,
  session_id text references public.app_sessions(session_id) on delete set null,
  message text not null,
  category text check (category = any (array['bug','feature','audio','group','other'])),
  app_version text,
  platform text check (platform = any (array['android','ios'])),
  created_at timestamptz not null default now(),
  contact text
);

create table if not exists public.beta_testers (
  id uuid primary key default gen_random_uuid(),
  device_id text unique not null,
  platform text check (platform = any (array['android','ios'])),
  app_version text,
  opted_in_at timestamptz not null default now(),
  device_model text,
  manufacturer text,
  os_version text,
  api_level integer,
  cpu_score integer,
  refresh_rate double precision,
  wifi_aware boolean,
  device_grade text
);

create table if not exists public.beta_dsp_log (
  session_id text primary key references public.app_sessions(session_id) on delete cascade,
  t_s integer[],
  bpm real[],
  bpm_conf real[],
  is_beat_pct real[],
  energy real[],
  rms real[],
  bands jsonb,
  centroid real[],
  agc_gain real[],
  updated_at timestamptz not null default now(),
  role text default 'solo',
  packet_loss integer default 0,
  total_packets integer default 0,
  osf double precision[],
  osf_max double precision[],
  silent_pct double precision[],
  rms_db real[],
  bpm_vel_avg real[],
  bpm_vel_max real[],
  freeze_pct real[],
  pulse_conf_avg real[],
  locked_pct real[],
  drifting_pct real[],
  searching_pct real[],
  swap_count smallint[],
  freeze_escapes smallint[],
  kick_refractories smallint[],
  latency_ms integer[],
  music_conf double precision[],
  onset_density double precision[],
  hpr double precision[],
  novelty double precision[],
  rms_range double precision[],
  clarity double precision[],
  transitions integer[],
  fade_pct double precision[],
  beat_state smallint[],
  effect_rec text[],
  summary jsonb,
  pipeline_susp_pct numeric[],
  soft_resets integer[],
  plugin_frozen_pct numeric[],
  boredom_force_events integer[],
  boredom_soft_events integer[],
  steady_pct numeric[],
  buildup_pct numeric[],
  drop_pct numeric[],
  break_pct numeric[],
  tg_rejects integer[],
  presence_avg double precision[],
  bass_ratio_avg double precision[],
  flush_offset integer,
  battery_pct real[],
  thermal smallint[],
  a2v_lat_avg_ms real[] default '{}'::real[],
  a2v_lat_max_ms real[] default '{}'::real[],
  a2v_lat_samples integer[] default '{}'::integer[],
  frame_p95_ms real[],
  frame_drop_pct real[],
  force_swaps integer[] default '{}'::integer[],
  gate_snr_avg real[] default '{}'::real[],
  gate_mask_avg real[] default '{}'::real[],
  gate_nf_avg real[] default '{}'::real[],
  gate_knee_margin_avg real[] default '{}'::real[],
  gate_pass_pct real[] default '{}'::real[],
  dsp_only_ms double precision[]
);

create table if not exists public.beta_beat_events (
  session_id text primary key references public.app_sessions(session_id) on delete cascade,
  created_at timestamptz not null default now(),
  t_s double precision[] default '{}'::double precision[],
  osf double precision[] default '{}'::double precision[],
  bpm_conf double precision[] default '{}'::double precision[],
  bpm double precision[] default '{}'::double precision[],
  bass double precision[] default '{}'::double precision[],
  treble double precision[] default '{}'::double precision[],
  bands jsonb default '[]'::jsonb,
  section text[],
  clk text[] default '{}'::text[],
  flush_offset integer,
  conf_raw real[] default '{}'::real[],
  bass_raw real[] default '{}'::real[]
);

create table if not exists public.beta_session_ratings (
  id uuid primary key default gen_random_uuid(),
  session_id text not null references public.app_sessions(session_id) on delete cascade,
  device_id text not null,
  rating smallint not null check (rating >= 1 and rating <= 5),
  comment text,
  created_at timestamptz not null default now()
);

create table if not exists public.crash_reports (
  id uuid primary key default gen_random_uuid(),
  device_id text not null,
  session_id text references public.app_sessions(session_id) on delete set null,
  screen text,
  error text,
  stack_trace text,
  app_version text,
  platform text,
  device_model text,
  os_version text,
  created_at timestamptz default now()
);
comment on table public.crash_reports is 'Flutter / platform crash stack traces. Inserted by mobile app via SupabaseService.sendCrashReport().';

create table if not exists public.remote_config (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);

create table if not exists public.events (
  code text primary key,
  name text not null,
  icon text,
  description text,
  starts_at timestamptz,
  ends_at timestamptz,
  venue text,
  city text,
  genre text,
  lineup text[],
  notices jsonb not null default '[]'::jsonb,
  is_locked boolean not null default false,
  pin text,
  max_guests integer not null default 100,
  created_at timestamptz not null default now()
);

create table if not exists public.org_events (
  id uuid primary key default gen_random_uuid(),
  device_id text not null,
  code text unique not null,
  name text not null,
  icon text not null default '??',
  created_at timestamptz not null default now(),
  last_opened_at timestamptz,
  settings jsonb not null default '{}'::jsonb,
  screens jsonb not null default '{}'::jsonb
);

create table if not exists public.org_presets (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.org_events(id),
  name text not null,
  effect integer not null default 0,
  palette text not null default 'energy',
  custom_colors jsonb,
  pinned boolean not null default false,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.org_sessions (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.org_events(id),
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  peak_members integer not null default 0,
  total_joins integer not null default 0
);

create table if not exists public.org_session_logs (
  id uuid primary key default gen_random_uuid(),
  session_id uuid references public.org_sessions(id),
  event_id uuid not null references public.org_events(id),
  created_at timestamptz not null default now(),
  peak_members integer not null default 0,
  total_joins integer not null default 0,
  duration_s integer not null default 0,
  log_data jsonb not null default '{}'::jsonb
);

create table if not exists public.org_users (
  id uuid primary key default gen_random_uuid(),
  username text unique not null,
  created_at timestamptz not null default now(),
  is_active boolean not null default true
);

create table if not exists public.join_attempts (
  id bigserial primary key,
  device_id text not null,
  event_code text,
  method text not null,
  result text not null,
  success boolean not null default false,
  latency_ms integer,
  transport text,
  app_version text not null,
  platform text not null check (platform = any (array['android','ios'])),
  created_at timestamptz not null default now(),
  side text not null default 'client'
);
comment on table public.join_attempts is 'Group-join funnel: one row per join attempt outcome. Inserted by mobile app via SupabaseService.sendJoinAttempt().';

create table if not exists public.dsp_config (
  id bigint generated always as identity primary key,
  min_app_version text,
  schema_version integer not null default 1,
  rollout_pct integer not null default 100 check (rollout_pct >= 0 and rollout_pct <= 100),
  active boolean not null default false,
  params jsonb not null,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.dsp_version_config (
  app_version text primary key,
  first_seen_at timestamptz default now(),
  notes text,
  thresh_base numeric,
  thresh_nudge numeric,
  thresh_min numeric,
  thresh_max numeric,
  thresh_bad_max_pct numeric,
  thresh_bad_min_pct numeric,
  thresh_window_n integer,
  bpm_range_min numeric,
  bpm_range_max numeric,
  bpm_smoothing numeric,
  bpm_decay_default numeric,
  bpm_max_missed integer,
  phase_snap_win numeric,
  phase_correction numeric,
  bc_bpm_min double precision,
  bc_bpm_max double precision,
  bc_blend_locked double precision,
  bc_blend_drifting double precision,
  bc_blend_searching double precision,
  bc_steer_locked double precision,
  bc_steer_drifting double precision,
  bc_steer_searching double precision,
  bc_corr_locked double precision,
  bc_corr_drifting double precision,
  bc_corr_searching double precision,
  bc_onset_thresh_locked double precision,
  bc_onset_thresh_drifting double precision,
  bc_onset_thresh_searching double precision,
  bc_refractory_pct double precision,
  bc_miss_locked integer,
  bc_miss_drifting integer,
  bc_confirm_drifting integer,
  bc_confirm_searching integer,
  bc_confirm_onset double precision,
  bc_velocity_alpha double precision,
  se_freeze_escape_ms integer,
  se_kick_refractory_ms integer,
  se_gap_floor_searching double precision,
  se_gap_floor_locked double precision,
  se_beat_gap_mult double precision,
  se_kick_boost_max double precision,
  se_warmup_conf_thresh double precision,
  se_pulse_conf_thresh double precision,
  se_flywheel_high double precision,
  se_flywheel_low double precision,
  sm_max_variance double precision,
  sm_min_conf_mean double precision,
  se_strong_osf double precision,
  se_strong_conf double precision,
  se_strong_sub_bass double precision,
  se_strong_min_gap double precision,
  se_groove_enabled double precision,
  se_groove_intensity_scale double precision,
  se_groove_min_stability double precision,
  se_presence_damp_thresh double precision,
  se_presence_damp_scale double precision,
  se_freeze_escape_energy double precision,
  clar_enabled double precision,
  clar_high_clarity double precision,
  clar_grid_trust_min double precision,
  clar_grid_trust_decay_ms double precision,
  clar_quiet_snr double precision,
  clar_loud_snr double precision,
  clar_dgi_relief double precision,
  dtn_enabled double precision,
  dtn_osf_percentile double precision,
  dtn_osf_floor double precision,
  grid_sync_enabled double precision,
  se_textural_novelty_enabled double precision,
  tx_min_hold_ms double precision,
  tx_max_hold_ms double precision,
  tx_ring double precision,
  tx_peak_k double precision,
  native_band_norm_enabled double precision,
  aa_tempo_dwell_enabled double precision,
  aa_pulse_win_hi double precision,
  aa_pulse_win_mid double precision,
  aa_pulse_win_lo double precision,
  aa_native_gate_enabled double precision,
  aa_native_gate_conf double precision,
  aa_native_gate_clarity double precision,
  se_min_gap_enabled double precision,
  se_min_gap_ms double precision,
  se_freeze_escape_gated double precision,
  se_freeze_escape_clarity_min double precision,
  hb_fold_enabled double precision,
  hb_fold_min_bpm double precision,
  hb_fold_min_frac double precision,
  hb_fold_half_min double precision,
  hb_fold_half_max double precision,
  ts2_enabled double precision,
  ts2_window_ms double precision,
  ts2_max_rtt_ms double precision,
  ts2_slew_ms_per_s double precision,
  ts2_jump_ms double precision,
  ts2_burst_count double precision,
  ts2_burst_spacing_ms double precision,
  ts2_interval_ms double precision,
  swq_enabled double precision,
  swq_tol_ms double precision,
  swq_min_conf double precision,
  -- FlashLimiter (photosensitivity guard, last step of the render chain).
  fl_enabled double precision,
  fl_max_per_s double precision,
  fl_delta_l double precision,
  tfg_enabled double precision,
  tfg_drop_ratio double precision,
  tfg_min_hold_ms double precision,
  tfg_release_frac double precision,
  tfg_max_hold_ms double precision,
  se_phase_guard_enabled double precision,
  ab_split double precision,
  se_uc_locked_only double precision,
  se_pg_drifting double precision,
  cm_drifting double precision,
  cm_bar_lock double precision,
  bl_slow_bpm double precision,
  bl_fast_bpm double precision,
  bl_hold_ms double precision,
  bl_phase_gain double precision,
  bl_freq_gain double precision,
  bl_kick_gain double precision,
  bl_grid_gain_kick double precision,
  bl_kick_window double precision,
  bl_kick_thresh double precision,
  bl_coast_ms double precision,
  bl_acq_beats double precision,
  bl_acq_phase_gain double precision,
  bl_acq_tempo_alpha double precision,
  bl_jump_pct double precision,
  bl_jump_beats double precision,
  bl_stride_per_song double precision,
  bl_stride_split double precision,
  bc_antiphase double precision,
  bc_antiphase_ratio double precision,
  bc_antiphase_rolling double precision,
  bc_same_tempo_prior double precision,
  bl_jump_min_conf double precision,
  bl_src_consistency double precision,
  bl_src_tol double precision,
  bl_onset_phase double precision,
  bl_onset_conf_min double precision,
  bl_onset_mem_beats double precision,
  bl_onset_band double precision,
  bex_oct_release double precision,
  bex_oct_beats double precision,
  pulse_cap double precision,
  pll_tempo_inject double precision,
  sl_jump double precision,
  sl_hold_bars double precision,
  sl_stride double precision,
  sl_stride_l double precision,
  bl_steady_gain double precision,
  bl_steady_phase_gain double precision,
  brt_env double precision,
  bank_veto double precision,
  bank_veto_min_conf double precision,
  bank_veto_stable_ms double precision,
  bp_tempo_hold double precision,
  bp_hold_low double precision,
  bp_hold_bars double precision,
  bph_v2 double precision,
  bph_max_bars double precision,
  bph_miss_bars double precision,
  bph_stable_bars double precision,
  fast_start double precision,
  nb_v2 double precision,
  nb_v2_kick_mix double precision,
  pll_kick_phase double precision,
  cm_stride_two double precision,
  se_pg_window_lead double precision,
  se_pg_window_margin_ms double precision,
  se_pg_lag_skip_parked double precision,
  afl_min_lead_ms double precision,
  se_phase_guard_prox double precision,
  se_phase_guard_expiry double precision,
  se_ucm_grid_anchor double precision,
  fe_trust_gate double precision,
  fe_trust_conf_min double precision,
  fe_untrusted_gap_ms double precision,
  htg_enabled double precision,
  htg_min_bpm double precision,
  htg_strong double precision,
  htg_weak double precision,
  htg_hold_ms double precision,
  htg_window_beats integer,
  htg_refractory_ms double precision,
  htg_win_frac double precision,
  htg_onset_min double precision,
  se_weak_grace_beats double precision,
  bc_bias_enabled double precision,
  ugoff_enabled double precision,
  se_color_fold_min_ms double precision,
  se_color_stride_beats double precision,
  se_ucm_pulse_only double precision,
  se_ucm_max_hold_fires double precision,
  se_lead_target_early_ms double precision,
  native_superflux_enabled double precision,
  native_osf_beat_thresh double precision,
  native_adaptive_osf_ios double precision,
  aa_ng_knee double precision,
  native_adaptive_osf_floor double precision,
  native_silence_rms double precision,
  native_adaptive_osf_k double precision,
  aa_ng_slope double precision,
  ae_silence_thresh double precision,
  ae_presence_thresh double precision,
  vs_noise_gate_cutoff double precision,
  bd_snap_conf_floor double precision,
  bd_snap_confirm_windows double precision,
  bd_emit_arm_conf double precision,
  bd_emit_disarm_conf double precision,
  bd_env_gate double precision,
  bd_adaptive_ceiling double precision,
  bd_onset_gap_frac double precision,
  bd_mem_match_tol double precision,
  pd_factor_min double precision,
  pd_factor_max double precision,
  pd_flux_thresh_mult double precision,
  pd_strong_bypass_mult double precision,
  pd_conf_delta_w double precision,
  pd_conf_flux_w double precision,
  pd_conf_rhythm_w double precision,
  pd_prefer_slow_ratio double precision,
  pd_sub_bass_gate double precision,
  pd_refractory_lock_mult double precision,
  ag_attack double precision,
  ag_release double precision,
  ag_max_change double precision,
  ag_peak_clip double precision,
  aa_sub_bass_boost double precision,
  aa_energy_attack double precision,
  aa_energy_release double precision,
  aa_beat_conf_min double precision,
  aa_phase_int_conf double precision,
  aa_bpm_src_hyst_enabled double precision,
  aa_beat_intensity_floor double precision,
  aa_beat_intensity_fallback_floor double precision,
  aa_beat_intensity_halflife_ms double precision,
  aa_peak_release_per_sec double precision,
  se_rel_osf_mult double precision,
  se_phase_proximity double precision,
  sc_raise_half double precision,
  sc_raise_bar double precision,
  sc_lower_half double precision,
  sc_lower_full double precision,
  ae_masked_multiplier double precision,
  mbg_side_gap_beats double precision,
  mbg_main_min_gap_ms double precision,
  mbg_unknown_fallback double precision,
  pe_min_hold_ms double precision,
  pe_centroid_lerp double precision,
  pe_impact_decay_k double precision,
  pe_speed double precision,
  pe_thickness double precision,
  fe_flash_every_n double precision,
  fe_min_toggle_gap_ms double precision,
  vs_pre_beat_phase double precision,
  vs_beat_flash_decay_k double precision,
  vs_adaptive_beat_base double precision,
  ps_max_ms double precision,
  ps_system_latency_ms double precision,
  ps_fire_window_ms double precision,
  ps_schedule_bias_ms double precision,
  ms_beats_per_bar double precision,
  ms_drop_energy_delta double precision,
  ms_drop_sub_bass_delta double precision,
  ms_break_rms_mult double precision,
  ms_break_min_bars double precision,
  sr_osf_gate_lo double precision,
  sr_osf_gate_mid double precision,
  sr_osf_gate_hi double precision,
  sr_osf_gate_rel_k double precision,
  native_bass_veto_min double precision,
  native_refractory_pct double precision,
  native_refractory_min_ms double precision,
  native_octave_fix_enabled double precision,
  native_alt_ratio double precision,
  native_alt_min_bpm double precision,
  native_alt_beats double precision,
  native_octave_sticky_frames double precision,
  native_ts_comp_enabled double precision,
  native_whitening_enabled double precision,
  native_adaptive_osf_enabled double precision,
  native_alt_bass_ratio double precision,
  -- Module-level keys read straight from the raw cfg map in each module's
  -- applyRemoteConfig(), i.e. NOT in the DspParams registry — the generated
  -- block above cannot see them. Added 2026-07-26; before that they were
  -- hard-locked to their Dart defaults and untunable in the field.
  aa_nf_abs_min double precision,
  aa_nf_adapt_enabled double precision,
  aa_nf_floor_mult double precision,
  bc_accent_alpha double precision,
  bc_accent_margin double precision,
  bc_accent_stable_bars double precision,
  bc_bias_ema_alpha double precision,
  bc_bias_gain double precision,
  bc_bias_max_ms double precision,
  bc_bias_max_step_ms double precision,
  bc_bias_min_samples double precision,
  bc_bias_stale_ms double precision,
  bc_consensus_agree_bpm double precision,
  bc_consensus_boost double precision,
  bc_consensus_disagree_bpm double precision,
  bc_consensus_min_conf double precision,
  bc_consensus_suppress double precision,
  bc_downbeat_anchor double precision,
  bc_fast_relock_conf double precision,
  bc_locked_corr_disagree double precision,
  bc_octave_min_conf double precision,
  bc_soft_confirm_delta double precision,
  bc_soft_miss_bonus double precision,
  bc_warmup_confirm_drifting double precision,
  bc_warmup_ms double precision,
  bc_warmup_music_anchored double precision,
  bdm_lock_loss_ms double precision,
  bdm_min_samples double precision,
  bdm_nudge_ms double precision,
  brand_amplitude double precision,
  brand_enabled double precision,
  btd_ioi_tol double precision,
  btd_loud_tol double precision,
  btd_min_main double precision,
  btd_min_side double precision,
  btd_warmup_allow double precision,
  conf_accept double precision,
  se_beatless_lowconf_enabled double precision,
  se_color_min_gap_enabled double precision,
  se_color_min_gap_frac double precision,
  se_color_stride_enabled double precision,
  se_energy_pulse_enabled double precision,
  se_energy_pulse_min_gap_ms double precision,
  gs_state_sync double precision,
  se_fire_lead_ms double precision,
  se_freeze_hard_force double precision,
  se_freeze_hard_mult double precision,
  se_grid_quant_enabled double precision,
  se_grid_quant_margin double precision,
  se_grid_quant_min_ms double precision,
  se_lat_cal_enabled double precision,
  se_lead_auto_enabled double precision,
  se_locked_free_run_enabled double precision,
  se_locked_grid_drives double precision,
  aa_dwell_bypass_conf double precision,
  se_pulse_gain double precision,
  se_pulse_saturate double precision,
  se_rms_gate_abs_floor double precision,
  se_rms_gate_close_k double precision,
  se_rms_gate_enabled double precision,
  se_rms_gate_open_k double precision,
  se_rms_gate_rise_tau_ms double precision,
  se_strict_onbeat double precision,
  se_stride_anchor_downbeat double precision,
  se_stride_band_min_ms double precision,
  se_stride_enabled double precision,
  se_stride_hyst_ms double precision,
  se_unified_chain_enabled double precision,
  se_v2_rescue_enabled double precision,
  se_watchdog_enabled double precision,
  se_watchdog_max_hold_ms double precision,
  tg_phase_tol double precision,
  tg_required double precision,
  tg_window_ms double precision,
  noct_enabled double precision,
  noct_high_ratio double precision,
  noct_jitter double precision,
  noct_jitter_ms double precision,
  noct_ratio_15 double precision,
  noct_ratio_any double precision,
  toa_enabled double precision,
  toa_gap_ms double precision,
  toa_hold_ms double precision,
  toa_min_conf double precision,
  toa_refractory_ms double precision,
  toa_tol double precision,
  tx_takeover_hold_ms double precision,
  ugoff_onset_min double precision,
  -- Not read as `num`: the flags are compared as `?.toString() != 'false'` and
  -- the pct goes through `int.tryParse`, so these need boolean / integer.
  telemetry_heavy_enabled boolean,
  telemetry_pause_flush boolean,
  telemetry_sample_pct integer,
  -- Sound-quality coaching icon (read directly in visualizer_screen, not via
  -- the DspParams registry — hence outside the generated block above).
  clar_icon_enabled double precision,
  clar_icon_good double precision,
  clar_icon_bad double precision
);

-- =============================================================================
-- 5. Indexes
-- =============================================================================

create index if not exists idx_app_sessions_device_id on public.app_sessions using btree (device_id);
create index if not exists app_sessions_event_code_idx on public.app_sessions using btree (event_code);
create index if not exists idx_app_sessions_events on public.app_sessions using gin (events);
create index if not exists idx_app_sessions_started_at on public.app_sessions using btree (started_at desc);
create index if not exists idx_app_sessions_telemetry_tier on public.app_sessions using btree (telemetry_tier);
create index if not exists idx_app_sessions_report_score on public.app_sessions using btree (((report ->> 'score'::text)));
create index if not exists idx_app_sessions_report_lock on public.app_sessions using btree ((((report -> 'lock') ->> 'quality')));
create index if not exists idx_app_sessions_heavy_uploaded on public.app_sessions using btree ((((report -> 'tier') ->> 'heavy_uploaded')));

create index if not exists crash_reports_app_version_idx on public.crash_reports using btree (app_version, created_at desc);
create index if not exists crash_reports_created_at_idx on public.crash_reports using btree (created_at desc);
create index if not exists crash_reports_device_id_idx on public.crash_reports using btree (device_id, created_at desc);
create index if not exists crash_reports_error_idx on public.crash_reports using btree (error);

create index if not exists idx_join_attempts_created_at on public.join_attempts using btree (created_at desc);
create index if not exists idx_join_attempts_event_code on public.join_attempts using btree (event_code);
create index if not exists idx_join_attempts_side on public.join_attempts using btree (side);

create index if not exists idx_org_events_device_id on public.org_events using btree (device_id);
create index if not exists idx_org_presets_event_id on public.org_presets using btree (event_id);
create index if not exists idx_org_sessions_event_id on public.org_sessions using btree (event_id);
create index if not exists idx_org_users_username on public.org_users using btree (username);

-- =============================================================================
-- 6. Triggers
-- =============================================================================

drop trigger if exists beta_beat_events_append_trigger on public.beta_beat_events;
create trigger beta_beat_events_append_trigger
  before insert or update on public.beta_beat_events
  for each row execute function public.beta_beat_events_append_arrays();

drop trigger if exists beta_dsp_log_append_trigger on public.beta_dsp_log;
create trigger beta_dsp_log_append_trigger
  before insert or update on public.beta_dsp_log
  for each row execute function public.beta_dsp_log_append_arrays();

-- =============================================================================
-- 7. Analytics views
-- =============================================================================

create or replace view public.crash_reports_summary with (security_invoker = on) as
  select app_version, platform, error,
    count(*) as occurrences,
    count(distinct device_id) as affected_devices,
    min(created_at) as first_seen,
    max(created_at) as last_seen
  from public.crash_reports
  group by app_version, platform, error
  order by max(created_at) desc;

create or replace view public.device_summary with (security_invoker = on) as
  select bt.device_id, bt.device_model, bt.manufacturer, bt.platform, bt.os_version,
    bt.device_grade, bt.cpu_score, bt.app_version, bt.opted_in_at,
    count(s.session_id) as total_sessions,
    count(s.session_id) filter (where s.ended_at is not null) as completed_sessions,
    sum(s.duration_s) as total_usage_s,
    avg(s.duration_s) as avg_session_s,
    max(s.started_at) as last_seen,
    array_agg(distinct s.role) as roles_used,
    array_agg(distinct s.effect_style) as effects_used,
    array_agg(distinct s.venue_profile) filter (where s.venue_profile is not null) as venues,
    avg(r.rating) as avg_rating,
    count(r.rating) as rating_count
  from public.beta_testers bt
    left join public.app_sessions s on s.device_id = bt.device_id
    left join public.beta_session_ratings r on r.session_id = s.session_id
  group by bt.device_id, bt.device_model, bt.manufacturer, bt.platform, bt.os_version,
    bt.device_grade, bt.cpu_score, bt.app_version, bt.opted_in_at;

create or replace view public.session_quality with (security_invoker = on) as
  select session_id, app_version, role, started_at, duration_s,
    ((report ->> 'score'))::integer as quality_score,
    ((report -> 'audio_input') ->> 'level') as audio_level,
    (((report -> 'audio_input') ->> 'avg_rms_db'))::double precision as avg_rms_db,
    (((report -> 'audio_input') ->> 'silence_pct'))::double precision as silence_pct,
    (((report -> 'audio_input') ->> 'clarity_score'))::double precision as clarity_score,
    (((report -> 'beat') ->> 'good_ratio'))::double precision as good_ratio,
    (((report -> 'beat') ->> 'avg_bpm_conf'))::double precision as avg_bpm_conf,
    (((report -> 'beat') ->> 'avg_bpm'))::double precision as avg_bpm,
    (((report -> 'beat') ->> 'freeze_pct'))::double precision as freeze_pct,
    (((report -> 'lock') ->> 'locked_pct'))::double precision as locked_pct,
    ((report -> 'lock') ->> 'quality') as lock_quality,
    (((report -> 'meta') ->> 'beat_event_n'))::integer as beat_event_n,
    ((report ->> 'v'))::integer as report_version,
    jsonb_array_length(coalesce((report -> 'findings'), '[]'::jsonb)) as finding_n,
    (((report -> 'tier') ->> 'heavy_uploaded'))::boolean as heavy_uploaded,
    ((report -> 'device') ->> 'manufacturer') as r_manufacturer,
    (((report -> 'perf') ->> 'frame_drop_pct'))::double precision as r_frame_drop_pct
  from public.app_sessions
  where report is not null;

create or replace view public.version_config_quality with (security_invoker = on) as
  select c.app_version, c.first_seen_at, c.notes, c.thresh_base, c.thresh_nudge,
    c.thresh_min, c.thresh_max, c.thresh_bad_max_pct, c.thresh_bad_min_pct, c.thresh_window_n,
    c.bpm_range_min, c.bpm_range_max, c.bpm_smoothing, c.bpm_decay_default, c.bpm_max_missed,
    c.phase_snap_win, c.phase_correction, c.bc_miss_locked, c.bc_confirm_drifting,
    c.bc_onset_thresh_locked, c.se_freeze_escape_ms,
    count(s.session_id) as session_count,
    round(avg(s.duration_s)) as avg_duration_s,
    count(s.session_id) filter (where s.duration_s > 300) as long_sessions,
    round((avg((select case
        when (((e.value ->> 'good')::integer + (e.value ->> 'bad')::integer) > 0)
          then ((e.value ->> 'good')::double precision / (((e.value ->> 'good')::integer + (e.value ->> 'bad')::integer))::double precision)
        else null::double precision end
      from jsonb_array_elements(s.events) e(value)
      where (e.value ->> 'e') = 'beat_sample'
      order by (e.value ->> 't')::bigint desc limit 1)))::numeric, 3) as avg_good_beat_ratio,
    round(avg((select (e.value ->> 'avg_conf')::numeric
      from jsonb_array_elements(s.events) e(value)
      where (e.value ->> 'e') = 'beat_sample'
      order by (e.value ->> 't')::bigint desc limit 1)), 3) as avg_bpm_conf,
    count(s.session_id) filter (where s.venue_profile = 'quiet') as venues_quiet,
    count(s.session_id) filter (where s.venue_profile = 'moderate') as venues_moderate,
    count(s.session_id) filter (where s.venue_profile = 'loud') as venues_loud
  from public.dsp_version_config c
    left join public.app_sessions s on s.app_version = c.app_version
  group by c.app_version, c.first_seen_at, c.notes, c.thresh_base, c.thresh_nudge,
    c.thresh_min, c.thresh_max, c.thresh_bad_max_pct, c.thresh_bad_min_pct, c.thresh_window_n,
    c.bpm_range_min, c.bpm_range_max, c.bpm_smoothing, c.bpm_decay_default, c.bpm_max_missed,
    c.phase_snap_win, c.phase_correction, c.bc_miss_locked, c.bc_confirm_drifting,
    c.bc_onset_thresh_locked, c.se_freeze_escape_ms
  order by c.first_seen_at desc;

-- =============================================================================
-- 8. Row-Level Security
-- =============================================================================

alter table public.app_sessions        enable row level security;
alter table public.feedback             enable row level security;
alter table public.beta_testers         enable row level security;
alter table public.beta_dsp_log         enable row level security;
alter table public.beta_beat_events     enable row level security;
alter table public.beta_session_ratings enable row level security;
alter table public.crash_reports        enable row level security;
alter table public.remote_config        enable row level security;
alter table public.events               enable row level security;
alter table public.org_events           enable row level security;
alter table public.org_presets          enable row level security;
alter table public.org_sessions         enable row level security;
alter table public.org_session_logs     enable row level security;
alter table public.org_users            enable row level security;
alter table public.join_attempts        enable row level security;
alter table public.dsp_config           enable row level security;
alter table public.dsp_version_config   enable row level security;

create or replace function public.crowd_request_device_id()
returns text language sql stable set search_path = public, pg_temp as $$
  select nullif(btrim((current_setting('request.headers', true)::jsonb ->> 'x-crowd-device-id')), '');
$$;

-- app_sessions
create policy "app select own app_sessions" on public.app_sessions for select to authenticated, anon using (device_id = public.crowd_request_device_id());
create policy "app insert own app_sessions" on public.app_sessions for insert to authenticated, anon with check (device_id = public.crowd_request_device_id());
create policy "app update own app_sessions" on public.app_sessions for update to authenticated, anon using (device_id = public.crowd_request_device_id()) with check (device_id = public.crowd_request_device_id());

-- beta_dsp_log
create policy "app select own beta_dsp_log" on public.beta_dsp_log for select to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = beta_dsp_log.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app insert own beta_dsp_log" on public.beta_dsp_log for insert to authenticated, anon with check (exists (select 1 from public.app_sessions s where s.session_id = beta_dsp_log.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app update own beta_dsp_log" on public.beta_dsp_log for update to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = beta_dsp_log.session_id and s.device_id = public.crowd_request_device_id())) with check (exists (select 1 from public.app_sessions s where s.session_id = beta_dsp_log.session_id and s.device_id = public.crowd_request_device_id()));

-- beta_beat_events
create policy "app select own beta_beat_events" on public.beta_beat_events for select to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = beta_beat_events.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app insert own beta_beat_events" on public.beta_beat_events for insert to authenticated, anon with check (exists (select 1 from public.app_sessions s where s.session_id = beta_beat_events.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app update own beta_beat_events" on public.beta_beat_events for update to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = beta_beat_events.session_id and s.device_id = public.crowd_request_device_id())) with check (exists (select 1 from public.app_sessions s where s.session_id = beta_beat_events.session_id and s.device_id = public.crowd_request_device_id()));

-- beta_session_ratings (insert-only)
create policy "app insert beta_session_ratings" on public.beta_session_ratings for insert to authenticated, anon with check (true);

-- beta_testers
create policy "app select own beta_testers" on public.beta_testers for select to authenticated, anon using (device_id = public.crowd_request_device_id());
create policy "app insert own beta_testers" on public.beta_testers for insert to authenticated, anon with check (device_id = public.crowd_request_device_id());
create policy "app update own beta_testers" on public.beta_testers for update to authenticated, anon using (device_id = public.crowd_request_device_id()) with check (device_id = public.crowd_request_device_id());

-- crash_reports (insert-only)
create policy "anon can insert crash reports"   on public.crash_reports for insert to authenticated, anon with check (true);
create policy "app insert crash_reports"        on public.crash_reports for insert to anon with check (true);

-- feedback (insert-only)
create policy "app insert feedback" on public.feedback for insert to anon with check (true);

-- events (private to lookup_event_public / verify_event_pin RPCs) / remote_config
create policy "app read remote_config"  on public.remote_config for select to anon using (true);

-- join_attempts (insert-only)
create policy "app insert join_attempts" on public.join_attempts for insert to anon with check (true);

-- dsp_config
create policy "anon read active dsp_config" on public.dsp_config for select to public using (active = true);

-- dsp_version_config
create policy "anon read dsp_version_config"   on public.dsp_version_config for select to public using (true);
create policy "anon insert dsp_version_config" on public.dsp_version_config for insert to public with check (true);
create policy "anon update dsp_version_config" on public.dsp_version_config for update to public using (true);

-- org_events
create policy "anon read own org_events"   on public.org_events for select to authenticated, anon using (true);
create policy "anon insert own org_events" on public.org_events for insert to authenticated, anon with check (true);
create policy "anon update own org_events" on public.org_events for update to authenticated, anon using (true) with check (true);
create policy "anon delete own org_events" on public.org_events for delete to authenticated, anon using (true);

-- org_presets / org_sessions / org_session_logs
create policy "anon all org_presets"      on public.org_presets      for all to authenticated, anon using (true) with check (true);
create policy "anon all org_sessions"     on public.org_sessions     for all to authenticated, anon using (true) with check (true);
create policy "anon all org_session_logs" on public.org_session_logs for all to authenticated, anon using (true) with check (true);

-- org_users
create policy "anon can validate username" on public.org_users for select to public using (true);

-- =============================================================================
-- 9. Event trigger: auto-enable RLS on future tables
-- =============================================================================

drop event trigger if exists ensure_rls;
create event trigger ensure_rls on ddl_command_end execute function public.rls_auto_enable();

-- =============================================================================
-- 10. Auto-delete junk sessions (< 30s) hourly via pg_cron.
--     Only ENDED sessions (duration_s set), with a 1h grace so the offline
--     outbox has time to finish uploading telemetry. Child telemetry cascades;
--     crash + feedback are kept (session_id set null) to preserve the signal.
-- =============================================================================

create or replace function public.cleanup_short_sessions()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  deleted integer;
begin
  delete from public.app_sessions
  where duration_s is not null
    and duration_s < 30
    and started_at < now() - interval '1 hour';
  get diagnostics deleted = row_count;
  return deleted;
end;
$$;

revoke execute on function public.cleanup_short_sessions() from public, anon, authenticated;

create extension if not exists pg_cron;

select cron.schedule(
  'cleanup_short_sessions',
  '0 * * * *',
  $$select public.cleanup_short_sessions();$$
);

-- ── show_logs (mirrors supabase/20260930_show_logs.sql) ─────────────────────
-- Show log (lib/core/show_log.dart, dark flag `showlog_enabled`), 2026-09-30.
--
-- One lossless log per session in the eval's schema. The rows themselves go to
-- Storage as gzipped JSONL parts (`show-logs/<storage_prefix>/part_NNNN.jsonl.gz`);
-- this table is the per-session index the app upserts at every flush.
--
-- The app (anon) may INSERT a part and never read, overwrite or delete one: a
-- part is immutable once written, and reading logs is for the service role
-- (tools, dashboard). The index row is readable because PostgREST's upsert
-- needs SELECT on the conflicting row — same policy set as app_sessions.

create table if not exists public.show_logs (
  session_id     text primary key,
  storage_prefix text not null,
  app_version    text,
  app_build      text,
  git_sha        text,
  platform       text,
  device_model   text,
  latcal_ms      double precision,
  parts          integer not null default 0,
  rows           bigint  not null default 0,
  ended          boolean not null default false,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz
);

alter table public.show_logs enable row level security;

drop policy if exists "app select show_logs" on public.show_logs;
drop policy if exists "app insert show_logs" on public.show_logs;
drop policy if exists "app update show_logs" on public.show_logs;
create policy "app select own show_logs" on public.show_logs for select to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = show_logs.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app insert own show_logs" on public.show_logs for insert to authenticated, anon with check (exists (select 1 from public.app_sessions s where s.session_id = show_logs.session_id and s.device_id = public.crowd_request_device_id()));
create policy "app update own show_logs" on public.show_logs for update to authenticated, anon using (exists (select 1 from public.app_sessions s where s.session_id = show_logs.session_id and s.device_id = public.crowd_request_device_id())) with check (exists (select 1 from public.app_sessions s where s.session_id = show_logs.session_id and s.device_id = public.crowd_request_device_id()));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('show-logs', 'show-logs', false, 2097152, array['application/gzip', 'application/octet-stream'])
on conflict (id) do update
  set file_size_limit = 2097152,
      allowed_mime_types = array['application/gzip', 'application/octet-stream'];

drop policy if exists "app insert show-logs parts" on storage.objects;
create policy "app insert show-logs parts" on storage.objects
  for insert to authenticated, anon
  with check (
    bucket_id = 'show-logs'
    and name like '%.jsonl.gz'
    and char_length(name) <= 200
  );

-- ── show_logs display latency (mirrors supabase/20260930_show_logs_display.sql) ──
-- Show log index: measured colour-decision → rendered-frame latency (2026-09-30).
-- lib/core/display_latency.dart (Flutter FrameTiming); p50/p95 over the session's swaps,
-- and the display refresh rate (raster finish → scan-out is one refresh period).

alter table public.show_logs add column if not exists disp_raster_p50_ms double precision;
alter table public.show_logs add column if not exists disp_raster_p95_ms double precision;
alter table public.show_logs add column if not exists disp_samples integer;
alter table public.show_logs add column if not exists refresh_hz double precision;

-- ── show_logs frame age (mirrors supabase/20260930_show_logs_frame_age.sql) ──
-- Show log index: frame age at the colour decision (capture latency the frame
-- timestamp does not cover + native -> Dart delivery), 2026-09-30.
alter table public.show_logs add column if not exists frame_age_p50_ms double precision;
alter table public.show_logs add column if not exists frame_age_p95_ms double precision;

-- =============================================================================
-- Done. Fresh project is now schema-identical to production.
-- Seed data (dsp_version_config rows, remote_config, events) is NOT included —
-- import separately if needed.
--
-- MS-09 Stage 4 RPCs (see supabase/20261128_stage4_rls_and_gdpr.sql)
-- =============================================================================

create table if not exists public.gdpr_storage_purge_queue (
  object_name text primary key,
  queued_at   timestamptz not null default now()
);

alter table public.gdpr_storage_purge_queue enable row level security;
revoke all on table public.gdpr_storage_purge_queue from public, anon, authenticated;
grant select, insert, delete on table public.gdpr_storage_purge_queue to service_role;

create or replace function public.delete_device_data(p_device_id text)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_clean text := btrim(coalesce(p_device_id, ''));
  v_caller_role text := coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif((nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'), ''),
    nullif(current_setting('role', true), 'none'),
    ''
  );
  v_storage_objects integer := 0;
  v_show_logs integer := 0;
  v_beat_events integer := 0;
  v_dsp_log integer := 0;
  v_ratings integer := 0;
  v_testers integer := 0;
  v_joins integer := 0;
  v_crashes integer := 0;
  v_feedback integer := 0;
  v_sessions integer := 0;
begin
  if v_clean !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'Invalid device_id UUID format';
  end if;
  if v_caller_role in ('anon', 'authenticated')
     and coalesce(public.crowd_request_device_id(), '') <> v_clean then
    raise exception 'Unauthorized: x-crowd-device-id does not match p_device_id';
  end if;
  insert into public.gdpr_storage_purge_queue (object_name)
  select o.name
    from storage.objects o
   where o.bucket_id = 'show-logs'
     and exists (
       select 1 from public.show_logs l
       join public.app_sessions s on s.session_id = l.session_id
       where s.device_id = v_clean
         and l.storage_prefix is not null and l.storage_prefix <> ''
         and o.name like l.storage_prefix || '/%'
     )
  on conflict (object_name) do nothing;
  get diagnostics v_storage_objects = row_count;
  delete from public.show_logs where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_show_logs = row_count;
  delete from public.beta_beat_events where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_beat_events = row_count;
  delete from public.beta_dsp_log where session_id in (select session_id from public.app_sessions where device_id = v_clean);
  get diagnostics v_dsp_log = row_count;
  delete from public.beta_session_ratings where device_id = v_clean;
  get diagnostics v_ratings = row_count;
  delete from public.beta_testers where device_id = v_clean;
  get diagnostics v_testers = row_count;
  delete from public.join_attempts where device_id = v_clean;
  get diagnostics v_joins = row_count;
  delete from public.crash_reports where device_id = v_clean;
  get diagnostics v_crashes = row_count;
  delete from public.feedback where device_id = v_clean;
  get diagnostics v_feedback = row_count;
  delete from public.app_sessions where device_id = v_clean;
  get diagnostics v_sessions = row_count;
  return jsonb_build_object(
    'show_logs_storage', v_storage_objects,
    'show_logs', v_show_logs,
    'beta_beat_events', v_beat_events,
    'beta_dsp_log', v_dsp_log,
    'beta_session_ratings', v_ratings,
    'beta_testers', v_testers,
    'join_attempts', v_joins,
    'crash_reports', v_crashes,
    'feedback', v_feedback,
    'app_sessions', v_sessions
  );
end;
$$;
revoke all on function public.delete_device_data(text) from public;
grant execute on function public.delete_device_data(text) to anon, authenticated, service_role;

create or replace function public.lookup_event_public(p_code text)
returns table (
  code text, name text, icon text, description text, starts_at timestamptz,
  ends_at timestamptz, venue text, city text, genre text, lineup text[],
  notices jsonb, is_locked boolean, has_pin boolean, max_guests integer,
  created_at timestamptz
)
language sql security definer stable set search_path = public, pg_temp as $$
  select e.code, e.name, e.icon, e.description, e.starts_at, e.ends_at,
         e.venue, e.city, e.genre, e.lineup, e.notices, e.is_locked,
         (e.pin is not null and e.pin <> '') as has_pin, e.max_guests, e.created_at
  from public.events e
  where upper(e.code) = upper(btrim(coalesce(p_code, '')))
  limit 1;
$$;

create or replace function public.verify_event_pin(p_code text, p_pin text)
returns boolean language sql security definer stable set search_path = public, pg_temp as $$
  select exists(
    select 1 from public.events e
    where upper(e.code) = upper(btrim(coalesce(p_code, '')))
      and coalesce(e.pin, '') <> '' and e.pin = coalesce(p_pin, '')
  );
$$;
revoke all on function public.lookup_event_public(text) from public;
grant execute on function public.lookup_event_public(text) to anon, authenticated;
revoke all on function public.verify_event_pin(text, text) from public;
grant execute on function public.verify_event_pin(text, text) to anon, authenticated;
