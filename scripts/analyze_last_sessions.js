// READ-ONLY analysis of the last N beta sessions for a given app_version.
// Usage:  set SUPABASE_KEY, then:
//   node scripts/analyze_last_sessions.js [version] [count]
//   e.g.  node scripts/analyze_last_sessions.js 1.2.1 2
// Does NOT write/delete anything. Fetches app_sessions + beta_dsp_log +
// beta_beat_events and prints a per-session report focused on beat-spacing
// evenness, swap rate, freeze, and BeatClock state distribution.

const KEY = process.env.SUPABASE_KEY;
if (!KEY) { console.error('SUPABASE_KEY env var missing'); process.exit(1); }
const BASE = 'https://opgnspbhyatctxbtwpkx.supabase.co/rest/v1';
const VERSION = process.argv[2] || '1.2.1';
const COUNT = parseInt(process.argv[3] || '2', 10);
const H = { apikey: KEY, Authorization: `Bearer ${KEY}` };

async function get(url) {
  const r = await fetch(url, { headers: H });
  if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
  return r.json();
}

// ── helpers ────────────────────────────────────────────────────────────────
const num = (x) => (typeof x === 'number' && isFinite(x) ? x : null);
function stats(arr) {
  const a = arr.filter((x) => num(x) !== null);
  if (!a.length) return { n: 0, mean: null, min: null, max: null };
  const mean = a.reduce((s, x) => s + x, 0) / a.length;
  return { n: a.length, mean, min: Math.min(...a), max: Math.max(...a) };
}
function pct(v) { return v == null ? '  -  ' : (v * 100).toFixed(1).padStart(5) + '%'; }
function f(v, d = 1) { return v == null ? '-' : v.toFixed(d); }
function tsKey(row) {
  return row.created_at || row.started_at || row.inserted_at || row.ts || row.start_ts || null;
}

// Coefficient of variation of inter-beat intervals = the core "evenness" metric.
// Low CV (<~0.12) = metronomic/even. High CV = irregular. We also flag abrupt
// jumps: ratio of consecutive intervals outside [0.6, 1.7] that are NOT a clean
// 2x/0.5x octave change (those are legitimate stride/tempo-octave switches).
function evenness(t_s, clk) {
  const t = (t_s || []).map(Number).filter((x) => isFinite(x));
  if (t.length < 4) return null;
  const iv = [];
  for (let i = 1; i < t.length; i++) {
    const d = t[i] - t[i - 1];
    if (d > 0.05 && d < 5) iv.push(d);
  }
  if (iv.length < 3) return null;
  const m = iv.reduce((s, x) => s + x, 0) / iv.length;
  const sd = Math.sqrt(iv.reduce((s, x) => s + (x - m) ** 2, 0) / iv.length);
  const cv = sd / m;
  // Abrupt irregular transitions (exclude clean octave changes).
  let abrupt = 0;
  for (let i = 1; i < iv.length; i++) {
    const r = iv[i] / iv[i - 1];
    const octave = (r > 1.8 && r < 2.2) || (r > 0.45 && r < 0.55);
    if (!octave && (r > 1.7 || r < 0.6)) abrupt++;
  }
  // Locked-only CV: intervals where both endpoints were clk 'L'.
  let lockedCv = null;
  if (clk && clk.length === t.length) {
    const liv = [];
    for (let i = 1; i < t.length; i++) {
      const d = t[i] - t[i - 1];
      if (d > 0.05 && d < 5 && clk[i] === 'L' && clk[i - 1] === 'L') liv.push(d);
    }
    if (liv.length >= 3) {
      const lm = liv.reduce((s, x) => s + x, 0) / liv.length;
      const lsd = Math.sqrt(liv.reduce((s, x) => s + (x - lm) ** 2, 0) / liv.length);
      lockedCv = lsd / lm;
    }
  }
  return { beats: t.length, ivMean: m, cv, lockedCv, abrupt, abruptPct: abrupt / iv.length };
}

function avgArr(arr) { return stats((arr || []).map(Number)).mean; }
function sumArr(arr) { return (arr || []).map(Number).filter((x) => isFinite(x)).reduce((s, x) => s + x, 0); }

