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
//   Resolution: 2 s windows and exact swap times (replay) vs 10 s windows
//   (sessions — a part shorter than 10 s has no session score).
//
// Labels (JSON), see tools/test_day_labels.json:
//   {"tracks": [{"i": 1, "title": "...", "type": "pop_rock", "bpm_hint": 125,
//                "expect": "every_beat",
//                "drums_at_s": 12, "expect_before": "on_hits"}, ...]}
//   type:   four_on_floor | pop_rock | intro_sparse | fast | builddrop |
//           halftime | breakdown | ballad | speech | silence
//   expect: every_beat (>= 0.85 swaps / tempo beat) | every_2nd (0.35-0.8) |
//           beat_or_2nd (>= 0.35) | calm (< 0.35) | none (< 0.1) |
//           on_hits (<= 10 % swaps without an onset, no swap in the gap) |
//           report (no verdict)
//   drums_at_s + expect_before: a two-part track, split at drums_at_s (seconds
//           into the track); without drums_at_s the track is scored whole.
//   A `silence` track merges with the gap before it, so it is scored as that
//   gap: swaps from 1.5 s after the previous track ends.
//   bpm_hint is a hint, not ground truth: printed next to the published tempo.
//   start_s (optional, on EVERY track incl. the silence one): where each track
//           starts in the run, in seconds. When given, the tracks are cut
//           there instead of at detected silences — for a playlist that did
//           not leave clean gaps. A track ends where the next one starts.
'use strict';
const fs = require('fs');
const path = require('path');

const GAP_MS = 8000;
const GAP_GRACE_MS = 1500;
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

// Played tracks = intervals between gaps (a gap still open at the end of the
// session is closed there, so a trailing silence track is a gap too).
function tracksFrom(gaps, t0, t1) {
  const out = [];
  let s = t0;
  for (const [a, b] of gaps) {
    if (a > s) out.push({ start: s, end: a, gapEnd: b });
    s = b;
  }
  if (t1 - s > GAP_MS) out.push({ start: s, end: t1, gapEnd: t1 });
  return out;
}

function playedLabels(labels) {
  return labels ? labels.tracks.filter((t) => t.type !== 'silence') : null;
}

// ── metrics over [from, to) — the one definition both modes share ─────────
//   windows: [{t0, t1, swaps, bpm, hear: [n, heard]}]  (10 s, published tempo)
//   swapTimes (replay only): exact swap instants
function metrics(src, from, to, gapFrom, gapTo) {
  const inW = src.windows.filter((w) => w.t0 >= from && w.t1 <= to && w.bpm > 0);
  const beatsIn = (w) => (w.bpm * (w.t1 - w.t0)) / 60000;
  const spbW = inW.map((w) => w.swaps / beatsIn(w));
  const beats = inW.reduce((a, w) => a + beatsIn(w), 0);
  let n = 0, heard = 0;
  for (const w of inW) { n += w.hear[0]; heard += w.hear[1]; }
  const share = (c) => (spbW.length ? spbW.filter((x) => classify(x) === c).length / spbW.length : null);
  const gapSwaps = gapFrom == null ? null : src.swapsIn(gapFrom + GAP_GRACE_MS, gapTo);
  return {
    spb: beats ? inW.reduce((a, w) => a + w.swaps, 0) / beats : null,
    beat: share('beat'), second: share('second'), calm: share('calm'),
    noOnset: n ? (n - heard) / n : null,
    tempo: median(inW.map((w) => w.bpm)),
    gapSwaps,
    firstAfter: (atMs) => src.firstSwapAfter(atMs, to),
  };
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

function sessionSource(row, labels) {
  const ev = row.events || [];
  const cfg = ev.find((e) => e.e === 'remote_cfg') || {};
  const flags = FLAG_KEYS.filter((k) => cfg[k] != null).map((k) => `${k}=${cfg[k]}`).join(' ');
  const bs = ev.filter((e) => e.e === 'beat_sample');
  const t1 = Math.max(...ev.map((e) => e.t || 0));
  const sw = (w) => Object.values(w.swaps || {}).reduce((a, b) => a + b, 0);
  const windows = bs.map((w) => {
    let n = 0, h = 0;
    for (const v of Object.values(w.hear || {})) { n += v[0]; h += v[1]; }
    return { t0: w.t - 10000, t1: w.t, swaps: sw(w), bpm: w.avg_bpm || 0, hear: [n, h] };
  });
  const gaps = [];
  let open = null;
  for (const e of ev) {
    if (e.e === 'silence_start') open = e.t;
    if (e.e === 'silence_end' && open != null) {
      if (e.t - open >= GAP_MS) gaps.push([open, e.t]);
      open = null;
    }
  }
  if (open != null && t1 - open >= GAP_MS) gaps.push([open, t1]);
  const played = playedLabels(labels);
  let gapNote = '';
  if (played && tracksFrom(gaps, 0, t1).length !== played.length) {
    gapNote = ` (silence events gave ${tracksFrom(gaps, 0, t1).length} tracks, labels have ${played.length} — splitting at the quietest windows)`;
    const want = played.length - 1;
    const q = bs.map((w) => ({ t: w.t, r: w.raw_rms ?? 1 })).sort((a, b) => a.r - b.r);
    const picked = [];
    for (const w of q) {
      if (picked.length >= want) break;
      if (picked.every((p) => Math.abs(p - w.t) > 30000)) picked.push(w.t);
    }
    gaps.length = 0;
    for (const t of picked.sort((a, b) => a - b)) gaps.push([t - 10000, t]);
  }
  return {
    name: `${row.session_id.slice(0, 8)} +${row.app_build}`,
    flags, gapNote, windows, t1, gaps,
    // Window resolution: swaps in windows fully inside the range.
    swapsIn: (a, b) => windows.filter((w) => w.t0 >= a && w.t1 <= b).reduce((s, w) => s + w.swaps, 0),
    firstSwapAfter: (at, to) => {
      const w = windows.find((x) => x.t0 >= at && x.t1 <= to && x.bpm > 0 && x.swaps / (x.bpm / 6) >= 0.8);
      return w ? `<=${((w.t1 - at) / 1000).toFixed(0)}` : 'never';
    },
  };
}

// ── replay ─────────────────────────────────────────────────────────────────
function readJsonl(p) {
  return fs.readFileSync(p, 'utf8').split('\n').filter(Boolean).map((l) => JSON.parse(l));
}

function replayGaps(trace, wantTracks) {
  const frames = readJsonl(path.join('tools/results', `${trace}.golden.jsonl`))
    .filter((r) => r.type === 'features');
  const t0 = frames[0].t;
  const t1 = frames[frames.length - 1].t - t0;
  // The rms threshold that splits the recording into the labelled number of
  // tracks, starting from the native silence floor.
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
    if (s != null && frames[frames.length - 1].t - s >= GAP_MS) gaps.push([s - t0, t1]);
    if (wantTracks == null || tracksFrom(gaps, 0, t1).length === wantTracks) return { gaps, t0, t1, thr };
  }
  return { gaps: [], t0, t1, thr: null };
}

