// READ-ONLY compact digest of ONE session (default: latest). Designed to answer
// the recurring beat-quality questions in ~30 lines of output:
//   node scripts/session_digest.js            -> latest session
//   node scripts/session_digest.js <uuid>     -> specific session
//   node scripts/session_digest.js latest 3   -> latest 3, one digest each
// Key: env SUPABASE_KEY, else dart_defines/dev.json.

const fs = require('fs');
const path = require('path');
let KEY = process.env.SUPABASE_KEY;
if (!KEY) {
  try {
    KEY = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'dart_defines', 'dev.json'), 'utf8')).SUPABASE_KEY;
  } catch (_) { /* fallthrough */ }
}
if (!KEY) { console.error('no SUPABASE_KEY'); process.exit(1); }
const BASE = 'https://opgnspbhyatctxbtwpkx.supabase.co/rest/v1';
const H = { apikey: KEY, Authorization: `Bearer ${KEY}` };
const get = async (u) => {
  const r = await fetch(BASE + u, { headers: H });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  return r.json();
};

const f = (v, d = 1) => (v == null || !isFinite(v) ? '-' : (+v).toFixed(d));
const sum = (a) => a.reduce((s, x) => s + (x || 0), 0);
const mean = (a) => (a.length ? sum(a) / a.length : null);
const med = (a) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };
const pw = (x, pts) => { if (x <= pts[0][0]) return pts[0][1]; for (let i = 1; i < pts.length; i++) { if (x <= pts[i][0]) { const [a, va] = pts[i - 1], [b, vb] = pts[i]; return va + (x - a) / (b - a) * (vb - va); } } return pts[pts.length - 1][1]; };

