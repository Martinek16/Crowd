// READ-ONLY: correlate session quality metrics with loudness across recent sessions.
// Usage: node scripts/loudness_score_analysis.js [sinceISO] (default 2026-07-01)
// Replicates webapp score inputs (effLock, flap jumps, good-beat %, adaptive OSF gate)
// and groups them by loudness (median active rms_db) + venue_profile.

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
const SINCE = process.argv[2] || '2026-07-01';

const get = async (u) => {
  const r = await fetch(BASE + u, { headers: H });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  return r.json();
};

const f = (v, d = 1) => (v == null || !isFinite(v) ? '-' : (+v).toFixed(d));
const sum = (a) => a.reduce((s, x) => s + (x || 0), 0);
const mean = (a) => (a.length ? sum(a) / a.length : null);
const med = (a) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };
const pctl = (sorted, p) => sorted.length ? sorted[Math.min(sorted.length - 1, Math.floor(p * (sorted.length - 1)))] : null;

// webapp constants (lib/analysis.ts)
const VENUE_GATE = { quiet: 0.68, moderate: 0.72, loud: 0.74 };
const ADAPTIVE_FLOOR = 0.45, ADAPTIVE_MIN_BEATS = 40, P75_FACTOR = 0.80;
const BASS_GATE = 0.13, CONF_GATE = 0.45;

function pearson(xs, ys) {
  const n = xs.length;
  if (n < 3) return null;
  const mx = mean(xs), my = mean(ys);
  let num = 0, dx = 0, dy = 0;
  for (let i = 0; i < n; i++) { num += (xs[i] - mx) * (ys[i] - my); dx += (xs[i] - mx) ** 2; dy += (ys[i] - my) ** 2; }
  return dx && dy ? num / Math.sqrt(dx * dy) : null;
}

