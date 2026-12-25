-- A/B of whole phone shows, per effect. Read only; see README "Real shows, A/B".
-- B = the newest run of shows with one build + config, A = the run before it.
-- Rows: part = data (per show checks), ab (A against B), cause (faults in B), verdict.
with shows as (
  select a.session_id, s.effect_style fx, a.started_at,
         a.app_build || '/' || coalesce(a.cfg_h, '?') arm,
         a.summary->'quality' q, a.completeness c, a.has_showlog, s.report->'beat' r, s.events
  from session_analysis a join app_sessions s using (session_id)
  where a.app_build ~ '^\d+$' and a.app_build::int >= 188
    and s.effect_style in ('basic', 'flash', 'pulse')
    and a.music_s >= 300 and a.quality is not null
    -- shows of a running tune test alternate two configs: tune.sql judges those
    and not exists (select 1 from jsonb_array_elements(s.events) e
      where e->>'e' = 'remote_cfg' and (e->>'aps')::numeric >= 0.5)
), steps as (
  select *, (arm is distinct from lag(arm) over w)::int new_run
  from shows window w as (partition by fx order by started_at)
), runs as (
  select *, sum(new_run) over (partition by fx order by started_at) run from steps
), ab as (
  select *, case run when max(run) over (partition by fx) then 'B' else 'A' end side
  from (select *, max(run) over (partition by fx) last_run from runs) x
  where run >= last_run - 1
), data as (
  select ab.*,
    (select count(*) - count(distinct t) from beta_dsp_log l, unnest(l.t_s) t where l.session_id = ab.session_id) dup_t,
    (select sum(n) from beta_dsp_log l, unnest(l.swap_count) n where l.session_id = ab.session_id) swaps_dsp,
    (select sum(v.value::int) from jsonb_array_elements(ab.events) e, jsonb_each_text(e->'swaps') v
      where e->>'e' = 'beat_sample') swaps_events,
    (select count(*) from beta_beat_events l, unnest(l.t_s) t where l.session_id = ab.session_id) beats_stored,
    (select array_agg(e->'sgap') from jsonb_array_elements(ab.events) e
      where e->>'e' = 'beat_sample' and jsonb_typeof(e->'sgap') = 'array') sgaps
  from ab
), per as (
  select fx, side, min(arm) arm, count(*) shows,
    sum((q->>'judged_s')::numeric) judged_s,
    sum((q->>'windows_judged')::numeric) windows,
    sum((q->>'rating')::numeric * least((q->>'judged_s')::numeric, 1800))
      / sum(least((q->>'judged_s')::numeric, 1800)) rating,
    sum((q->>'stuck_s')::numeric) stuck_s,
    avg((q->>'start_s')::numeric) start_s
  from data group by fx, side
), codes(code, name) as (
  values ('irregular', 'Uneven rhythm'), ('uneven_step', '3-beat step'), ('forced', 'Forced change'),
         ('too_fast', 'Too fast >140'), ('double_change', 'Two changes in a beat'),
         ('off_beat', 'Off the beat'), ('flash', 'Over 3 flashes/s')
), faults as (
  select d.fx, d.side, f->>'code' code,
    sum((f->>'windows')::numeric) windows, sum((f->>'unconfirmed')::numeric) unconfirmed,
    sum((f->'cond'->>'fail_n')::numeric) fail_n, sum((f->'cond'->>'pass_n')::numeric) pass_n
  from data d, jsonb_array_elements(d.q->'fails') f group by 1, 2, 3
), conds as (
  select d.fx, f->>'code' code, k.cond,
    sum(coalesce((f->'cond'->'fail'->>k.cond)::numeric, 0)) in_fail,
    sum(coalesce((f->'cond'->'pass'->>k.cond)::numeric, 0)) in_pass
  from data d, jsonb_array_elements(d.q->'fails') f,
       lateral (select jsonb_object_keys(coalesce(f->'cond'->'fail', '{}') || coalesce(f->'cond'->'pass', '{}')) cond) k
  where d.side = 'B' group by 1, 2, 3
), top_cond as (
  select distinct on (c.fx, c.code) c.fx, c.code, c.cond, t.fail_n,
    c.in_fail / nullif(t.fail_n, 0) p_fail, c.in_pass / nullif(t.pass_n, 0) p_pass
  from conds c join faults t on t.fx = c.fx and t.code = c.code and t.side = 'B'
  order by c.fx, c.code, c.in_fail / nullif(t.fail_n, 0) - c.in_pass / nullif(t.pass_n, 0) desc nulls last
), metrics as (
  select p.fx, p.side, m.ord, m.metric, m.val
  from per p cross join lateral (values
    (1, 'shows / minutes', p.shows || ' / ' || round(p.judged_s / 60)),
    (2, 'build/config', p.arm),
    (3, 'rating 0-10', round(p.rating, 2)::text),
    (4, 'stuck s', round(p.stuck_s, 1)::text),
    (5, 'start s', round(p.start_s, 1)::text),
    (6, '3-beat gaps %', (select round(100.0 * sum((g->>3)::numeric)
        / nullif(sum((select sum(x::numeric) from jsonb_array_elements_text(g) x)), 0), 1)::text
        from data d, unnest(d.sgaps) g where d.fx = p.fx and d.side = p.side))
  ) m(ord, metric, val)
  union all
  select p.fx, p.side, 10, c.name || ' % of windows',
    round(100 * coalesce(t.windows, 0) / nullif(p.windows, 0), 1)::text
  from per p cross join codes c left join faults t on t.fx = p.fx and t.side = p.side and t.code = c.code
)
select 'data' part, fx, side, left(session_id, 8) item,
  to_char(started_at at time zone 'Europe/Ljubljana', 'DD.MM HH24:MI') a,
  format('dup t_s %s; swaps dsp %s / events %s; beats report %s / stored %s; good %s/%s=%s (gate %s); showlog %s; holes %s',
    dup_t, swaps_dsp, swaps_events, r->>'total_beats', beats_stored, r->>'good_beats', r->>'total_beats',
    r->>'good_ratio', r->>'good_gate', has_showlog, jsonb_array_length(coalesce(c->'holes', '[]'))) b,
  case
    when not has_showlog then 'MANJKA PODATEK: ni show loga'
    when (r->>'total_beats')::int <> beats_stored
      or abs((r->>'good_beats')::numeric / nullif((r->>'total_beats')::numeric, 0) - (r->>'good_ratio')::numeric) > 0.002
      then 'NESKLADJE: stevci udarcev'
    -- Flash: beta_dsp_log counts twice per event (on and off)
    when abs(swaps_dsp - swaps_events * case when fx = 'flash' then 2 else 1 end) > 0.01 * swaps_dsp
      then 'NESKLADJE: stevci menjav'
    when dup_t > 0 then 'OK; podvojeni t_s (menjave niso stete dvakrat)'
    else 'OK'
  end note
