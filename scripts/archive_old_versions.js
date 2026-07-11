// Archive Supabase rows for app_version < CUTOFF
// Phase 1 (default): EXPORT + ZIP only. Reports row counts.
// Phase 2: pass --delete to actually delete (after manual verify).

const KEY = process.env.SUPABASE_KEY;
if (!KEY) { console.error('SUPABASE_KEY env var missing'); process.exit(1); }
const BASE = 'https://opgnspbhyatctxbtwpkx.supabase.co/rest/v1';
const cutoffArg = process.argv.find(a => a.startsWith('--cutoff='));
const CUTOFF = cutoffArg ? cutoffArg.split('=')[1] : '1.1.6';
const STRICT_LESS_THAN = !process.argv.includes('--inclusive'); // default < cutoff; --inclusive => <= cutoff
const DO_DELETE = process.argv.includes('--delete');
const fs = await import('fs');
const path = await import('path');
const { execSync } = await import('child_process');

function semverLT(v, cutoff) {
  if (!v) return true;
  const a = v.split('.').map(Number);
  const b = cutoff.split('.').map(Number);
  for (let i=0;i<Math.max(a.length,b.length);i++) {
    const da = a[i]||0, db = b[i]||0;
    if (da < db) return true;
    if (da > db) return false;
  }
  return STRICT_LESS_THAN ? false : true;
}

const H = { apikey: KEY, Authorization: `Bearer ${KEY}` };
async function fetchAll(url) {
  const out = [];
  let from = 0; const page = 1000;
  while (true) {
    const r = await fetch(url + `&limit=${page}&offset=${from}`, { headers: H });
    if (!r.ok) throw new Error(`${r.status} ${await r.text()}`);
    const rows = await r.json();
    out.push(...rows);
    if (rows.length < page) break;
    from += page;
  }
  return out;
}
async function delIn(table, idCol, ids) {
  let total = 0;
  for (let i=0;i<ids.length;i+=200) {
    const chunk = ids.slice(i,i+200);
    const url = `${BASE}/${table}?${idCol}=in.(${chunk.map(x=>`"${x}"`).join(',')})`;
    const r = await fetch(url, { method:'DELETE', headers:{...H, Prefer:'return=representation'} });
    if (!r.ok) throw new Error(`DELETE ${table} failed: ${r.status} ${await r.text()}`);
    const deleted = await r.json();
    total += deleted.length;
  }
  return total;
}

const stamp = new Date().toISOString().slice(0,10);
const label = STRICT_LESS_THAN ? `pre_${CUTOFF}` : `upto_${CUTOFF}`;
const outDir = path.join('C:/Crowd/crowd/archive', `${label}_${stamp}`);
fs.mkdirSync(outDir, { recursive: true });

console.log(`Archiving rows with app_version ${STRICT_LESS_THAN?'<':'<='} ${CUTOFF}\n`);

console.log('Fetching app_sessions...');
const allSess = await fetchAll(`${BASE}/app_sessions?select=*`);
const oldSess = allSess.filter(s => semverLT(s.app_version, CUTOFF));
console.log(`  total: ${allSess.length}  to-archive: ${oldSess.length}`);
fs.writeFileSync(path.join(outDir, 'app_sessions.json'), JSON.stringify(oldSess, null, 2));
const oldSessIds = oldSess.map(s => s.session_id).filter(Boolean);

console.log('Fetching beta_dsp_log for old sessions...');
let dspRows = [];
for (let i=0;i<oldSessIds.length;i+=100) {
  const chunk = oldSessIds.slice(i,i+100);
  const url = `${BASE}/beta_dsp_log?session_id=in.(${chunk.map(x=>`"${x}"`).join(',')})&select=*`;
  const rs = await fetchAll(url);
  dspRows.push(...rs);
}
console.log(`  rows: ${dspRows.length}`);
fs.writeFileSync(path.join(outDir, 'beta_dsp_log.json'), JSON.stringify(dspRows, null, 2));

console.log('Fetching beta_beat_events for old sessions...');
let beatRows = [];
for (let i=0;i<oldSessIds.length;i+=100) {
  const chunk = oldSessIds.slice(i,i+100);
  const url = `${BASE}/beta_beat_events?session_id=in.(${chunk.map(x=>`"${x}"`).join(',')})&select=*`;
  const rs = await fetchAll(url);
  beatRows.push(...rs);
}
console.log(`  rows: ${beatRows.length}`);
fs.writeFileSync(path.join(outDir, 'beta_beat_events.json'), JSON.stringify(beatRows, null, 2));

console.log('Fetching crash_reports...');
const allCrash = await fetchAll(`${BASE}/crash_reports?select=*`);
const oldCrash = allCrash.filter(c => semverLT(c.app_version, CUTOFF));
console.log(`  total: ${allCrash.length}  to-archive: ${oldCrash.length}`);
fs.writeFileSync(path.join(outDir, 'crash_reports.json'), JSON.stringify(oldCrash, null, 2));

const manifest = {
  archived_at: new Date().toISOString(),
  cutoff: CUTOFF,
  rule: STRICT_LESS_THAN ? 'app_version < cutoff' : 'app_version <= cutoff',
  counts: {
    app_sessions: oldSess.length,
    beta_dsp_log: dspRows.length,
    beta_beat_events: beatRows.length,
    crash_reports: oldCrash.length
  },
  versions_archived: [...new Set(oldSess.map(s => s.app_version))].sort(),
  session_ids: oldSessIds
};
fs.writeFileSync(path.join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2));

console.log('\nZipping...');
const zipPath = path.join('C:/Crowd/crowd/archive', `crowd_archive_${label}_${stamp}.zip`);
try { fs.unlinkSync(zipPath); } catch {}
execSync(`tar -a -c -f "${zipPath}" -C "${path.dirname(outDir)}" "${path.basename(outDir)}"`, { stdio: 'inherit' });
const sizeMB = (fs.statSync(zipPath).size / (1024*1024)).toFixed(2);
console.log(`\nArchive: ${zipPath}  (${sizeMB} MB)`);
console.log(`Folder:  ${outDir}`);
console.log(`\nManifest summary:`);
console.log(JSON.stringify(manifest.counts, null, 2));
console.log(`Versions archived: ${manifest.versions_archived.join(', ')}`);

if (!DO_DELETE) {
  console.log('\n*** DRY RUN - nothing deleted. ***');
  console.log('Review the zip, then rerun with --delete to remove from Supabase.');
  process.exit(0);
}

console.log('\n>>> Proceeding with DELETE in 3 s... <<<');
await new Promise(r => setTimeout(r, 3000));

if (oldSessIds.length) {
  console.log('Deleting beta_dsp_log...');
  console.log('  deleted:', await delIn('beta_dsp_log', 'session_id', oldSessIds));
  console.log('Deleting beta_beat_events...');
  console.log('  deleted:', await delIn('beta_beat_events', 'session_id', oldSessIds));
  console.log('Deleting app_sessions...');
  console.log('  deleted:', await delIn('app_sessions', 'session_id', oldSessIds));
}
if (oldCrash.length) {
  console.log('Deleting crash_reports...');
  const ids = oldCrash.map(c => c.id);
  console.log('  deleted:', await delIn('crash_reports', 'id', ids));
}
console.log('\nDELETE complete. Archive retained at:', zipPath);