async function analyze(sess) {
  const id = sess.session_id;
  const out = {
    id: id.slice(0, 8), started: sess.started_at.slice(5, 16), ver: sess.app_version,
    venue: sess.venue_profile || '?', durMin: (sess.duration_s || 0) / 60, effect: sess.effect_style,
  };

  // ── dsp log ──────────────────────────────────────────────────────────────
  const dr = await get(`/beta_dsp_log?session_id=eq.${id}&select=t_s,bpm,bpm_conf,silent_pct,locked_pct,drifting_pct,searching_pct,swap_count,freeze_pct,rms_db,agc_gain,osf,tg_rejects,boredom_force_events,freeze_escapes`);
  if (dr.length && dr[0].t_s?.length > 2) {
    const r = dr[0], n = r.t_s.length, winS = r.t_s[1] - r.t_s[0];
    const act = [];
    for (let i = 0; i < n; i++) if ((r.silent_pct[i] || 0) < 0.4) act.push(i);
    out.activeMin = act.length * winS / 60;
    out.rmsDb = med(act.map((i) => r.rms_db?.[i]).filter((x) => x != null && x > -60));
    out.gain = med(act.map((i) => r.agc_gain?.[i]).filter((x) => x != null));
    out.effLock = mean(act.map((i) => {
      const l = r.locked_pct[i] || 0, d = r.drifting_pct[i] || 0, s = r.searching_pct[i] || 0;
      const t = (l + d + s) || 1; return Math.min(1, l / t + 0.4 * (d / t));
    }));
    out.conf = med(act.map((i) => r.bpm_conf[i]).filter((x) => x != null));
    out.freeze = mean(act.map((i) => r.freeze_pct?.[i] || 0));
    out.swapsMin = mean(act.map((i) => (r.swap_count?.[i] || 0) / winS * 60));
    out.dspOsf = med(act.map((i) => r.osf?.[i]).filter((x) => x != null && x > 0));
    out.feTotal = sum(act.map((i) => r.freeze_escapes?.[i] || 0));
    // flap-aware jumps (webapp algo, FLAP_WINDOW 30s, tol 8)
    const jumpEv = [];
    let prev = 0, lk = false, prevSil = false;
    for (let i = 0; i < n; i++) {
      const conf = r.bpm_conf[i] || 0, sil = (r.silent_pct[i] || 0) > 0.6;
      if (!lk && conf > 0.65) lk = true;
      if (lk && prev > 0 && !prevSil && conf > 0.4 && Math.abs(r.bpm[i] - prev) > 15)
        jumpEv.push({ t: r.t_s[i], from: prev, to: r.bpm[i] });
      if (conf > 0.4) prev = r.bpm[i];
      prevSil = sil;
    }
    const isFlap = new Array(jumpEv.length).fill(false);
    for (let i = 0; i < jumpEv.length; i++)
      for (let j = i + 1; j < jumpEv.length; j++) {
        if ((jumpEv[j].t - jumpEv[i].t) * 1000 > 30000) break;
        if (Math.abs(jumpEv[j].to - jumpEv[i].from) <= 8) { isFlap[i] = true; isFlap[j] = true; }
      }
    out.flaps = isFlap.filter(Boolean).length;
    out.stickyJumps = jumpEv.length - out.flaps;
  }

  // ── beat events: OSF distribution + good% fixed vs adaptive ─────────────
  const br = await get(`/beta_beat_events?session_id=eq.${id}&select=osf,bass,bpm_conf`);
  if (br.length && br[0].osf?.length) {
    const osf = br[0].osf.filter((x) => x != null);
    const bass = br[0].bass || [];
    const conf = br[0].bpm_conf || [];
    const sorted = [...osf].sort((a, b) => a - b);
    out.beats = osf.length;
    out.osfP50 = pctl(sorted, 0.5);
    out.osfP90 = pctl(sorted, 0.9);
    out.osfP75 = pctl(sorted, 0.75);
    const venueCap = VENUE_GATE[sess.venue_profile] ?? 0.72;
    const adaptive = osf.length >= ADAPTIVE_MIN_BEATS
      ? Math.min(venueCap, Math.max(ADAPTIVE_FLOOR, out.osfP75 * P75_FACTOR)) : venueCap;
    out.gateVenue = venueCap;
    out.gateAdaptive = +adaptive.toFixed(2);
    const good = (gate) => {
      let g = 0, t = 0;
      for (let i = 0; i < osf.length; i++) {
        t++;
        if (osf[i] >= gate && (bass[i] ?? 1) >= BASS_GATE && (conf[i] ?? 1) >= CONF_GATE) g++;
      }
      return t ? g / t * 100 : null;
    };
    out.goodVenue = good(venueCap);
    out.goodAdaptive = good(adaptive);
  }

  // ── events JSON: off-beat swaps ──────────────────────────────────────────
  const ev = Array.isArray(sess.events) ? sess.events : [];
  const bs = ev.filter((e) => e.e === 'beat_sample');
  if (bs.length) {
    const sp = new Array(8).fill(0);
    let sob = 0, sdb = 0;
    for (const b of bs) {
      (b.sphase || []).forEach((v, i) => (sp[i] += v || 0));
      sob += b.sob || 0; sdb += b.sdb || 0;
    }
    const t = sum(sp) || 1;
    out.onBeatPct = (sp[7] + sp[0]) / t * 100;
    out.offBeatPct = (sp[3] + sp[4] + sp[5]) / t * 100;
    out.sob = sob; out.sdb = sdb;
  }
  return out;
}