(async () => {
  console.log(`\n=== Analyzing last ${COUNT} sessions for v${VERSION} ===\n`);
  const sess = await get(`${BASE}/app_sessions?app_version=eq.${VERSION}&select=*`);
  if (!sess.length) { console.log('No sessions found for that version.'); return; }
  sess.sort((a, b) => String(tsKey(b)).localeCompare(String(tsKey(a))));
  const pick = sess.slice(0, COUNT);

  for (const s of pick) {
    const sid = s.session_id;
    console.log('─'.repeat(72));
    console.log(`session ${sid}`);
    console.log(`  when=${tsKey(s)}  role=${s.role ?? '-'}  dur=${s.duration_s ?? s.duration ?? '?'}s  device=${s.device_model ?? s.model ?? '-'}`);

    const dsp = (await get(`${BASE}/beta_dsp_log?session_id=eq.${sid}&select=*`))[0];
    const be = (await get(`${BASE}/beta_beat_events?session_id=eq.${sid}&select=*`))[0];

    if (dsp) {
      const dur = (dsp.t_s && dsp.t_s.length) ? Number(dsp.t_s[dsp.t_s.length - 1]) : null;
      const swaps = sumArr(dsp.swap_count);
      const fe = sumArr(dsp.freeze_escapes);
      const kr = sumArr(dsp.kick_refractories);
      console.log('  ── beta_dsp_log ──');
      console.log(`  bpm        mean=${f(avgArr(dsp.bpm))}  bpm_conf mean=${f(avgArr(dsp.bpm_conf), 2)}`);
      console.log(`  state      locked=${pct(avgArr(dsp.locked_pct))} drift=${pct(avgArr(dsp.drifting_pct))} search=${pct(avgArr(dsp.searching_pct))}`);
      console.log(`  section    steady=${pct(avgArr(dsp.steady_pct))} build=${pct(avgArr(dsp.buildup_pct))} drop=${pct(avgArr(dsp.drop_pct))} break=${pct(avgArr(dsp.break_pct))}`);
      const frz = stats((dsp.freeze_pct || []).map(Number));
      console.log(`  freeze_pct mean=${pct(frz.mean)} max=${pct(frz.max)}   freeze_escapes=${fe}  kick_refr=${kr}`);
      const swapRate = (dur && dur > 0) ? (swaps / dur) * 60 : null;
      console.log(`  swaps      total=${swaps}  rate=${f(swapRate)}/min   silent=${pct(avgArr(dsp.silent_pct))}`);
    } else {
      console.log('  (no beta_dsp_log row)');
    }

    if (dsp && dsp.freeze_escapes) {
      // Per-window correlation: where do freeze-escapes cluster?
      const fes = (dsp.freeze_escapes || []).map(Number);
      const brk = (dsp.break_pct || []).map(Number);
      const lock = (dsp.locked_pct || []).map(Number);
      const srch = (dsp.searching_pct || []).map(Number);
      const sil = (dsp.silent_pct || []).map(Number);
      let feInBreak = 0, feInLocked = 0, feTotal = 0, winWithFe = 0;
      for (let i = 0; i < fes.length; i++) {
        const c = fes[i] || 0;
        if (c > 0) { winWithFe++; feTotal += c; }
        if (c > 0 && (brk[i] || 0) > 0.5) feInBreak += c;
        if (c > 0 && (lock[i] || 0) > 0.5) feInLocked += c;
      }
      console.log('  ── freeze-escape correlation ──');
      console.log(`  windows with FE=${winWithFe}/${fes.length}  feTotal=${feTotal}`);
      console.log(`  FE while break>50%=${feInBreak} (${f(feTotal ? feInBreak / feTotal * 100 : 0)}%)  FE while locked>50%=${feInLocked} (${f(feTotal ? feInLocked / feTotal * 100 : 0)}%)`);
    }

    if (be) {
      const ev = evenness(be.t_s, be.clk);
      console.log('  ── beat spacing (beta_beat_events) ──');
      if (ev) {
        console.log(`  beats=${ev.beats}  meanInterval=${f(ev.ivMean, 3)}s  CV=${f(ev.cv, 3)}  lockedCV=${ev.lockedCv == null ? '-' : f(ev.lockedCv, 3)}`);
        console.log(`  abrupt-irregular transitions=${ev.abrupt} (${f(ev.abruptPct * 100, 1)}% of intervals)`);
        const verdict = (ev.lockedCv != null ? ev.lockedCv : ev.cv) < 0.12 ? 'EVEN (metronomic)'
          : (ev.lockedCv != null ? ev.lockedCv : ev.cv) < 0.22 ? 'mostly even'
          : 'IRREGULAR — investigate';
        console.log(`  verdict=${verdict}`);
      } else {
        console.log('  (too few beats to assess)');
      }
    } else {
      console.log('  (no beta_beat_events row)');
    }
    console.log('');
  }
  console.log('─'.repeat(72));
  console.log('CV guide: <0.12 even · 0.12-0.22 mostly even · >0.22 irregular');
  console.log('(lockedCV isolates clk=L windows — the only state where evenness is expected)\n');
})();