function replaySource(trace, tag, g) {
  const rows = readJsonl(path.join('tools/results', `${trace}.show.w0.25${tag}.jsonl`));
  const swaps = rows.filter((r) => r.e === 'swap').map((r) => r.t - g.t0);
  const st = rows.filter((r) => r.e === 'st').map((r) => ({ t: r.t - g.t0, bpm: r.bpm, clk: r.clk }));
  const hear = rows.filter((r) => r.e === 'hear').map((r) => ({ t: r.t - g.t0, o: r.o }));
  // 2 s windows: a two-part track's intro may be shorter than 10 s.
  const W = 2000;
  const windows = [];
  for (let w = 0; w + W <= g.t1; w += W) {
    const bs = st.filter((s) => s.t >= w && s.t < w + W && s.bpm > 0 && s.clk !== 'searching').map((s) => s.bpm);
    const h = hear.filter((x) => x.t >= w && x.t < w + W);
    windows.push({
      t0: w, t1: w + W,
      swaps: swaps.filter((s) => s >= w && s < w + W).length,
      bpm: bs.length ? median(bs) : 0,
      hear: [h.length, h.filter((x) => x.o).length],
    });
  }
  return {
    name: `${trace}${tag}`, flags: tag,
    gapNote: g.thr == null ? ' (could not split into the labelled number of tracks)' : '',
    windows, t1: g.t1, gaps: g.gaps,
    swapsIn: (a, b) => swaps.filter((s) => s >= a && s < b).length,
    firstSwapAfter: (at, to) => {
      const s = swaps.find((x) => x >= at && x < to);
      return s == null ? 'never' : ((s - at) / 1000).toFixed(2);
    },
  };
}

// ── report ─────────────────────────────────────────────────────────────────
function verdict(expect, m, gapCheck) {
  if (!expect || expect === 'report' || !m) return '';
  if (m.spb == null && expect !== 'on_hits') return 'n/a';
  const spb = m.spb ?? 0;
  switch (expect) {
    case 'every_beat': return spb >= 0.85 ? 'PASS' : 'FAIL';
    case 'every_2nd': return spb >= 0.35 && spb < 0.8 ? 'PASS' : 'FAIL';
    case 'beat_or_2nd': return spb >= 0.35 ? 'PASS' : 'FAIL';
    case 'calm': return spb < 0.35 ? 'PASS' : 'FAIL';
    case 'none': return spb < 0.1 ? 'PASS' : 'FAIL';
    case 'on_hits': return (m.noOnset ?? 1) <= 0.1 && (!gapCheck || m.gapSwaps === 0) ? 'PASS' : 'FAIL';
    default: return '?';
  }
}