from data
union all
select 'ab', fx, null, metric, max(val) filter (where side = 'A'), max(val) filter (where side = 'B'), null
from metrics group by fx, ord, metric
union all
select 'cause', t.fx, 'B', c.name, t.windows || ' windows, ' || coalesce(t.unconfirmed, 0) || ' unconfirmed',
  case when k.p_fail is not null
    then format('%s: %s%% of bad, %s%% of good', k.cond, round(100 * k.p_fail), round(100 * coalesce(k.p_pass, 0))) end,
  case
    when t.windows = 0 then 'napaka: MANJKA PODATEK (ni potrjena z drugo meritvijo)'
    when k.fail_n >= 5 and k.p_fail - k.p_pass >= 0.2 then 'napaka: DOKAZANO; vzrok: VERJETNO'
    else 'napaka: DOKAZANO; vzrok: MANJKA PODATEK'
  end
from faults t join codes c using (code) left join top_cond k on k.fx = t.fx and k.code = t.code
where t.side = 'B' and (t.windows > 0 or t.unconfirmed > 0)
union all
select 'verdict', b.fx, null, 'B against A', round(a.rating, 2)::text, round(b.rating, 2)::text,
  case
    when coalesce((select windows from faults f where f.fx = b.fx and f.side = 'B' and f.code = 'flash'), 0) > 0
      then 'STOP: vec kot 3 bliski/s'
    when a.fx is null then 'ni A'
    when least(a.shows, b.shows) < 3 or least(a.judged_s, b.judged_s) < 3600
      then 'PREMALO: manj kot 3 sovi ali 60 min na stran, samo vtis'
    when b.rating >= a.rating + 0.3 and b.stuck_s / b.judged_s <= a.stuck_s / a.judged_s then 'B boljsi'
    when b.rating <= a.rating - 0.3 then 'B slabsi: vrni nazaj'
    else 'ni razlike'
  end
from per b left join per a on a.fx = b.fx and a.side = 'A'
where b.side = 'B'
order by 1, 2, 3, 4;
