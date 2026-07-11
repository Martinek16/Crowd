// Delete from Supabase using session_ids/ids in the archive manifest.
const KEY = process.env.SUPABASE_KEY;
if (!KEY) { console.error('SUPABASE_KEY missing'); process.exit(1); }
const BASE = 'https://opgnspbhyatctxbtwpkx.supabase.co/rest/v1';
const fs = await import('fs');
const path = await import('path');
const manifestPath = 'C:/Crowd/crowd/archive/pre_1.0.3_2026-05-25/manifest.json';
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
const oldSessIds = manifest.session_ids;
const crash = JSON.parse(fs.readFileSync('C:/Crowd/crowd/archive/pre_1.0.3_2026-05-25/crash_reports.json','utf8'));
const oldCrashIds = crash.map(c => c.id);
console.log(`Will delete: ${oldSessIds.length} sessions + child rows, ${oldCrashIds.length} crash_reports`);

const H = { apikey: KEY, Authorization: `Bearer ${KEY}` };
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

if (oldSessIds.length) {
  console.log('Deleting beta_dsp_log...');
  console.log('  deleted:', await delIn('beta_dsp_log', 'session_id', oldSessIds));
  console.log('Deleting beta_beat_events...');
  console.log('  deleted:', await delIn('beta_beat_events', 'session_id', oldSessIds));
  console.log('Deleting app_sessions...');
  console.log('  deleted:', await delIn('app_sessions', 'session_id', oldSessIds));
}
if (oldCrashIds.length) {
  console.log('Deleting crash_reports...');
  console.log('  deleted:', await delIn('crash_reports', 'id', oldCrashIds));
}
console.log('\nDELETE complete.');

// Verify remaining counts
async function count(table) {
  const r = await fetch(`${BASE}/${table}?select=count`, { headers: { ...H, Prefer:'count=exact' } });
  return r.headers.get('content-range');
}
console.log('\nRemaining row counts:');
for (const t of ['app_sessions','beta_dsp_log','beta_beat_events','crash_reports']) {
  console.log(`  ${t}: ${await count(t)}`);
}
