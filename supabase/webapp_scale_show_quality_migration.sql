-- Webapp Scale & Real Show Quality Migration (2026-11-24)
-- Adds composite indexes on app_sessions/show_logs and five SECURITY INVOKER
-- RPCs so Overview, Sessions, and Analysis scale cleanly to thousands of
-- sessions without PostgREST 1,000-row caps or multi-megabyte client downloads,
-- while surfacing real visual swap behavior (CV, Jitter p95, On-Beat %, Phase Flap).

-- ── 1. Composite indexes for paginated filtering & cohort aggregation ────────
create index if not exists idx_app_sessions_ver_started
  on public.app_sessions (app_version, app_build, started_at desc);

create index if not exists idx_app_sessions_model_started
  on public.app_sessions (device_model, started_at desc);

create index if not exists idx_app_sessions_role_members_started
  on public.app_sessions (role, peak_members, started_at desc);

create index if not exists idx_app_sessions_platform_started
  on public.app_sessions (platform, started_at desc);

create index if not exists idx_app_sessions_duration_started
  on public.app_sessions (duration_s, started_at desc);

create index if not exists idx_show_logs_session_id
  on public.show_logs (session_id);

-- ── 2. Exact full-database Overview KPIs ─────────────────────────────────────
create or replace function public.get_overview_stats()
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  select jsonb_build_object(
    'sessions', (select count(*)::bigint from public.app_sessions),
    'total_duration_s', (select coalesce(sum(greatest(coalesce(duration_s, 0), 0)), 0)::double precision from public.app_sessions),
    'testers', (select count(*)::bigint from public.beta_testers),
    'crashes', (select count(*)::bigint from public.crash_reports),
    'total_beats', (select coalesce(sum(coalesce(cardinality(t_s), 0)), 0)::bigint from public.beta_beat_events),
    'total_swaps', (
      select coalesce(sum(
        case
          when jsonb_typeof(report->'lock'->'swaps_total') = 'number'
            then greatest((report->'lock'->>'swaps_total')::bigint, 0)
          else 0
        end
      ), 0)::bigint
      from public.app_sessions
    ),
    'total_dsp_windows', (select coalesce(sum(coalesce(cardinality(t_s), 0)), 0)::bigint from public.beta_dsp_log),
    'distinct_versions', (
      select count(distinct
        case
          when nullif(trim(coalesce(app_build, '')), '') is not null
            then trim(app_version) || '+' || trim(app_build)
          else trim(app_version)
        end
      )::bigint
      from public.app_sessions
      where nullif(trim(coalesce(app_version, '')), '') is not null
        and lower(trim(app_version)) <> 'unknown'
    ),
    'last_session_at', (select max(started_at) from public.app_sessions),
    'group_sessions', (select count(*)::bigint from public.app_sessions where coalesce(peak_members, 0) > 1),
    'show_logs_count', (select count(*)::bigint from public.show_logs)
  );
$$;

grant execute on function public.get_overview_stats() to anon, authenticated, service_role;

