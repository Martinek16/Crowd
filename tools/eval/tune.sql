-- Automatic tuning on real shows: one setting, one small step, one test at a time.
-- The phone does the split itself (alt_per_session + alt_b: whole shows, A B B A).
-- Four statements, run ONE at a time through the Supabase connector. See README "Automatic tuning".
--   1 VERDICT (read only)   2 START   3 KEEP B   4 STOP (stay on A)
-- A = the value in the row, B = the value in alt_b. The "live row" is picked the way the app
-- picks it: highest min_app_version, then newest id.

-- 1 VERDICT --------------------------------------------------------------------------------
with test as (
  select id, created_at, params, k.key, (params->>k.key)::numeric a, k.value::numeric b
  from (select * from dsp_config where active order by string_to_array(replace(coalesce(min_app_version, '0'), '+', '.'), '.')::int[] desc, id desc limit 1) c,
       jsonb_each_text(c.params->'alt_b') k
  where (c.params->>'alt_per_session')::numeric >= 0.5
), shows as (
  select s.device_id dev, s.effect_style fx,
         (select (e->>'alt')::numeric::int from jsonb_array_elements(s.events) e
           where e->>'e' = 'remote_cfg' and (e->>'alts')::numeric = 1 and (e->>'aps')::numeric >= 0.5
           limit 1) arm,
         case when a.music_s >= 300 then (a.summary->'quality'->>'rating')::numeric end rating,
         (a.summary->'quality'->>'stuck_s')::numeric
           / nullif((a.summary->'quality'->>'judged_s')::numeric, 0) stuck,
         coalesce((select sum((f->>'windows')::numeric) from jsonb_array_elements(a.summary->'quality'->'fails') f
           where f->>'code' = 'flash'), 0) flashes
  from test t
  join session_analysis a on a.started_at > t.created_at
  join app_sessions s using (session_id)
  where a.quality is not null and s.role <> 'client'
), strata as (
  -- compared only within one phone and one effect
  select dev, fx,
         count(*) filter (where arm = 0) na, count(*) filter (where arm = 1) nb,
         avg(rating) filter (where arm = 0) ma, avg(rating) filter (where arm = 1) mb,
         avg(stuck) filter (where arm = 0) sa, avg(stuck) filter (where arm = 1) sb,
         coalesce(var_samp(rating) filter (where arm = 0), 0) va,
         coalesce(var_samp(rating) filter (where arm = 1), 0) vb
  -- only shows of 5 min of music or more are scored (the flash stop below reads all)
  from shows where arm is not null and rating is not null group by dev, fx
), sum as (
  select coalesce(sum(na), 0) na, coalesce(sum(nb), 0) nb,
         sum(na * nb::numeric / (na + nb)) w,
         sum((mb - ma) * (na * nb::numeric / (na + nb))) wd,
         sum((sb - sa) * (na * nb::numeric / (na + nb))) ws,
         sum(va * greatest(na - 1, 0) + vb * greatest(nb - 1, 0)) ss,
         sum(greatest(na - 1, 0) + greatest(nb - 1, 0)) df
  from strata where na > 0 and nb > 0
), res as (
  select na, nb, round(wd / nullif(w, 0), 2) diff, ws / nullif(w, 0) stuck_diff,
         -- the spread between shows is never taken as smaller than 0.5 point
         greatest(sqrt(coalesce(ss / nullif(df, 0), 0)), 0.5) / sqrt(nullif(w, 0)) se
  from sum
)
select t.id test_row, t.key, t.a, t.b, r.na shows_a, r.nb shows_b, r.diff b_minus_a, round(r.se, 2) se,
  case
    when (select coalesce(sum(flashes), 0) from shows where arm = 1) > 0 then 'STOP: over 3 flashes/s in B'
    when least(r.na, r.nb) >= 5 and r.diff <= -0.4 then 'STOP: B clearly worse'
    when least(r.na, r.nb) < 10 then 'WAIT: under 10 shows a side'
    when r.diff >= 0.2 and r.diff - 2 * r.se > 0 and r.stuck_diff <= 0 then 'KEEP B'
    when r.diff + 1.65 * r.se < 0 then 'STOP: B worse'
    when least(r.na, r.nb) >= 25 then 'STOP: no difference, stay on A'
    else 'WAIT'
  end verdict
from test t cross join res r;

-- 2 START -----------------------------------------------------------------------------------
-- Edit only the line in `ask`. Returns no row = refused (key not listed, step too big, out of
-- range, or a test is already running).
-- Only keys listed in `allowed` can ever be tested: no flash limit, no group key, nothing the
-- phone's own learning writes. Run the computer check first (tools/eval/propose.py key=value).
with ask(key, b) as (values ('smc_r_tempo', 0.018::numeric)),
allowed(key, def, lo, hi, step) as (values
  -- def = what the app uses when the row does not carry the key
  ('smc_slew', 0.25, 0.15, 0.35, 0.05),
  ('smc_r_tempo', 0.012, 0.006, 0.024, 0.006),
  ('smc_no_model_hold_ms', 2500, 2500, 5000, 500),
  ('smc_start_fold_bpm', 0, 150, 180, 10)
), cur as (
  select * from dsp_config where active order by string_to_array(replace(coalesce(min_app_version, '0'), '+', '.'), '.')::int[] desc, id desc limit 1
), pick as (
  select c.*, k.key, k.b, l.lo, l.hi, l.step,
         case when c.params ? k.key then (c.params->>k.key)::numeric else l.def end a
  from cur c, ask k join allowed l using (key)
  where not c.params ? k.key or jsonb_typeof(c.params->k.key) = 'number'
)
insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
select -- 193 is the first build whose group guests stay on A; older builds keep their row
       case when string_to_array(coalesce(min_app_version, '0'), '.')::int[] > '{1,0,0,193}'
            then min_app_version else '1.0.0.193' end,
       schema_version, rollout_pct, true,
       params || jsonb_build_object(key, a, 'alt_per_session', 1, 'alt_period_min', 0,
                                    'alt_b', jsonb_build_object(key, b)),
       format('tune test: %s A=%s B=%s, base row %s', key, a, b, id)
from pick
where b between lo and hi
  and abs(b - a) between 0.000001 and step
  and coalesce(params->'alt_b', '{}'::jsonb) = '{}'::jsonb
returning id, note;

-- 3 KEEP B ----------------------------------------------------------------------------------
-- New row with the B value and the test off; the test row is switched off.
-- Way back to the last good value: set active = false on the returned row.
with cur as (
  select c.*, k.key, k.value
  from (select * from dsp_config where active order by string_to_array(replace(coalesce(min_app_version, '0'), '+', '.'), '.')::int[] desc, id desc limit 1) c,
       jsonb_each(c.params->'alt_b') k
), ins as (
  insert into dsp_config (min_app_version, schema_version, rollout_pct, active, params, note)
  select min_app_version, schema_version, rollout_pct, true,
         params || jsonb_build_object(key, value, 'alt_per_session', 0, 'alt_b', '{}'::jsonb),
         format('tune kept: %s=%s (test row %s)', key, value, id)
  from cur returning id, note
), off as (
  update dsp_config set active = false where id in (select id from cur where exists (select 1 from ins))
)
select * from ins;

-- 4 STOP ------------------------------------------------------------------------------------
-- Switches the running test row off; phones fall back to the row before it at the next start.
update dsp_config set active = false
where id = (select id from dsp_config where active order by string_to_array(replace(coalesce(min_app_version, '0'), '+', '.'), '.')::int[] desc, id desc limit 1)
  and coalesce(params->'alt_b', '{}'::jsonb) <> '{}'::jsonb
returning id, note;
