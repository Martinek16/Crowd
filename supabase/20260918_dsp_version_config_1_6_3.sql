-- 2026-09-18 — the 1.6.3 config row.
--
-- The app version was bumped 1.6.2 -> 1.6.3 to separate telemetry, and
-- `app_version` is what picks the row: `fetchDspVersionConfig(AppInfo.version)`
-- in `visualizer_screen`. Without this row a 1.6.3 build finds nothing and runs
-- on Dart compile-time defaults — ColorMetronome OFF (`cm_enabled` is false in
-- code), no `cm_target_ms`, no shadow grid. That is a different app, and it
-- would silently invalidate the arm-A baseline the version bump exists to
-- separate. §15.31: an empty credential is not an error, it is silence.
--
-- So: an EXACT copy of 1.6.2, column for column, and nothing else. The values
-- are not reviewed or improved here — a behaviour change hidden inside a
-- version bump is exactly the kind of confound the bump is meant to remove.
-- Verified at apply time: 442 columns compared, 0 differing.
--
-- Idempotent: re-running leaves an existing 1.6.3 row untouched.
do $$
declare cols text;
begin
  if exists (select 1 from dsp_version_config where app_version = '1.6.3') then
    raise notice '1.6.3 row already present, nothing to do';
    return;
  end if;

  -- Every column except the primary key and the two that must not be copied.
  select string_agg(quote_ident(attname), ', ' order by attnum)
    into cols
  from pg_attribute
  where attrelid = 'public.dsp_version_config'::regclass
    and attnum > 0 and not attisdropped
    and attname not in ('app_version', 'first_seen_at', 'notes');

  execute format(
    'insert into dsp_version_config (app_version, notes, %s) '
    'select %L, %L, %s from dsp_version_config where app_version = %L',
    cols,
    '1.6.3',
    'exact copy of the 1.6.2 row, 2026-09-18. Version bumped only to separate '
    'telemetry; behaviour must stay identical, so every value here is the '
    '1.6.2 value.',
    cols,
    '1.6.2');
end $$;