-- ── 3. Distinct filter dropdown values across ALL sessions ───────────────────
create or replace function public.get_distinct_session_filters()
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with ver_agg as (
    select
      trim(app_version) as app_version,
      nullif(trim(coalesce(app_build, '')), '') as app_build,
      count(*)::bigint as count,
      max(started_at) as last_seen_at
    from public.app_sessions
    where nullif(trim(coalesce(app_version, '')), '') is not null
      and lower(trim(app_version)) <> 'unknown'
    group by 1, 2
    order by max(started_at) desc
  ),
  dev_agg as (
    select
      trim(device_model) as device_model,
      lower(coalesce(nullif(trim(platform), ''), 'unknown')) as platform,
      count(*)::bigint as count
    from public.app_sessions
    where nullif(trim(coalesce(device_model, '')), '') is not null
      and lower(trim(device_model)) <> 'unknown'
    group by 1, 2
    order by count(*) desc, trim(device_model) asc
    limit 200
  ),
  plat_agg as (
    select
      lower(trim(platform)) as platform,
      count(*)::bigint as count
    from public.app_sessions
    where nullif(trim(coalesce(platform, '')), '') is not null
    group by 1
    order by count(*) desc
  ),
  role_agg as (
    select
      lower(trim(role)) as role,
      count(*)::bigint as count
    from public.app_sessions
    where nullif(trim(coalesce(role, '')), '') is not null
    group by 1
    order by count(*) desc
  )
  select jsonb_build_object(
    'versions', coalesce((select jsonb_agg(jsonb_build_object(
      'app_version', app_version,
      'app_build', app_build,
      'count', count,
      'last_seen_at', last_seen_at
    )) from ver_agg), '[]'::jsonb),
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
      'device_model', device_model,
      'platform', platform,
      'count', count
    )) from dev_agg), '[]'::jsonb),
    'platforms', coalesce((select jsonb_agg(jsonb_build_object(
      'platform', platform,
      'count', count
    )) from plat_agg), '[]'::jsonb),
    'roles', coalesce((select jsonb_agg(jsonb_build_object(
      'role', role,
      'count', count
    )) from role_agg), '[]'::jsonb)
  );
$$;

grant execute on function public.get_distinct_session_filters() to anon, authenticated, service_role;

