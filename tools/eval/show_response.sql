-- How one phone show answered what it heard. Read only; no full show log needed.
-- Source: beta_dsp_log, one row per ~2 s (level, colour changes, tempo), and the 10 s brightness.
-- Change the id in `target` to look at an older show (default: the newest of 5 min or more).
-- Flash counts twice per switch (on and off) in changes/min.
-- Limits: 2 s steps; which colour or whether the torch is lit while holding is not in this data.
with target as (
  select session_id, effect_style fx, events from app_sessions
  where duration_s >= 300 order by started_at desc limit 1
), raw as (
  select distinct on (u.t) u.*
  from target g join beta_dsp_log l using (session_id),
       unnest(l.t_s, l.rms_db, l.silent_pct, l.swap_count, l.bpm) u(t, db, sil, sw, tempo)
  order by u.t
), lvl as (
  select percentile_cont(0.75) within group (order by db) p75 from raw where sil <= 0.5
), r as (
  select raw.*, case when sil > 0.5 or db < -35 then 'silence'
                     when db < lvl.p75 - 12 then 'quiet' else 'loud' end cls,
         row_number() over (order by t) i
  from raw, lvl
), runs as (
  select *, i - row_number() over (partition by cls = 'silence' order by t) grp from r
), silences as (
  -- changes counted only in fully silent rows after the first such row (2 s grace)
  select min(t) a, max(t) b, count(*) n,
         coalesce(sum(sw) filter (where sil >= 0.99 and t > first_t), 0) changes
  from (select *, min(t) filter (where sil >= 0.99) over (partition by grp) first_t
        from runs where cls = 'silence') s
  group by grp having count(*) >= 2
), returns as (
  select s.a, s.b, (select min(t) from r where r.t > s.b and r.sw > 0) c from silences s
), still as (
  select min(t) a, max(t) b, count(*) n, min(cls) lo, max(cls) hi
  from (select *, i - row_number() over (order by t) grp from r where sw = 0 and cls <> 'silence') x
  group by grp having count(*) >= 3
), tempo as (
  select t, tempo, lag(tempo) over (order by t) prev from r where cls <> 'silence' and tempo > 0
), fast as (
  select min(t) a, max(t) b, count(*) n, round(avg(tempo)) bpm
  from (select *, i - row_number() over (order by t) grp from r where cls <> 'silence' and tempo >= 150) x
  group by grp having count(*) >= 10
), brt as (
  select case when (select avg((r.cls = 'silence')::int) from r
                    where r.t > (e->>'t')::numeric / 1000 - 10 and r.t <= (e->>'t')::numeric / 1000) >= 0.7
              then 'silence' else 'music' end cls,
         (e->>'brt_50')::numeric b
  from target g, jsonb_array_elements(g.events) e
  where e->>'e' = 'beat_sample' and e ? 'brt_50'
), out(ord, part, at_s, to_s, detail, verdict) as (
  select 0, 'show', 0::numeric, max(t)::numeric,
    (select fx || ' ' || session_id from target), null from r
  union all
  select 1, 'level ' || cls, null, null,
    format('%s min, %s changes/min', round(count(*) * 2.09 / 60, 1), round(sum(sw) / (count(*) * 2.09 / 60), 1)), null
  from r group by cls
  union all
  select 2, 'silence', a::numeric, b::numeric, format('%s colour changes while silent', changes),
    case when changes = 0 then 'OK: held' else 'NOT OK: changed in silence' end from silences
  union all
  select 3, 'return', b::numeric, c::numeric, format('first change after %s s', round((c - b)::numeric)),
    case when c is null then 'end of show' when c - b <= 4.5 then 'OK' else 'NOT OK: late' end from returns
  union all
  select 4, 'held in sound', a::numeric, b::numeric, format('no change for about %s s (%s)', n * 2,
      case when lo = hi then lo else 'loud and quiet' end),
    case when hi = 'quiet' and lo = 'quiet' then 'CHECK: quiet part' else 'NOT OK: stood still' end from still
  union all
  select 5, 'tempo double/half', t::numeric, null, format('%s -> %s BPM', round(prev::numeric), round(tempo::numeric)),
    'CHECK' from tempo where tempo / prev between 1.8 and 2.2 or tempo / prev between 0.45 and 0.55
  union all
  select 6, 'fast 150+', a::numeric, b::numeric, format('about %s BPM', bpm), 'CHECK: real or doubled' from fast
  union all
  select 7, 'brightness ' || cls, null, null, format('median %s over %s windows', round((percentile_cont(0.5)
      within group (order by b))::numeric, 2), count(*)), null from brt group by cls
  union all
  select 8, 'end', max(t) filter (where cls <> 'silence')::numeric, max(t)::numeric,
    format('%s s of silence at the end', round((max(t) - max(t) filter (where cls <> 'silence'))::numeric)),
    case when max(t) - max(t) filter (where cls <> 'silence') > 130 then 'NOT OK: should close after 120 s' else 'OK' end from r
)
select part,
  case when at_s is not null then to_char((at_s || ' seconds')::interval, 'HH24:MI:SS') end from_t,
  case when to_s is not null then to_char((to_s || ' seconds')::interval, 'HH24:MI:SS') end to_t,
  detail, verdict
from out order by ord, at_s;
