// Test-day report: one fixed playlist, several runs, scored per track.
//
//   node scripts/test_day.js replay <trace> --tags .off,.a,.ah --labels <labels.json>
//   node scripts/test_day.js sessions <id>[,<id>...] --traces <trace>[,<trace>...] --labels <labels.json>
//   node scripts/test_day.js fit <trace> --labels <labels.json>        # the cuts only
//
// `replay`:   one recording replayed offline with different flags —
//   tools/results/<trace>.show.w0.25<tag>.jsonl from
//   `TAG=<tag> EXTRA=<flags> SIGNALS=<trace> flutter test tools/replay_show.dart`
//   (the trace itself: tools/run_field_trace.sh <trace>).
// `sessions`: live runs from app_sessions (SUPABASE_DB_URL, read-only role,
//   never printed); each session is cut with the feature trace recorded in
//   the same run (--traces, same order). Trace time = session time: both are
//   wall-clock ms, and the session's t = 0 is its started_at.
//
// WHERE THE TRACKS ARE (fit). The playlist is played back to back with gaps
// of a few seconds, so the cuts are fitted, not detected:
//   * dips: >= 0.5 s where the 0.3 s mean rms is under 0.005 (a gap between
//     tracks is digital silence, sometimes under a second after a fade);
//   * the final silence track = the last quiet stretch >= 20 s; the track
//     before it (speech) ends where it starts;
//   * the music tracks between are aligned to the dips by dynamic
//     programming over the playlist durations (`dur_s`): a track may be
//     shorter than listed (skipped / cut) at a cost, never longer by more
//     than 10 s; a boundary with no dip is allowed at a higher cost.
//   A track is flagged UNCERTAIN when a boundary had no dip or it came out
//   more than 8 % shorter than listed. Each track is scored on its middle
//   only: 10 s trimmed at both ends.
//
// DRUMS (drums: "first" | "largest"): the biggest step among the raw bass
// band, the sub band and the level of the trace, 1 s medians, 8 s after vs
// before. "first": the biggest step in the first 90 s (an intro, then the
// band). "largest": the biggest step after the first 20 s (a drop after a
// build-up). Flagged uncertain under a 2x step. The part before is scored
// with `expect_before`, trimmed 3 s at the track start instead of 10 when
// that start sat on a real gap, so a short intro still has a score.
//
// Labels (tools/test_day_labels.json): {"tracks": [{"i", "title", "type",
//   "dur_s", "bpm_hint", "expect", "drums", "expect_before"}, ...]}
//   expect: every_beat (>= 0.85 swaps / tempo beat) | every_2nd (0.35-0.8) |
//           beat_or_2nd (>= 0.35) | calm (< 0.35) | none (< 0.1) |
//           on_hits (<= 10 % swaps without an onset) | report (no verdict)
//   A `silence` track is scored as swaps from 1.5 s into it.
'use strict';
const fs = require('fs');
const path = require('path');

const GAP_S = 2.5;
const TRIM_S = 10;
const FLAG_KEYS = ['eg', 'bpl', 'bhd', 'bplap', 'bpha', 'bscap', 'bph', 'bll', 'bsg'];

function arg(name) {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : null;
}
const median = (a) => {
  if (!a.length) return null;
  const s = [...a].sort((x, y) => x - y);
  return s[Math.floor(s.length / 2)];
};
const f = (v, d = 2) => (v == null || !isFinite(v) ? '-' : v.toFixed(d));
const pct = (v) => (v == null || !isFinite(v) ? '-' : `${Math.round(v * 100)}%`);
const classify = (spb) => (spb >= 0.8 ? 'beat' : spb >= 0.35 ? 'second' : 'calm');