-- ── 4. Fast per-version summary across ALL sessions (report + crash_reports) ─
create or replace function public.get_version_show_quality(
  p_min_duration_s int default 60,
  p_limit_versions int default 40
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with base_sessions as (
    select
      s.session_id,
      trim(s.app_version) as app_version,
      nullif(trim(coalesce(s.app_build, '')), '') as app_build,
      case
        when nullif(trim(coalesce(s.app_build, '')), '') is not null
          then trim(s.app_version) || '+' || trim(s.app_build)
        else trim(s.app_version)
      end as version_key,
      s.role,
      coalesce(s.peak_members, 1) as peak_members,
      coalesce(s.duration_s, 0) as duration_s,
      s.started_at,
      s.frame_p95_ms,
      s.frame_drop_pct,
      s.report,
      case
        when s.report is not null
          and coalesce(s.duration_s, 0) >= greatest(coalesce(p_min_duration_s, 60), 15)
          and (
            case when jsonb_typeof(s.report->'audio_input'->'silence_pct') = 'number'
              then (s.report->'audio_input'->>'silence_pct')::double precision
              else 0 end
          ) <= 0.80
          and (
            case when jsonb_typeof(s.report->'beat'->'total_beats') = 'number'
              then (s.report->'beat'->>'total_beats')::double precision
              else 0 end
          ) >= 10
        then true else false
      end as is_valid,
      case
        when s.report is not null and jsonb_typeof(s.report->'findings') = 'array' then (
          select count(*)::int
          from jsonb_array_elements(s.report->'findings') f
          where f->>'type' = 'bpm_jump' and coalesce(f->>'sev', 'mid') <> 'low'
        )
        else 0
      end as rep_bpm_jumps
    from public.app_sessions s
    where nullif(trim(coalesce(s.app_version, '')), '') is not null
      and lower(trim(s.app_version)) <> 'unknown'
  ),
  ver_stats as (
    select
      version_key,
      min(app_version) as app_version,
      min(app_build) as app_build,
      count(*)::int as sessions,
      count(*) filter (where is_valid)::int as valid_sessions,
      round((sum(greatest(duration_s, 0)) / 60.0)::numeric, 1)::double precision as total_minutes,
      count(*) filter (where peak_members > 1)::int as group_sessions,
      min(started_at) as first_seen_at,
      max(started_at) as last_seen_at,
      avg(case when is_valid and jsonb_typeof(report->'score') = 'number'
        then ((report->>'score')::double precision) / 10.0 end) as avg_score,
      avg(case when is_valid and role <> 'client' and jsonb_typeof(report->'lock'->'locked_pct') = 'number'
        then (report->'lock'->>'locked_pct')::double precision end) as avg_locked_pct,
      avg(case when is_valid and role <> 'client' and jsonb_typeof(report->'beat'->'freeze_pct') = 'number'
        then (report->'beat'->>'freeze_pct')::double precision end) as avg_freeze_pct,
      avg(case when is_valid and role <> 'client' and duration_s >= 30 and jsonb_typeof(report->'lock'->'swaps_total') = 'number'
        then ((report->'lock'->>'swaps_total')::double precision) * 60.0 / nullif(duration_s, 0) end) as avg_swaps_per_min,
      avg(case when is_valid and role <> 'client' and jsonb_typeof(report->'beat'->'good_ratio') = 'number'
        then ((report->'beat'->>'good_ratio')::double precision) * 100.0 end) as avg_good_beat_pct,
      avg(case when is_valid and role <> 'client' and jsonb_typeof(report->'beat'->'avg_bpm_conf') = 'number'
        then (report->'beat'->>'avg_bpm_conf')::double precision end) as avg_bpm_conf,
      avg(case when is_valid and jsonb_typeof(report->'audio_input'->'snr_est') = 'number'
        then (report->'audio_input'->>'snr_est')::double precision end) as avg_snr_est,
      avg(coalesce(frame_p95_ms,
        case when jsonb_typeof(report->'perf'->'frame_p95_ms') = 'number'
          then (report->'perf'->>'frame_p95_ms')::double precision end)) as avg_p95_ms,
      avg(coalesce(frame_drop_pct,
        case when jsonb_typeof(report->'perf'->'frame_drop_pct') = 'number'
          then (report->'perf'->>'frame_drop_pct')::double precision end)) as avg_frame_drop_pct,
      case
        when sum(case when is_valid and role <> 'client' then duration_s else 0 end) > 0
          then (sum(case when is_valid and role <> 'client' then rep_bpm_jumps else 0 end)::double precision * 60.0)
               / sum(case when is_valid and role <> 'client' then duration_s else 0 end)
        else null
      end as report_bpm_jumps_per_min
    from base_sessions
    group by version_key
    order by max(started_at) desc
    limit greatest(coalesce(p_limit_versions, 40), 1)
  ),
  crash_counts as (
    select
      c.ver_key,
      count(distinct c.session_id) filter (where c.session_id is not null)::int as linked_crashes,
      count(*)::int as raw_crashes
    from (
      select
        cr.session_id,
        coalesce(bs.version_key, nullif(trim(coalesce(cr.app_version, '')), '')) as ver_key
      from public.crash_reports cr
      left join base_sessions bs on bs.session_id = cr.session_id
    ) c
    where c.ver_key is not null
    group by c.ver_key
  )
  select coalesce(jsonb_agg(jsonb_build_object(
    'version_key', vs.version_key,
    'app_version', vs.app_version,
    'app_build', vs.app_build,
    'sessions', vs.sessions,
    'valid_sessions', vs.valid_sessions,
    'total_minutes', vs.total_minutes,
    'group_sessions', vs.group_sessions,
    'first_seen_at', vs.first_seen_at,
    'last_seen_at', vs.last_seen_at,
    'avg_score', vs.avg_score,
    'avg_locked_pct', vs.avg_locked_pct,
    'avg_freeze_pct', vs.avg_freeze_pct,
    'avg_swaps_per_min', vs.avg_swaps_per_min,
    'avg_good_beat_pct', vs.avg_good_beat_pct,
    'avg_bpm_conf', vs.avg_bpm_conf,
    'avg_snr_est', vs.avg_snr_est,
    'avg_p95_ms', vs.avg_p95_ms,
    'avg_frame_drop_pct', vs.avg_frame_drop_pct,
    'report_bpm_jumps_per_min', vs.report_bpm_jumps_per_min,
    'crash_free_pct', case
      when vs.sessions <= 0 then null
      else (1.0 - least(
        case when coalesce(cc.linked_crashes, 0) > 0 then cc.linked_crashes else coalesce(cc.raw_crashes, 0) end,
        vs.sessions
      )::double precision / vs.sessions) * 100.0
    end
  ) order by vs.last_seen_at desc), '[]'::jsonb)
  from ver_stats vs
  left join crash_counts cc on cc.ver_key = vs.version_key;
$$;

grant execute on function public.get_version_show_quality(int, int) to anon, authenticated, service_role;

-- ── 5. Indexed per-version Real Visual Swap Sample (beat_sample + bpm_jump) ──
create or replace function public.get_version_visual_sample(
  p_version text,
  p_build text default null,
  p_limit int default 4
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with sampled_sessions as (
    select
      s.session_id,
      coalesce(s.duration_s, 0) as duration_s,
      s.events
    from public.app_sessions s
    where s.app_version = trim(p_version)
      and (p_build is null or p_build = '' or s.app_build = trim(p_build))
      and s.role <> 'client'
      and coalesce(s.duration_s, 0) >= 180
      and s.events is not null
      and jsonb_typeof(s.events) = 'array'
    order by s.started_at desc
    limit greatest(1, least(coalesce(p_limit, 4), 8))
  ),
  ev_rows as (
    select ss.session_id, ev
    from sampled_sessions ss
    cross join lateral jsonb_array_elements(ss.events) ev
    where ev->>'e' in ('beat_sample', 'bpm_jump')
  ),
  tot_dur as (
    select coalesce(sum(duration_s), 0)::double precision as total_s,
           count(*)::int as session_n
    from sampled_sessions
  ),
  agg as (
    select
      percentile_cont(0.5) within group (
        order by (ev->>'swap_interval_cv')::double precision
      ) filter (where ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'swap_interval_cv') = 'number') as cv_p50,
      avg(case
        when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'swap_interval_cv') = 'number'
          then case when (ev->>'swap_interval_cv')::double precision > 0.20 then 100.0 else 0.0 end
      end) as uneven_pct,
      percentile_cont(0.5) within group (
        order by (ev->>'cad_jitter_p95')::double precision
      ) filter (where ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'cad_jitter_p95') = 'number') as jitter_p95_ms,
      percentile_cont(0.5) within group (
        order by abs((ev->>'hoff50')::double precision)
      ) filter (where ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'hoff50') = 'number') as hoff_abs_p50_ms,
      percentile_cont(0.5) within group (
        order by (ev->>'goff_sd')::double precision
      ) filter (where ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'goff_sd') = 'number') as goff_sd_p50_ms,
      (
        sum(case
          when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'sphase') = 'array' and jsonb_array_length(ev->'sphase') = 8
            then coalesce((ev->'sphase'->>0)::double precision, 0)
               + coalesce((ev->'sphase'->>7)::double precision, 0)
               + coalesce((ev->'sphase'->>1)::double precision, 0)
          else 0 end
        ) * 100.0
      ) / nullif(sum(case
          when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'sphase') = 'array' and jsonb_array_length(ev->'sphase') = 8
            then coalesce((ev->'sphase'->>0)::double precision, 0)
               + coalesce((ev->'sphase'->>1)::double precision, 0)
               + coalesce((ev->'sphase'->>2)::double precision, 0)
               + coalesce((ev->'sphase'->>3)::double precision, 0)
               + coalesce((ev->'sphase'->>4)::double precision, 0)
               + coalesce((ev->'sphase'->>5)::double precision, 0)
               + coalesce((ev->'sphase'->>6)::double precision, 0)
               + coalesce((ev->'sphase'->>7)::double precision, 0)
          else 0 end
      ), 0) as on_beat_pct,
      (
        sum(case
          when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'sphase') = 'array' and jsonb_array_length(ev->'sphase') = 8
            then coalesce((ev->'sphase'->>3)::double precision, 0)
               + coalesce((ev->'sphase'->>4)::double precision, 0)
               + coalesce((ev->'sphase'->>5)::double precision, 0)
          else 0 end
        ) * 100.0
      ) / nullif(sum(case
          when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'sphase') = 'array' and jsonb_array_length(ev->'sphase') = 8
            then coalesce((ev->'sphase'->>0)::double precision, 0)
               + coalesce((ev->'sphase'->>1)::double precision, 0)
               + coalesce((ev->'sphase'->>2)::double precision, 0)
               + coalesce((ev->'sphase'->>3)::double precision, 0)
               + coalesce((ev->'sphase'->>4)::double precision, 0)
               + coalesce((ev->'sphase'->>5)::double precision, 0)
               + coalesce((ev->'sphase'->>6)::double precision, 0)
               + coalesce((ev->'sphase'->>7)::double precision, 0)
          else 0 end
      ), 0) as off_beat_pct,
      avg(case
        when ev->>'e' = 'beat_sample' and jsonb_typeof(ev->'bl_ps') = 'object' then (
          select case when count(*) filter (where jsonb_typeof(kv.value) = 'number' and (kv.value::text)::double precision > 0) >= 2
            then 100.0 else 0.0 end
          from jsonb_each(ev->'bl_ps') kv
        )
      end) as phase_flap_pct,
      count(*) filter (where ev->>'e' = 'bpm_jump')::int as jump_count
    from ev_rows
  )
  select jsonb_build_object(
    'visual_sample_sessions', td.session_n,
    'visual_sample_minutes', round((td.total_s / 60.0)::numeric, 1)::double precision,
    'cv_p50', agg.cv_p50,
    'uneven_pct', agg.uneven_pct,
    'jitter_p95_ms', agg.jitter_p95_ms,
    'on_beat_pct', agg.on_beat_pct,
    'off_beat_pct', agg.off_beat_pct,
    'hoff_abs_p50_ms', agg.hoff_abs_p50_ms,
    'goff_sd_p50_ms', agg.goff_sd_p50_ms,
    'phase_flap_pct', agg.phase_flap_pct,
    'event_bpm_jumps_per_min', case
      when td.total_s > 0 then (agg.jump_count::double precision * 60.0) / td.total_s
      else null
    end
  )
  from tot_dur td, agg;
