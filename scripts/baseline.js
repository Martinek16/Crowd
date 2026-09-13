// Runs every query from docs/lighting/QUERIES.md and prints the baseline.
//
//   node scripts/baseline.js
//
// These numbers are the A arm for the GridEngine rework. They cannot be
// obtained retroactively, which is why they are captured before anything is
// switched on. Re-run after phase 4 and compare.
//
// Connection comes from SUPABASE_DB_URL; nothing about it is ever printed.
const { Client } = require('pg');

const CONN = process.env.SUPABASE_DB_URL;
if (!CONN) {
  console.error('SUPABASE_DB_URL is not set. See scripts/db.js.');
  process.exit(2);
}

const Q = [
  ['Q8 — sessions by version and style (run this first)', `
    select app_version, effect_style, count(*) n, sum(duration_s) dur_s,
           max(started_at) last_seen
      from app_sessions
     where app_version like '1.5%' and ended_at is not null
     group by 1,2 order by 1 desc, 3 desc`],

  ['Q1 — swaps by path', `
    with ev as (
      select s.app_version, s.session_id, e
        from app_sessions s, lateral jsonb_array_elements(s.events) e
       where s.app_version like '1.5%' and s.ended_at is not null
    ), sw as (
      select app_version, k as path, sum((v)::text::numeric) n
        from ev, lateral jsonb_each(ev.e->'swaps') as x(k,v)
       where ev.e->>'e' = 'beat_sample'
       group by 1,2
    )
    select app_version, path, n,
           round(100*n/sum(n) over (partition by app_version),1) pct
      from sw order by app_version desc, n desc`],

  ['Q2 — swaps, pulses and anomalies per session', `
    with ev as (
      select s.session_id, s.app_version, s.duration_s, e
        from app_sessions s, lateral jsonb_array_elements(s.events) e
       where s.app_version like '1.5%' and s.ended_at is not null
    )
    select session_id, app_version, max(duration_s) dur_s,
      count(*) filter (where e->>'e'='beat_sample')  bs,
      count(*) filter (where e->>'e'='swap_drought') drought,
      count(*) filter (where e->>'e'='swap_burst')   burst,
      sum(coalesce((e->>'pulses')::numeric,0))
        filter (where e->>'e'='beat_sample') pulses
      from ev group by 1,2 order by 2 desc, 3 desc`],

  ['Q4 — decision-chain blocks', `
    with ev as (
      select s.app_version, e
        from app_sessions s, lateral jsonb_array_elements(s.events) e
       where s.app_version like '1.5%' and s.ended_at is not null
         and e->>'e'='beat_sample'
    ), b as (
      select app_version, k reason, sum(v::text::numeric) n
        from ev, lateral jsonb_each(ev.e->'blocks') x(k,v) group by 1,2
    )
    select app_version, jsonb_object_agg(reason, n) blocks, sum(n) total
      from b group by 1 order by 1 desc`],

  ['Q5 — bass bucket vs rescue-path share', `
    with s as (
      select session_id, app_version, duration_s,
             (report->'audio_input'->>'bass_ratio')::numeric bass, events
        from app_sessions
       where ended_at is not null and duration_s > 300
         and report->'audio_input'->>'bass_ratio' is not null
         and effect_style='basic'
    ), ev as (
      select s.*, e from s, lateral jsonb_array_elements(s.events) e
       where e->>'e'='beat_sample'
    ), sw as (
      select session_id, bass, k path, sum(v::text::numeric) n
        from ev, lateral jsonb_each(ev.e->'swaps') x(k,v) group by 1,2,3
    )
    select case when bass < 0.20 then 'a_bass<0.20'
                when bass < 0.28 then 'b_0.20-0.28'
                else 'c_bass>=0.28' end bucket,
      count(distinct session_id) sessions, round(avg(bass),3) avg_bass,
      sum(n) swaps,
      round(sum(n) filter (where path in ('wd','tx','txm'))*100.0/sum(n),2)
        pct_rescue
      from sw group by 1 order by 1`],

  ['Q6 — bass_ratio distribution, all versions', `
    select count(*) n,
      min((report->'audio_input'->>'bass_ratio')::numeric) min_bass,
      percentile_disc(0.05) within group (
        order by (report->'audio_input'->>'bass_ratio')::numeric) p05,
      percentile_disc(0.50) within group (
        order by (report->'audio_input'->>'bass_ratio')::numeric) p50,
      max((report->'audio_input'->>'bass_ratio')::numeric) max_bass
      from app_sessions
     where ended_at is not null
       and report->'audio_input'->>'bass_ratio' is not null
       and duration_s > 60`],

  ['Q7 — live pulse config', `
    select app_version, se_pulse_gain, se_hold_pulse, se_pulse_saturate,
           se_pulse_warmup_floor, se_pulse_conf_thresh, se_ucm_pulse_only
      from dsp_version_config
     where app_version in ('1.4.9','1.5.0','1.5.1','1.5.2')
     order by app_version`],

  ['Q9 — swap gaps segmented by battery state (G-17)', `
    with ev as (
      select s.session_id, s.app_version, s.duration_s, s.battery_start,
             s.low_power_mode, s.thermal_peak, e
        from app_sessions s, lateral jsonb_array_elements(s.events) e
       where s.app_version like '1.5%' and s.ended_at is not null
         and e->>'e'='beat_sample' and s.effect_style='basic'
    ), sw as (
      select session_id, duration_s, battery_start, low_power_mode,
             thermal_peak, sum(v::text::numeric) n
        from ev, lateral jsonb_each(ev.e->'swaps') x(k,v)
       group by 1,2,3,4,5
    )
    select case
             when low_power_mode then 'x_low_power'
             when thermal_peak in ('critical','serious') then 'y_thermal'
             when battery_start < 0.05 then 'a_batt<5%'
             when battery_start < 0.15 then 'b_batt<15%'
             else 'c_normal' end bucket,
           count(*) sessions, round(avg(battery_start)::numeric,1) avg_batt,
           sum(n) swaps, round(sum(n)/sum(duration_s)::numeric,3) swaps_per_s
      from sw group by 1 order by 1`],

  ['Q10 — swap_interval_cv (exists only from the build that ships it)', `
    select count(*) windows_with_metric
      from app_sessions s, lateral jsonb_array_elements(s.events) e
     where e->>'e'='beat_sample' and e ? 'swap_interval_cv'`],

  ['Q11 — fol_stale, client follower staleness (Q-4)', `
    select count(*) windows_with_metric
      from app_sessions s, lateral jsonb_array_elements(s.events) e
     where e->>'e'='beat_sample' and e ? 'fol_stale'`],
];

(async () => {
  const client = new Client({
    connectionString: CONN,
    ssl: { rejectUnauthorized: false },
  });
  await client.connect();
  console.log(`# Baseline captured ${new Date().toISOString()}`);

  for (const [label, sql] of Q) {
    console.log(`\n### ${label}`);
    try {
      const r = await client.query(sql);
      if (r.rows.length === 0) {
        console.log('(0 rows)');
      } else {
        console.table(r.rows);
      }
    } catch (e) {
      console.error(`FAILED: ${e.message}`);
    }
  }
  await client.end();
  process.exit(0);
})().catch((e) => {
  console.error(`failed: ${e.message}`);
  process.exit(1);
});
