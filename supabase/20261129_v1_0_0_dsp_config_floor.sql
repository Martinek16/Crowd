-- v1.0.0 Public Release — Lower dsp_config floor from 1.6.7 to 1.0.0
--
-- Motivation: the live complete dsp_config row (row 10) carries
-- min_app_version = '1.6.7'. When pubspec.yaml resets to 1.0.0+151 for the
-- first public Play Store release, DspConfigV2.selectParams compares 1.0.0 < 1.6.7
-- and would ignore row 10 cleanly, leaving 1.0.0 builds on cold Dart defaults.
--
-- Append-only: clones the newest active complete v2 row into a new active row
-- with min_app_version = '1.0.0' and deactivates the superseded row, preserving
-- full rollback history. Idempotent: safe to re-run cleanly.

do $$
declare
  src record;
begin
  if exists (
    select 1
      from public.dsp_config
     where active = true
       and schema_version <= 1
       and rollout_pct = 100
       and coalesce((params->>'cfg_source_v2_only')::numeric, 0) >= 0.5
       and coalesce(min_app_version, '') in ('', '1.0.0', '0.0.0')
  ) then
    return;
  end if;

  select id, schema_version, rollout_pct, params
    into src
    from public.dsp_config
   where active = true
     and schema_version <= 1
     and rollout_pct = 100
     and coalesce((params->>'cfg_source_v2_only')::numeric, 0) >= 0.5
   order by id desc
   limit 1;

  if not found then
    return;
  end if;

  insert into public.dsp_config (
    min_app_version,
    schema_version,
    rollout_pct,
    active,
    params,
    note
  ) values (
    '1.0.0',
    src.schema_version,
    src.rollout_pct,
    true,
    src.params,
    'v1.0.0 public release floor cloned from row ' || src.id
  );

  update public.dsp_config
     set active = false
   where id = src.id;
end $$;