$$;

grant execute on function public.get_version_visual_sample(text, text, int) to anon, authenticated, service_role;

-- ── 6. Full-DB Cohort Summary for Analysis (no 100-row cap) ──────────────────
create or replace function public.get_fleet_cohort_summary(
  p_version text default null,
  p_build text default null,
  p_platform text default null,
  p_grade text default null,
  p_valid_only boolean default true,
  p_days int default null
)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  with filtered as (
    select
      s.session_id,
      coalesce(nullif(trim(s.device_model), ''), 'Unknown') as device_model,
      lower(coalesce(nullif(trim(s.platform), ''), 'unknown')) as platform,
      lower(coalesce(nullif(trim(s.device_grade), ''), 'unknown')) as device_grade,
      s.role,
      coalesce(s.peak_members, 1) as peak_members,
      coalesce(s.duration_s, 0) as duration_s,
      s.frame_p95_ms,
      s.frame_drop_pct,
      s.report,
      case
        when s.report is not null
          and coalesce(s.duration_s, 0) >= 30
          and (
            case when jsonb_typeof(s.report->'audio_input'->'silence_pct') = 'number'
              then (s.report->'audio_input'->>'silence_pct')::double precision
              else 0 end
          ) <= 0.80
          and (
            case when jsonb_typeof(s.report->'beat'->'total_beats') = 'number'
              then (s.report->'beat'->>'total_beats')::double precision
              else 0 end
          ) >= 10
        then true else false
      end as is_valid,
      case when s.report is not null and jsonb_typeof(s.report->'score') = 'number'
        then ((s.report->>'score')::double precision) / 10.0 else null end as score10,
      case when s.report is not null and jsonb_typeof(s.report->'lock'->'locked_pct') = 'number'
        then (s.report->'lock'->>'locked_pct')::double precision else null end as locked_pct,
      case when s.report is not null and jsonb_typeof(s.report->'beat'->'good_ratio') = 'number'
        then ((s.report->'beat'->>'good_ratio')::double precision) * 100.0 else null end as good_beat_pct,
      case when s.report is not null and jsonb_typeof(s.report->'lock'->'freeze_escapes') = 'number'
        then greatest((s.report->'lock'->>'freeze_escapes')::int, 0) else 0 end as freeze_escapes,
      coalesce(s.frame_p95_ms,
        case when s.report is not null and jsonb_typeof(s.report->'perf'->'frame_p95_ms') = 'number'
          then (s.report->'perf'->>'frame_p95_ms')::double precision end) as eff_p95_ms,
      coalesce(s.frame_drop_pct,
        case when s.report is not null and jsonb_typeof(s.report->'perf'->'frame_drop_pct') = 'number'
          then (s.report->'perf'->>'frame_drop_pct')::double precision end) as eff_drop_pct
    from public.app_sessions s
    where (p_version is null or p_version = 'all' or trim(s.app_version) = trim(p_version))
      and (p_build is null or p_build = '' or trim(coalesce(s.app_build, '')) = trim(p_build))
      and (p_platform is null or p_platform = 'all' or lower(coalesce(s.platform, '')) like lower(p_platform) || '%')
      and (p_grade is null or p_grade = 'all' or lower(coalesce(s.device_grade, '')) = lower(p_grade))
      and (p_days is null or p_days <= 0 or s.started_at >= (now() - (p_days || ' days')::interval))
  ),
  cohort as (
    select * from filtered
    where (not coalesce(p_valid_only, true)) or is_valid
  ),
  by_grade as (
    select
      device_grade as grade,
      count(*)::int as sessions,
      avg(score10) as avg_score,
      avg(eff_drop_pct) as avg_drop_pct,
      avg(eff_p95_ms) as avg_p95_ms
    from cohort
    group by device_grade
    order by count(*) desc
  ),
  top_devices as (
    select
      device_model,
      min(platform) as platform,
      min(device_grade) as grade,
      count(*)::int as sessions,
      avg(score10) as avg_score,
      avg(eff_drop_pct) as avg_drop_pct,
      sum(freeze_escapes)::int as freeze_escapes
    from cohort
    group by device_model
    order by count(*) desc
    limit 12
  )
  select jsonb_build_object(
    'total_matching_raw', (select count(*)::int from filtered),
    'total_sessions', (select count(*)::int from cohort),
    'total_minutes', (select round((coalesce(sum(greatest(duration_s, 0)), 0) / 60.0)::numeric, 1)::double precision from cohort),
    'avg_score', (select avg(score10) from cohort),
    'healthy_count', (select count(*) filter (where score10 >= 7.0)::int from cohort),
    'poor_count', (select count(*) filter (where score10 >= 4.0 and score10 < 7.0)::int from cohort),
    'failing_count', (select count(*) filter (where score10 < 4.0)::int from cohort),
    'group_sessions', (select count(*) filter (where peak_members > 1)::int from cohort),
    'avg_locked_pct', (select avg(locked_pct) filter (where role <> 'client') from cohort),
    'avg_good_beat_pct', (select avg(good_beat_pct) filter (where role <> 'client') from cohort),
    'avg_frame_drop_pct', (select avg(eff_drop_pct) from cohort),
    'avg_p95_ms', (select avg(eff_p95_ms) from cohort),
    'total_freeze_escapes', (select coalesce(sum(freeze_escapes), 0)::int from cohort),
    'by_grade', coalesce((select jsonb_agg(jsonb_build_object(
      'grade', grade,
      'sessions', sessions,
      'avg_score', avg_score,
      'avg_drop_pct', avg_drop_pct,
      'avg_p95_ms', avg_p95_ms
    )) from by_grade), '[]'::jsonb),
    'top_devices', coalesce((select jsonb_agg(jsonb_build_object(
      'device_model', device_model,
      'platform', platform,
      'grade', grade,
      'sessions', sessions,
      'avg_score', avg_score,
      'avg_drop_pct', avg_drop_pct,
      'freeze_escapes', freeze_escapes
    )) from top_devices), '[]'::jsonb)
  );
$$;

grant execute on function public.get_fleet_cohort_summary(text, text, text, text, boolean, int) to anon, authenticated, service_role;