function readJsonl(p) {
  return fs.readFileSync(p, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
}

// ── fit ────────────────────────────────────────────────────────────────────
function loadTrace(trace) {
  const fr = readJsonl(path.join('tools/results', `${trace}.golden.jsonl`)).filter((r) => r.type === 'features');
  const t0 = fr[0].t;
  // 100 ms bins: rms and bass.
  const n = Math.ceil((fr[fr.length - 1].t - t0) / 100) + 1;
  const rms = new Float64Array(n), bass = new Float64Array(n), sub = new Float64Array(n);
  const cnt = new Float64Array(n);
  for (const x of fr) {
    const i = Math.floor((x.t - t0) / 100);
    rms[i] += x.rms || 0;
    bass[i] += x.bassRaw != null ? x.bassRaw : ((x.bands || [])[1] || 0);
    sub[i] += (x.bands || [])[0] || 0;
    cnt[i]++;
  }
  for (let i = 0; i < n; i++) if (cnt[i]) { rms[i] /= cnt[i]; bass[i] /= cnt[i]; sub[i] /= cnt[i]; }
  return { t0, n, rms, bass, sub, durS: (n - 1) / 10 };
}

// Stretches where the rms, averaged over `win` 100 ms bins, stays under
// thr for at least minS: [startS, endS].
function quietRuns(tr, thr, minS, win = 10) {
  const out = [];
  let acc = 0, s = null;
  for (let i = 0; i < tr.n; i++) {
    acc += tr.rms[i];
    if (i >= win) acc -= tr.rms[i - win];
    const m = acc / Math.min(i + 1, win);
    const t = (i - win / 2) / 10;
    if (m < thr) { if (s == null) s = t; } else if (s != null) {
      if (t - s >= minS) out.push([s, t]);
      s = null;
    }
  }
  if (s != null && tr.durS - s >= minS) out.push([s, tr.durS]);
  return out;
}

function fit(tr, labels) {
  const tracks = labels.tracks;
  const silIdx = tracks.findIndex((t) => t.type === 'silence');
  const played = silIdx >= 0 ? tracks.slice(0, silIdx) : tracks;
  // A gap between tracks can be as short as 0.8 s of digital silence after a
  // fade (run 1, Lady -> Believer at 220.2 s), so gaps are read at 0.3 s.
  const dips = quietRuns(tr, 0.005, 0.5, 3);
  const flags = [];
  // End anchor: the final quiet stretch >= 20 s is the silence track.
  const tail = quietRuns(tr, 0.01, 20).filter((r) => r[1] >= tr.durS - 1).pop();
  const endS = silIdx >= 0 && tail ? tail[0] : tr.durS;
  // No final silence = the run stopped early (crash, stop): the trace ends
  // inside some track, and the tracks after it were never played.
  const truncated = silIdx >= 0 && !tail;
  if (truncated) flags.push('no final silence — the run stopped early; tracks after the last one fitted are missing');
  // The track before the silence (speech) is anchored to its end.
  let lastStart = null;
  const nMusic = played.length - (silIdx >= 0 && tail ? 1 : 0);
  if (nMusic < played.length) {
    const want = endS - played[played.length - 1].dur_s - GAP_S;
    const near = dips.map((d) => d[1]).filter((e) => Math.abs(e - want) <= 8)
      .sort((a, b) => Math.abs(a - want) - Math.abs(b - want))[0];
    lastStart = near != null ? near : want;
  }
  const musicEnd = lastStart != null ? lastStart : endS;
  // DP over the music tracks: states = possible start times of track k.
  let states = new Map([[0, { t: 0, cost: 0, prev: null, real: true }]]);
  const hist = [states];
  // Truncated run: any state whose track contains the end of the trace may
  // be the last one (no cost for being cut — the run was).
  const terminals = [];
  for (let k = 0; k < nMusic; k++) {
    if (truncated) {
      for (const [key, st] of states) {
        if (st.t < tr.durS && tr.durS <= st.t + played[k].dur_s + 10) terminals.push({ k, key, cost: st.cost });
      }
    }
    const d = played[k].dur_s;
    const next = new Map();
    const put = (t, cost, prev, real) => {
      const key = Math.round(t);
      const cur = next.get(key);
      if (!cur || cost < cur.cost) next.set(key, { t, cost, prev, real });
    };
    const lenCost = (L) => (L > d + 10 ? Infinity : Math.max(0, d - L) / d);
    for (const [key, st] of states) {
      const s = st.t;
      if (k === nMusic - 1) {
        // The last music track ends where the anchored part starts.
        const L = musicEnd - GAP_S - s;
        if (L >= 0.3 * d && L <= d + 10) put(musicEnd, st.cost + lenCost(L), key, lastStart == null || dips.some((x) => Math.abs(x[1] - musicEnd) < 0.2));
        continue;
      }
      for (const [g0, g1] of dips) {
        const L = g0 - s;
        if (L < 0.3 * d || L > d + 10) continue;
        put(g1, st.cost + lenCost(L) + (Math.abs(L - d) <= 8 ? 0 : 0.05), key, true);
      }
      put(s + d + GAP_S, st.cost + 0.3, key, false);
    }
    states = next;
    hist.push(states);
  }
  // Walk back: starts[k] = start of music track k, starts[nMusic] = musicEnd.
  const starts = new Array(nMusic + 1);
  const real = new Array(nMusic + 1);
  let bestKey = null, best = Infinity;
  let lastK = nMusic;
  if (truncated) {
    for (const t of terminals) if (t.cost < best) { best = t.cost; bestKey = t.key; lastK = t.k; }
  } else {
    for (const [key, st] of states) if (st.cost < best) { best = st.cost; bestKey = key; }
  }
  if (bestKey == null) {
    flags.push('no consistent fit — durations do not fit this run; cut at the listed durations');
    let s = 0;
    for (let k = 0; k <= nMusic; k++) { starts[k] = s; real[k] = false; if (k < nMusic) s += played[k].dur_s + GAP_S; }
  } else {
    let key = bestKey;
    for (let k = lastK; k >= 0; k--) {
      const st = hist[k].get(key);
      starts[k] = st.t;
      real[k] = st.real;
      key = st.prev;
    }
  }
  const out = [];
  const nOut = truncated ? lastK + 1 : played.length;
  for (let k = 0; k < nOut; k++) {
    const s = k < nMusic ? starts[k] : lastStart;
    const e = truncated && k === lastK ? tr.durS
      : (k < nMusic ? gapBefore(dips, starts[k + 1]) : endS);
    const len = e - s;
    const why = [];
    if (k > 0 && k < nMusic && !real[k]) why.push('start not on a gap');
    if (k < nMusic && k + 1 < nMusic && !real[k + 1]) why.push('end not on a gap');
    if (truncated && k === lastK) why.push(`run ended ${Math.round(len)} s into it`);
    else if (len < 0.92 * played[k].dur_s) why.push(`${Math.round(len)} s of ${played[k].dur_s} s played`);
    out.push({ lab: played[k], start: s, end: e, startReal: k === 0 || k >= nMusic || real[k], why });
  }
  if (silIdx >= 0 && !truncated) out.push({ lab: tracks[silIdx], start: endS, end: tr.durS, silence: true, why: [] });
  for (const t of out) {
    if (!t.lab.drums) continue;
    const r = drumsIn(tr, t.start, t.end, t.lab.drums);
    t.drumsS = r.at;
    t.drumsRatio = r.ratio;
    if (r.at == null || r.ratio < 2) t.why.push(`drum entry weak (x${f(r.ratio, 1)})`);
  }
  return { tracks: out, flags };
}

// Where the gap before a track that starts at startS begins.
function gapBefore(dips, startS) {
  const d = dips.find((x) => Math.abs(x[1] - startS) < 0.2);
  return d ? d[0] : startS - GAP_S;
}

// The drums as the step of whichever low-end measure steps the most: the raw
// bass band (60-250 Hz), the sub band, or the level. Guitar already fills the
// bass band in a rock intro (run 1, Highway to Hell: bass x1.8, sub x2.3 at
// the same second), so no single one is reliable.
function drumsIn(tr, s, e, mode) {
  let best = { at: null, ratio: 0 };
  for (const series of [tr.bass, tr.sub, tr.rms]) {
    const r = stepIn(series, tr.n, s, e, mode);
    if (r.at != null && (best.at == null || r.ratio > best.ratio)) best = r;
  }
  return best;
}

function stepIn(series, n, s, e, mode) {
  const sec = [];
  for (let t = Math.ceil(s); t < e; t++) {
    const v = [];
    for (let i = t * 10; i < (t + 1) * 10 && i < n; i++) v.push(series[i]);
    sec.push(median(v) || 0);
  }
  let best = { at: null, ratio: 0 };
  // The band has entered only when the level after the step is a real part
  // of the track's range, not a small rise off a near-zero intro (run 1, Wake
  // Me Up: the sub band doubled from 0.10 at +24 s, the band came in at +39).
  const p90 = [...sec].sort((x, y) => x - y)[Math.floor(sec.length * 0.9)] || 0;
  // "first": the biggest step in the first 90 s (an intro, then the band) —
  // not the first crossing of a threshold, which a verse swell reaches too.
  // "largest": the biggest step after the first 20 s (a drop).
  const from = mode === 'largest' ? 20 : 3;
  const to = mode === 'largest' ? sec.length : Math.min(sec.length, 90);
  for (let i = from; i + 8 <= to; i++) {
    const before = sec.slice(Math.max(1, i - 8), i);
    const after = sec.slice(i, i + 8);
    const b = median(before), a = median(after);
    if (b == null || a == null) continue;
    const ratio = a / Math.max(b, 1e-4);
    if (a < 0.5 * p90) continue;
    if (ratio > best.ratio) best = { at: Math.ceil(s) + i, ratio };
  }
  return best;
}

// ── sources ────────────────────────────────────────────────────────────────
// windows: [{t0, t1, swaps, bpm, hear: [n, heard]}] in seconds on the TRACE clock.
function replaySource(trace, tag, tr) {
  const rows = readJsonl(path.join('tools/results', `${trace}.show.w0.25${tag}.jsonl`));
  const T = (t) => (t - tr.t0) / 1000;
  const swaps = rows.filter((r) => r.e === 'swap').map((r) => T(r.t));
  const st = rows.filter((r) => r.e === 'st').map((r) => ({ t: T(r.t), bpm: r.bpm, clk: r.clk }));
  const hear = rows.filter((r) => r.e === 'hear').map((r) => ({ t: T(r.t), o: r.o }));
  const W = 2;
  const windows = [];
  for (let w = 0; w + W <= tr.durS; w += W) {
    const bs = st.filter((x) => x.t >= w && x.t < w + W && x.bpm > 0 && x.clk !== 'searching').map((x) => x.bpm);
    const h = hear.filter((x) => x.t >= w && x.t < w + W);
    windows.push({ t0: w, t1: w + W, swaps: swaps.filter((x) => x >= w && x < w + W).length,
      bpm: bs.length ? median(bs) : 0, hear: [h.length, h.filter((x) => x.o).length] });
  }
  return { name: `${trace}${tag}`, flags: tag, windows,
    swapsIn: (a, b) => swaps.filter((x) => x >= a && x < b).length,
    firstSwapAfter: (at, to) => { const s = swaps.find((x) => x >= at && x < to); return s == null ? 'never' : (s - at).toFixed(2); } };
}

async function fetchSession(id) {
  const { Client } = require('pg');
  const c = new Client({ connectionString: process.env.SUPABASE_DB_URL, ssl: { rejectUnauthorized: false } });
  await c.connect();
  const r = await c.query(
    'select session_id, app_build, extract(epoch from started_at) * 1000 as st_ms, events from app_sessions where session_id::text like $1 order by started_at desc limit 1',
    [id + '%']);
  await c.end();
  if (!r.rows.length) throw new Error(`session ${id} not found`);
  return r.rows[0];
}

function sessionSource(row, tr) {
  const ev = row.events || [];
  const cfg = ev.find((e) => e.e === 'remote_cfg') || {};
  const flags = FLAG_KEYS.filter((k) => cfg[k] != null).map((k) => `${k}=${cfg[k]}`).join(' ');
  const off = (Number(row.st_ms) - tr.t0) / 1000; // session t = 0 on the trace clock
  const sw = (w) => Object.values(w.swaps || {}).reduce((a, b) => a + b, 0);
  const windows = ev.filter((e) => e.e === 'beat_sample').map((w) => {
    let n = 0, h = 0;
    for (const v of Object.values(w.hear || {})) { n += v[0]; h += v[1]; }
    return { t0: off + (w.t - 10000) / 1000, t1: off + w.t / 1000, swaps: sw(w), bpm: w.avg_bpm || 0, hear: [n, h] };
  });
  return { name: `${row.session_id.slice(0, 8)} +${row.app_build}`, flags, windows,
    swapsIn: (a, b) => windows.filter((w) => w.t0 >= a && w.t1 <= b).reduce((s, w) => s + w.swaps, 0),
    firstSwapAfter: (at, to) => {
      const w = windows.find((x) => x.t0 >= at && x.t1 <= to && x.bpm > 0 && x.swaps / (x.bpm / 6) >= 0.8);
      return w ? `<=${(w.t1 - at).toFixed(0)}` : 'never';
    } };
}

// ── scoring ────────────────────────────────────────────────────────────────
function metrics(src, from, to) {
  const inW = src.windows.filter((w) => w.t0 >= from && w.t1 <= to && w.bpm > 0);
  const beatsIn = (w) => (w.bpm * (w.t1 - w.t0)) / 60;
  const spbW = inW.map((w) => w.swaps / beatsIn(w));
  const beats = inW.reduce((a, w) => a + beatsIn(w), 0);
  let n = 0, heard = 0;
  for (const w of inW) { n += w.hear[0]; heard += w.hear[1]; }
  const share = (c) => (spbW.length ? spbW.filter((x) => classify(x) === c).length / spbW.length : null);
  return { spb: beats ? inW.reduce((a, w) => a + w.swaps, 0) / beats : null,
    beat: share('beat'), second: share('second'), calm: share('calm'),
    noOnset: n ? (n - heard) / n : null, tempo: median(inW.map((w) => w.bpm)) };
}

function verdict(expect, m) {
  if (!expect || expect === 'report' || !m) return '';
  if (m.spb == null && expect !== 'on_hits') return 'n/a';
  const spb = m.spb ?? 0;
  switch (expect) {
    case 'every_beat': return spb >= 0.85 ? 'PASS' : 'FAIL';
    case 'every_2nd': return spb >= 0.35 && spb < 0.8 ? 'PASS' : 'FAIL';
    case 'beat_or_2nd': return spb >= 0.35 ? 'PASS' : 'FAIL';
    case 'calm': return spb < 0.35 ? 'PASS' : 'FAIL';
    case 'none': return spb < 0.1 ? 'PASS' : 'FAIL';
    case 'on_hits': return m.noOnset == null ? 'n/a' : m.noOnset <= 0.1 ? 'PASS' : 'FAIL';
    default: return '?';
  }
}

// [label, from, to, expect, drumsAt]
function parts(t) {
  if (t.silence) return [['', t.start + 1.5, t.end, t.lab.expect, null]];
  const b = t.end - TRIM_S;
  if (t.drumsS != null && t.lab.expect_before) {
    const introFrom = t.start + (t.startReal ? 3 : TRIM_S);
    return [['before', introFrom, Math.max(introFrom, t.drumsS - 1), t.lab.expect_before, null],
      ['after', t.drumsS + 1, b, t.lab.expect, t.drumsS]];
  }
  return [['', t.start + TRIM_S, b, t.lab.expect, t.drumsS ?? null]];
}

function printFit(fitted, name) {
  console.log(`\ncuts (${name}):`);
  for (const t of fitted.tracks) {
    const d = t.drumsS != null
      ? `  drums at ${t.drumsS.toFixed(0)} s (+${(t.drumsS - t.start).toFixed(0)} s, x${f(t.drumsRatio, 1)})` : '';
    console.log(`  #${t.lab.i} ${(t.lab.title || t.lab.type).padEnd(34)} ${t.start.toFixed(1).padStart(7)} - ${t.end.toFixed(1).padStart(7)} s${d}` +
      (t.why.length ? `  UNCERTAIN: ${t.why.join('; ')}` : ''));
  }
  for (const x of fitted.flags) console.log(`  NOTE: ${x}`);
}

function report(srcs, fitted) {
  for (const s of srcs) console.log(`run ${s.name}: flags ${s.flags || '-'}`);
  for (const t of fitted.tracks) {
    const hint = t.lab.bpm_hint ? `  ~${t.lab.bpm_hint} BPM (hint)` : '';
    for (const [part, a, b, expect, drumsAt] of parts(t)) {
      console.log(`\n#${t.lab.i}${part ? ` (${part} drums)` : ''} ${t.lab.type}  "${t.lab.title || ''}"${hint}  expect ${expect}` +
        `  [${a.toFixed(0)}-${b.toFixed(0)} s]${t.why.length ? '  UNCERTAIN' : ''}`);
      if (b - a < 2) { console.log('  (too short to score)'); continue; }
      if (t.silence) {
        for (const s of srcs) {
          const n = s.swapsIn(a, b);
          console.log(`  ${s.name.padEnd(27)} swaps in the silence from 1.5 s: ${n}  ${n === 0 ? 'PASS' : 'FAIL'}`);
        }
        continue;
      }
      console.log('  run                         swaps/beat  beat/2nd/calm     tempo  no-onset  first after drums  verdict');
      for (const s of srcs) {
        const m = metrics(s, a, b);
        const fa = drumsAt != null ? s.firstSwapAfter(drumsAt, b) : '-';
        console.log(`  ${s.name.padEnd(27)} ${f(m.spb).padStart(10)}  ${`${pct(m.beat)}/${pct(m.second)}/${pct(m.calm)}`.padEnd(16)}  ` +
          `${f(m.tempo, 0).padStart(5)}  ${pct(m.noOnset).padStart(8)}  ${String(fa).padStart(17)}  ${verdict(expect, m)}`);
      }
    }
  }
}

async function main() {
  const mode = process.argv[2];
  const labels = JSON.parse(fs.readFileSync(arg('--labels') || 'tools/test_day_labels.json', 'utf8'));
  if (mode === 'fit' || mode === 'replay') {
    const trace = process.argv[3];
    const tr = loadTrace(trace);
    const fitted = fit(tr, labels);
    printFit(fitted, trace);
    if (mode === 'replay') {
      const tags = (arg('--tags') || '.off').split(',');
      report(tags.map((t) => replaySource(trace, t, tr)), fitted);
    }
  } else if (mode === 'sessions') {
    const ids = (process.argv[3] || '').split(',').filter(Boolean);
    const traces = (arg('--traces') || '').split(',').filter(Boolean);
    if (!ids.length || ids.length !== traces.length) {
      throw new Error('usage: test_day.js sessions <id>[,<id>...] --traces <trace>[,...] (one trace per session)');
    }
    if (!process.env.SUPABASE_DB_URL) throw new Error('SUPABASE_DB_URL is not set');
    // Each run has its own cuts (a track may be cut short in one run only),
    // but the drums enter at the same point of the same file: every run takes
    // the offset from the run where that step was the strongest.
    const trs = traces.map(loadTrace);
    const fits = trs.map((tr) => fit(tr, labels));
    const bestOff = {};
    for (const ft of fits) {
      for (const t of ft.tracks) {
        if (t.drumsS == null) continue;
        const cur = bestOff[t.lab.i];
        if (!cur || t.drumsRatio > cur.ratio) bestOff[t.lab.i] = { off: t.drumsS - t.start, ratio: t.drumsRatio };
      }
    }
    for (const ft of fits) {
      for (const t of ft.tracks) {
        const b = bestOff[t.lab.i];
        if (!b || t.drumsS == null) continue;
        const off = Math.min(b.off, t.end - t.start - 12);
        t.drumsS = t.start + off;
        t.drumsRatio = b.ratio;
        t.why = t.why.filter((w) => !w.startsWith('drum entry weak'));
        if (b.ratio < 2) t.why.push(`drum entry weak (x${f(b.ratio, 1)})`);
      }
    }
    for (let k = 0; k < ids.length; k++) {
      printFit(fits[k], traces[k]);
      report([sessionSource(await fetchSession(ids[k]), trs[k])], fits[k]);
    }
  } else {
    console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(0, 45).join('\n'));
  }
}

main().catch((e) => { console.error(e.message); process.exit(1); });
