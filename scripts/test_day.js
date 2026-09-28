// Test-day report: one fixed playlist, tracks separated by >= 8 s of silence,
// scored per track against a labels file, several runs side by side.
//
//   node scripts/test_day.js sessions <id>[,<id>...] --labels <labels.json>
//   node scripts/test_day.js replay <trace> --tags .off,.a,.ah --labels <labels.json>
//
// `sessions`: live runs, read from app_sessions (SUPABASE_DB_URL, read-only
//   crowd_agent role — never printed). A session id may be a prefix.
// `replay`:   the SAME recording replayed offline with different flags —
//   tools/results/<trace>.show.w0.25<tag>.jsonl, produced by
//   `TAG=<tag> EXTRA=<flags> SIGNALS=<trace> flutter test tools/replay_show.dart`.
//   The feature trace is pulled with tools/run_field_trace.sh <trace>.
//   Resolution: per swap (replay) vs per 10 s window (sessions).
//
// Labels (JSON): {"tracks": [{"i": 1, "title": "...", "type": "pop_rock",
//   "expect": "every_beat", "drums_at_s": 12}, ...]}
//   type:   four_on_floor | pop_rock | intro_sparse | fast | builddrop |
//           halftime | breakdown | ballad | speech | silence
//   expect: every_beat (>= 0.85 swaps / tempo beat) | every_2nd (0.35-0.8) |
//           calm (< 0.35) | on_hits (<= 10 % swaps without an onset, no swap in
//           the silence gaps) | none (< 0.1)
//   drums_at_s (optional): seconds into the track where the drums enter.
//
// Per track: swaps per tempo beat, share of 10 s windows at every beat /
// every 2nd / calm, swaps without a heard onset, swaps in the silence gap
// after the track, time to the first swap after drums_at_s, flags active.
'use strict';
const fs = require('fs');
const path = require('path');

const GAP_MS = 8000;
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

function classify(spb) {
  if (spb >= 0.8) return 'beat';
  if (spb >= 0.35) return 'second';
  return 'calm';
}

// Tracks = intervals between gaps. `gaps` = [[start, end], ...] sorted.
function tracksFrom(gaps, t0, t1) {
  const out = [];
  let s = t0;
  for (const [a, b] of gaps) {
    if (a > s) out.push({ start: s, end: a, gapEnd: b });
    s = b;
  }
  if (t1 > s) out.push({ start: s, end: t1, gapEnd: t1 });
  return out;
}

// ── sessions (telemetry) ───────────────────────────────────────────────────
async function fetchSession(id) {
  const { Client } = require('pg');
  const c = new Client({ connectionString: process.env.SUPABASE_DB_URL, ssl: { rejectUnauthorized: false } });
  await c.connect();
  const r = await c.query(
    'select session_id, app_build, events from app_sessions where session_id::text like $1 order by started_at desc limit 1',
    [id + '%']);
  await c.end();
  if (!r.rows.length) throw new Error(`session ${id} not found`);
  return r.rows[0];
}