(async () => {
  const sessions = await get(`/app_sessions?select=session_id,app_version,role,started_at,duration_s,venue_profile,effect_style,events&started_at=gte.${SINCE}&order=started_at.asc`);
  const solo = sessions.filter((s) => s.role !== 'client' && (s.duration_s || 0) > 120);
  console.log(`${sessions.length} sessions since ${SINCE}; analyzing ${solo.length} non-client >2min`);

  const rows = [];
  for (const s of solo) {
    try { rows.push(await analyze(s)); } catch (e) { console.error(`${s.session_id.slice(0, 8)}: ${e.message}`); }
  }

  // per-session table
  console.log('\nid       date        ver    venue    dur  rmsDb  gain effLck conf  flap stky swp/m  frz%  beats osfP50 osfP90 gateV gateA goodV% goodA% onBt% offBt%');
  for (const r of rows) {
    console.log([
      r.id, r.started, r.ver.padEnd(6), (r.venue || '?').padEnd(8), f(r.durMin, 0).padStart(4),
      f(r.rmsDb, 1).padStart(6), f(r.gain, 1).padStart(5), f(r.effLock * 100, 0).padStart(5) + '%',
      f(r.conf, 2).padStart(5), String(r.flaps ?? '-').padStart(4), String(r.stickyJumps ?? '-').padStart(4),
      f(r.swapsMin, 0).padStart(5), f(r.freeze * 100, 1).padStart(5),
      String(r.beats ?? '-').padStart(6), f(r.osfP50, 2).padStart(6), f(r.osfP90, 2).padStart(6),
      f(r.gateVenue, 2).padStart(5), f(r.gateAdaptive, 2).padStart(5),
      f(r.goodVenue, 0).padStart(5) + '%', f(r.goodAdaptive, 0).padStart(5) + '%',
      f(r.onBeatPct, 0).padStart(4) + '%', f(r.offBeatPct, 1).padStart(5) + '%',
    ].join(' '));
  }

  // loudness buckets
  const withDb = rows.filter((r) => r.rmsDb != null);
  const buckets = [
    ['quiet   (<-38dB)', withDb.filter((r) => r.rmsDb < -38)],
    ['mid  (-38..-28dB)', withDb.filter((r) => r.rmsDb >= -38 && r.rmsDb < -28)],
    ['loud    (>=-28dB)', withDb.filter((r) => r.rmsDb >= -28)],
  ];
  console.log('\n── by measured loudness (median active rms_db) ──');
  console.log('bucket              n  effLock conf  flaps goodV% goodA% onBt% offBt% osfP50 fe/h');
  for (const [label, b] of buckets) {
    if (!b.length) { console.log(`${label.padEnd(18)} 0`); continue; }
    console.log([
      label.padEnd(18), String(b.length).padStart(2),
      f(mean(b.map((r) => r.effLock * 100)), 0).padStart(6) + '%',
      f(mean(b.map((r) => r.conf)), 2).padStart(5),
      f(mean(b.map((r) => r.flaps)), 1).padStart(5),
      f(mean(b.filter((r) => r.goodVenue != null).map((r) => r.goodVenue)), 0).padStart(5) + '%',
      f(mean(b.filter((r) => r.goodAdaptive != null).map((r) => r.goodAdaptive)), 0).padStart(5) + '%',
      f(mean(b.filter((r) => r.onBeatPct != null).map((r) => r.onBeatPct)), 0).padStart(4) + '%',
      f(mean(b.filter((r) => r.offBeatPct != null).map((r) => r.offBeatPct)), 1).padStart(5) + '%',
      f(mean(b.filter((r) => r.osfP50 != null).map((r) => r.osfP50)), 2).padStart(6),
      f(mean(b.map((r) => (r.feTotal || 0) / Math.max(0.1, r.activeMin / 60))), 1).padStart(5),
    ].join(' '));
  }

  // venue_profile buckets
  console.log('\n── by venue_profile (app calibration) ──');
  const venues = ['quiet', 'moderate', 'loud'];
  console.log('venue      n  rmsDb  effLock conf  goodV% goodA% offBt%');
  for (const v of venues) {
    const b = rows.filter((r) => r.venue === v);
    if (!b.length) continue;
    console.log([
      v.padEnd(9), String(b.length).padStart(2),
      f(mean(b.filter((r) => r.rmsDb != null).map((r) => r.rmsDb)), 1).padStart(6),
      f(mean(b.filter((r) => r.effLock != null).map((r) => r.effLock * 100)), 0).padStart(6) + '%',
      f(mean(b.filter((r) => r.conf != null).map((r) => r.conf)), 2).padStart(5),
      f(mean(b.filter((r) => r.goodVenue != null).map((r) => r.goodVenue)), 0).padStart(5) + '%',
      f(mean(b.filter((r) => r.goodAdaptive != null).map((r) => r.goodAdaptive)), 0).padStart(5) + '%',
      f(mean(b.filter((r) => r.offBeatPct != null).map((r) => r.offBeatPct)), 1).padStart(5) + '%',
    ].join(' '));
  }

  // correlations
  const pairs = [
    ['rmsDb vs goodVenue%', withDb.filter((r) => r.goodVenue != null)],
    ['rmsDb vs goodAdaptive%', withDb.filter((r) => r.goodAdaptive != null)],
    ['rmsDb vs effLock', withDb.filter((r) => r.effLock != null)],
    ['rmsDb vs conf', withDb.filter((r) => r.conf != null)],
    ['rmsDb vs offBeat%', withDb.filter((r) => r.offBeatPct != null)],
    ['rmsDb vs osfP50', withDb.filter((r) => r.osfP50 != null)],
  ];
  console.log('\n── Pearson r (session-level) ──');
  for (const [label, b] of pairs) {
    const key = label.split(' vs ')[1];
    const map = { 'goodVenue%': 'goodVenue', 'goodAdaptive%': 'goodAdaptive', effLock: 'effLock', conf: 'conf', 'offBeat%': 'offBeatPct', osfP50: 'osfP50' };
    const r = pearson(b.map((x) => x.rmsDb), b.map((x) => x[map[key]]));
    console.log(`${label.padEnd(26)} r=${f(r, 2)}  (n=${b.length})`);
  }
})();