async function digest(sess) {
  // Heavy tables (beta_dsp_log/beta_beat_events) key on app_sessions.session_id,
  // NOT the table PK app_sessions.id — the two uuids differ.
  const id = sess.session_id || sess.id;
  const ev = Array.isArray(sess.events) ? sess.events : [];
  const durMin = ev.length ? (ev[ev.length - 1].t || 0) / 60000 : null;
  console.log(`\n=== ${id.slice(0, 8)}  v${sess.app_version}  ${sess.role || '?'}  ${sess.started_at}  dur ${f(durMin)}min ===`);

  // ── events: counts + beat_sample aggregates ─────────────────────────────
  const counts = {};
  for (const e of ev) counts[e.e] = (counts[e.e] || 0) + 1;
  const bs = ev.filter((e) => e.e === 'beat_sample');
  const jumps = counts.bpm_jump || 0;
  console.log(`events: bpm_jump ${jumps} (${f(durMin ? jumps / durMin : null)}/min) | swap_burst ${counts.swap_burst || 0} | swap_drought ${counts.swap_drought || 0} | beat_samples ${bs.length}`);

  if (bs.length) {
    const agg = { sp: new Array(8).fill(0), good: 0, bad: 0, goff: [], paths: {} };
    for (const b of bs) {
      (b.sphase || []).forEach((v, i) => (agg.sp[i] += v || 0));
      agg.good += b.good || 0; agg.bad += b.bad || 0;
      if (b.goff != null) agg.goff.push(b.goff);
      for (const [k, v] of Object.entries(b.swaps || {})) agg.paths[k] = (agg.paths[k] || 0) + v;
    }
    const spTot = sum(agg.sp) || 1;
    const onBeat = (agg.sp[7] + agg.sp[0]) / spTot * 100;
    const offBeat = (agg.sp[3] + agg.sp[4] + agg.sp[5]) / spTot * 100;
    console.log(`sphase: on-beat(7+0) ${f(onBeat)}%  off(3-5) ${f(offBeat)}%  [${agg.sp.join(',')}]`);
    console.log(`beats: good ${agg.good}/${agg.good + agg.bad} (${f(agg.good / Math.max(1, agg.good + agg.bad) * 100)}%) | goff med ${f(med(agg.goff), 0)}ms range ${f(Math.min(...agg.goff), 0)}..${f(Math.max(...agg.goff), 0)} | paths ${JSON.stringify(agg.paths)}`);
    // early vs late halves (degradation check)
    const half = Math.floor(bs.length / 2);
    for (const [label, part] of [['early', bs.slice(0, half)], ['late ', bs.slice(half)]]) {
      const sp = new Array(8).fill(0); let g = 0, b2 = 0; const go = [];
      for (const b of part) { (b.sphase || []).forEach((v, i) => (sp[i] += v || 0)); g += b.good || 0; b2 += b.bad || 0; if (b.goff != null) go.push(b.goff); }
      const t = sum(sp) || 1;
      console.log(`  ${label}: on-beat ${f((sp[7] + sp[0]) / t * 100)}%  good ${f(g / Math.max(1, g + b2) * 100)}%  goff ${f(med(go), 0)}ms`);
    }
  }

  // ── dsp: tempo, lock, swaps + webapp-score jump replay ──────────────────
  const dr = await get(`/beta_dsp_log?session_id=eq.${id}&select=t_s,bpm,bpm_conf,silent_pct,locked_pct,drifting_pct,searching_pct,swap_count,freeze_pct`);
  if (dr.length && dr[0].t_s?.length > 2) {
    const r = dr[0], n = r.t_s.length, winS = r.t_s[1] - r.t_s[0];
    const act = [];
    for (let i = 0; i < n; i++) if ((r.silent_pct[i] || 0) * 100 < 40) act.push(i);
    const bpmA = act.map((i) => r.bpm[i]).filter((x) => x > 0);
    const bpmS = [...bpmA].sort((a, b) => a - b);
    const p = (q) => bpmS[Math.floor(q * (bpmS.length - 1))];
    const lock = mean(act.map((i) => {
      const l = r.locked_pct[i] || 0, d = r.drifting_pct[i] || 0, s = r.searching_pct[i] || 0;
      const t = (l + d + s) || 1; return Math.min(1, l / t + 0.4 * (d / t));
    }));
    const swapsMin = mean(act.map((i) => (r.swap_count[i] || 0) / winS * 60));
    const frz = mean(act.map((i) => r.freeze_pct[i] || 0));
    // exact webapp BPM-jump algorithm + first-jump time
    let j = 0, prev = 0, lk = false, prevSil = false, firstJumpMin = null;
    for (let i = 0; i < n; i++) {
      const conf = r.bpm_conf[i] || 0, sil = (r.silent_pct[i] || 0) * 100 > 60;
      if (!lk && conf > 0.65) lk = true;
      if (lk && prev > 0 && !prevSil && conf > 0.4 && Math.abs(r.bpm[i] - prev) > 15) {
        j++; if (firstJumpMin == null) firstJumpMin = (r.t_s[i] - r.t_s[0]) / 60;
      }
      if (conf > 0.4) prev = r.bpm[i];
      prevSil = sil;
    }
    const bpmPts = pw(j, [[0, 0.85], [2, 0.5], [5, 0.25], [8, 0]]);
    console.log(`dsp: bpm med ${f(med(bpmA), 0)} (p10-p90 ${f(p(0.1), 0)}-${f(p(0.9), 0)}) | effLock ${f(lock * 100, 0)}% | swaps ${f(swapsMin, 0)}/min | freeze ${f(frz * 100, 0)}% | conf med ${f(med(act.map((i) => r.bpm_conf[i])), 2)}`);
    console.log(`score-jumps (webapp algo): ${j} jumps -> bpmStab ${f(bpmPts, 2)}/0.85 pts${firstJumpMin != null ? ` | first jump @ ${f(firstJumpMin)}min` : ''}`);
  } else {
    console.log('dsp: no beta_dsp_log rows');
  }
}

(async () => {
  const arg = process.argv[2];
  const count = parseInt(process.argv[3] || '1', 10);
  let sessions;
  if (arg && arg !== 'latest') {
    sessions = await get(`/app_sessions?or=(id.eq.${arg},session_id.eq.${arg})&select=id,session_id,app_version,role,started_at,events`);
  } else {
    sessions = await get(`/app_sessions?select=id,session_id,app_version,role,started_at,events&order=started_at.desc&limit=${count}`);
  }
  if (!sessions.length) { console.log('no sessions found'); return; }
  for (const s of sessions.reverse()) await digest(s);
})();