function scoreSession(row, labels) {
  const ev = row.events || [];
  const cfg = ev.find((e) => e.e === 'remote_cfg') || {};
  const flags = FLAG_KEYS.filter((k) => cfg[k] != null).map((k) => `${k}=${cfg[k]}`).join(' ');
  const win = ev.filter((e) => e.e === 'beat_sample');
  const t1 = Math.max(...ev.map((e) => e.t || 0));
  // Gaps from silence events; a room that never reads silent falls back to
  // the quietest windows.
  const gaps = [];
  let open = null;
  for (const e of ev) {
    if (e.e === 'silence_start') open = e.t;
    if (e.e === 'silence_end' && open != null) {
      if (e.t - open >= GAP_MS) gaps.push([open, e.t]);
      open = null;
    }
  }
  const want = labels ? labels.tracks.length - 1 : null;
  let gapNote = '';
  if (want != null && gaps.length !== want) {
    gapNote = ` (silence events gave ${gaps.length} gaps, labels want ${want} — using the quietest windows)`;
    gaps.length = 0;
    const q = win.map((w) => ({ t: w.t, r: w.raw_rms ?? 1 })).sort((a, b) => a.r - b.r);
    const picked = [];
    for (const w of q) {
      if (picked.length >= want) break;
      if (picked.every((p) => Math.abs(p - w.t) > 30000)) picked.push(w.t);
    }
    for (const t of picked.sort((a, b) => a - b)) gaps.push([t - 10000, t]);
  }
  const tracks = tracksFrom(gaps, 0, t1);
  return {
    name: `${row.session_id.slice(0, 8)} +${row.app_build}`,
    flags, gapNote,
    tracks: tracks.map((tr) => {
      const inT = win.filter((w) => w.t - 10000 >= tr.start && w.t <= tr.end && w.avg_bpm > 0 && w.swaps);
      const inGap = win.filter((w) => w.t - 10000 >= tr.end && w.t <= tr.gapEnd);
      const sw = (w) => Object.values(w.swaps || {}).reduce((a, b) => a + b, 0);
      const beats = inT.reduce((a, w) => a + w.avg_bpm / 6, 0);
      const spbW = inT.map((w) => sw(w) / (w.avg_bpm / 6));
      let n = 0, miss = 0;
      for (const w of inT) for (const v of Object.values(w.hear || {})) { n += v[0]; miss += v[0] - v[1]; }
      return {
        spb: beats ? inT.reduce((a, w) => a + sw(w), 0) / beats : null,
        beat: spbW.length ? spbW.filter((x) => classify(x) === 'beat').length / spbW.length : null,
        second: spbW.length ? spbW.filter((x) => classify(x) === 'second').length / spbW.length : null,
        calm: spbW.length ? spbW.filter((x) => classify(x) === 'calm').length / spbW.length : null,
        noOnset: n ? miss / n : null,
        gapSwaps: inGap.reduce((a, w) => a + sw(w), 0),
        start: tr.start,
        firstAfter: (atS) => {
          if (atS == null) return null;
          const at = tr.start + atS * 1000;
          const w = inT.find((x) => x.t - 10000 >= at && sw(x) / (x.avg_bpm / 6) >= 0.8);
          return w ? `<=${((w.t - at) / 1000).toFixed(0)}` : 'never';
        },
      };
    }),
  };
}