// Manual cut points (labels start_s): track k runs to the next start; a
// silence track is the gap of the track before it.
function manualTracks(labels, t1) {
  const all = labels.tracks;
  const out = [];
  all.forEach((t, k) => {
    if (t.type === 'silence') return;
    const next = k + 1 < all.length ? all[k + 1].start_s * 1000 : t1;
    const nextIsSilence = k + 1 < all.length && all[k + 1].type === 'silence';
    const after = k + 2 < all.length ? all[k + 2].start_s * 1000 : t1;
    out.push({ start: t.start_s * 1000, end: next, gapEnd: nextIsSilence ? after : next });
  });
  return out;
}

// Segments per run: each played track, split at drums_at_s when it has two
// parts; the gap after it belongs to its last segment.
function segments(src, labels) {
  const manual = labels && labels.tracks.every((t) => typeof t.start_s === 'number');
  const tracks = manual ? manualTracks(labels, src.t1) : tracksFrom(src.gaps, 0, src.t1);
  const played = playedLabels(labels) || tracks.map((_, i) => ({ i: i + 1 }));
  const out = [];
  tracks.forEach((tr, k) => {
    const lab = played[k] || { i: k + 1 };
    const split = lab.drums_at_s != null && lab.expect_before
      ? Math.min(tr.end, tr.start + lab.drums_at_s * 1000) : null;
    if (split != null) {
      out.push({ lab, part: 'before', expect: lab.expect_before, m: metrics(src, tr.start, split, null, null) });
      out.push({ lab, part: 'after', expect: lab.expect, drumsAt: split, m: metrics(src, split, tr.end, tr.end, tr.gapEnd) });
    } else {
      out.push({ lab, part: '', expect: lab.expect, drumsAt: lab.drums_at_s != null ? tr.start + lab.drums_at_s * 1000 : null,
        m: metrics(src, tr.start, tr.end, tr.end, tr.gapEnd) });
    }
  });
  return out;
}

function report(runs, labels) {
  const manual = labels && labels.tracks.every((t) => typeof t.start_s === 'number');
  for (const r of runs) {
    console.log(`run ${r.name}: flags ${r.flags || '-'}${manual ? ' (tracks cut at start_s)' : r.gapNote}`);
  }
  const segs = runs.map((r) => segments(r, labels));
  const n = Math.max(...segs.map((s) => s.length));
  for (let i = 0; i < n; i++) {
    const s0 = segs.find((s) => s[i])[i];
    const lab = s0.lab;
    const hint = lab.bpm_hint ? `  ~${lab.bpm_hint} BPM (hint)` : '';
    console.log(`\n#${lab.i}${s0.part ? ` (${s0.part} ${lab.drums_at_s} s)` : ''} ${lab.type || ''}  "${lab.title || ''}"${hint}  expect ${s0.expect || '-'}`);
    console.log('  run                         swaps/beat  beat/2nd/calm     tempo  no-onset  gap swaps  first after drums  verdict');
    segs.forEach((ss, k) => {
      const s = ss[i];
      if (!s) { console.log(`  ${runs[k].name.padEnd(27)} -`); return; }
      const m = s.m;
      const fa = s.drumsAt != null ? m.firstAfter(s.drumsAt) : '-';
      console.log(`  ${runs[k].name.padEnd(27)} ${f(m.spb).padStart(10)}  ${`${pct(m.beat)}/${pct(m.second)}/${pct(m.calm)}`.padEnd(16)}  ` +
        `${f(m.tempo, 0).padStart(5)}  ${pct(m.noOnset).padStart(8)}  ${String(m.gapSwaps ?? '-').padStart(9)}  ` +
        `${String(fa).padStart(17)}  ${verdict(s.expect, m, s.part !== 'before')}`);
    });
  }
  // Labelled silence tracks: the gap they merged into.
  const sil = labels ? labels.tracks.filter((t) => t.type === 'silence') : [];
  for (const lab of sil) {
    console.log(`\n#${lab.i} silence  "${lab.title || ''}"  expect ${lab.expect} — scored as the gap after the previous track`);
    segs.forEach((ss, k) => {
      const last = ss[ss.length - 1];
      const g = last ? last.m.gapSwaps : null;
      console.log(`  ${runs[k].name.padEnd(27)} swaps in the gap from 1.5 s: ${g ?? '-'}  ${g === 0 ? 'PASS' : g == null ? '' : 'FAIL'}`);
    });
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
    for (const id of ids) runs.push(sessionSource(await fetchSession(id), labels));
    report(runs, labels);
  } else if (mode === 'replay') {
    const trace = process.argv[3];
    const tags = (arg('--tags') || '.off').split(',');
    const played = playedLabels(labels);
    const g = replayGaps(trace, played ? played.length : null);
    report(tags.map((t) => replaySource(trace, t, g)), labels);
  } else {
    console.log(fs.readFileSync(__filename, 'utf8').split('\n').slice(0, 30).join('\n'));
  }
}

main().catch((e) => { console.error(e.message); process.exit(1); });