// ── replay ─────────────────────────────────────────────────────────────────
function readJsonl(p) {
  return fs.readFileSync(p, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
}

function replayGaps(trace, want) {
  const frames = readJsonl(path.join('tools/results', `${trace}.golden.jsonl`))
    .filter((r) => r.type === 'features');
  const t0 = frames[0].t;
  // The quietest stretches >= 8 s: a threshold on rms that yields the labels'
  // gap count, starting from the native silence floor.
  for (const thr of [0.002, 0.004, 0.008, 0.015, 0.03]) {
    const gaps = [];
    let s = null;
    for (const fr of frames) {
      const quiet = (fr.rms || 0) < thr;
      if (quiet && s == null) s = fr.t;
      if (!quiet && s != null) {
        if (fr.t - s >= GAP_MS) gaps.push([s - t0, fr.t - t0]);
        s = null;
      }
    }
    if (want == null || gaps.length === want) return { gaps, t0, t1: frames[frames.length - 1].t - t0, thr };
  }
  return { gaps: [], t0, t1: frames[frames.length - 1].t - t0, thr: null };
}

function scoreReplay(trace, tag, labels, g) {
  const rows = readJsonl(path.join('tools/results', `${trace}.show.w0.25${tag}.jsonl`));
  const swaps = rows.filter((r) => r.e === 'swap').map((r) => r.t - g.t0);
  const st = rows.filter((r) => r.e === 'st').map((r) => ({ t: r.t - g.t0, bpm: r.bpm, clk: r.clk }));
  const hear = rows.filter((r) => r.e === 'hear').map((r) => ({ t: r.t - g.t0, o: r.o }));
  const tracks = tracksFrom(g.gaps, 0, g.t1);
  return {
    name: `${trace}${tag}`, flags: tag, gapNote: g.thr == null ? ' (gap count does not match the labels)' : '',
    tracks: tracks.map((tr) => {
      const spbW = [];
      let sumSw = 0, sumBeats = 0;
      for (let w = tr.start; w + 10000 <= tr.end; w += 10000) {
        const bs = st.filter((s) => s.t >= w && s.t < w + 10000 && s.bpm > 0 && s.clk !== 'searching').map((s) => s.bpm);
        if (bs.length < 5) continue;
        const n = swaps.filter((s) => s >= w && s < w + 10000).length;
        const b = median(bs) / 6;
        spbW.push(n / b); sumSw += n; sumBeats += b;
      }
      const h = hear.filter((x) => x.t >= tr.start && x.t < tr.end);
      return {
        spb: sumBeats ? sumSw / sumBeats : null,
        beat: spbW.length ? spbW.filter((x) => classify(x) === 'beat').length / spbW.length : null,
        second: spbW.length ? spbW.filter((x) => classify(x) === 'second').length / spbW.length : null,
        calm: spbW.length ? spbW.filter((x) => classify(x) === 'calm').length / spbW.length : null,
        noOnset: h.length ? h.filter((x) => !x.o).length / h.length : null,
        gapSwaps: swaps.filter((s) => s >= tr.end + 1500 && s < tr.gapEnd).length,
        start: tr.start,
        firstAfter: (atS) => {
          if (atS == null) return null;
          const at = tr.start + atS * 1000;
          const s = swaps.find((x) => x >= at);
          return s == null ? 'never' : ((s - at) / 1000).toFixed(2);
        },
      };
    }),
  };
}

// ── report ─────────────────────────────────────────────────────────────────
function verdict(expect, t) {
  if (!expect || !t) return '';
  const spb = t.spb ?? 0;
  switch (expect) {
    case 'every_beat': return spb >= 0.85 ? 'PASS' : 'FAIL';
    case 'every_2nd': return spb >= 0.35 && spb < 0.8 ? 'PASS' : 'FAIL';
    case 'calm': return spb < 0.35 ? 'PASS' : 'FAIL';
    case 'none': return spb < 0.1 ? 'PASS' : 'FAIL';
    case 'on_hits': return (t.noOnset ?? 1) <= 0.1 && t.gapSwaps === 0 ? 'PASS' : 'FAIL';
    default: return '?';
  }
}

function report(runs, labels) {
  for (const r of runs) console.log(`run ${r.name}: flags ${r.flags || '-'}${r.gapNote}`);
  const n = Math.max(...runs.map((r) => r.tracks.length));
  if (labels && n !== labels.tracks.length) {
    console.log(`WARNING: ${n} tracks found, labels have ${labels.tracks.length}`);
  }
  for (let i = 0; i < n; i++) {
    const lab = labels ? labels.tracks[i] : null;
    console.log(`\n#${i + 1} ${lab ? `${lab.type}  "${lab.title || ''}"  expect ${lab.expect}` : ''}`);
    console.log('  run                         swaps/beat  beat/2nd/calm     no-onset  gap swaps  first after drums  verdict');
    for (const r of runs) {
      const t = r.tracks[i];
      if (!t) { console.log(`  ${r.name.padEnd(27)} -`); continue; }
      const fa = t.firstAfter(lab ? lab.drums_at_s : null);
      console.log(`  ${r.name.padEnd(27)} ${f(t.spb).padStart(10)}  ${`${pct(t.beat)}/${pct(t.second)}/${pct(t.calm)}`.padEnd(16)}  ` +
        `${pct(t.noOnset).padStart(8)}  ${String(t.gapSwaps).padStart(9)}  ${String(fa ?? '-').padStart(17)}  ${verdict(lab && lab.expect, t)}`);
    }
  }
}

async function main() {
  const mode = process.argv[2];
  const labelsPath = arg('--labels');
  const labels = labelsPath ? JSON.parse(fs.readFileSync(labelsPath, 'utf8')) : null;
  if (mode === 'sessions') {
    const ids = (process.argv[3] || '').split(',').filter(Boolean);
    if (!ids.length) throw new Error('usage: test_day.js sessions <id>[,<id>...] --labels <file>');
    if (!process.env.SUPABASE_DB_URL) throw new Error('SUPABASE_DB_URL is not set');
    const runs = [];
    for (const id of ids) runs.push(scoreSession(await fetchSession(id), labels));
    report(runs, labels);
  } else if (mode === 'replay') {
    const trace = process.argv[3];
    const tags = (arg('--tags') || '.off').split(',');
    const g = replayGaps(trace, labels ? labels.tracks.length - 1 : null);
    report(tags.map((t) => scoreReplay(trace, t, labels, g)), labels);
  } else {
    console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(0, 26).join('\n'));
  }
}

main().catch((e) => { console.error(e.message); process.exit(1); });
