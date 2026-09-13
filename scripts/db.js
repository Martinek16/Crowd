// Direct Postgres access for the agent, via the restricted `crowd_agent` role.
//
//   node scripts/db.js verify        the three FlashLimiter checks
//   node scripts/db.js baseline      every query from docs/lighting/QUERIES.md
//   node scripts/db.js sql "select ..."   one ad-hoc statement
//
// The connection string comes from SUPABASE_DB_URL and is never printed,
// logged or written to a file. Only the host and the role name are echoed, so a
// failure can be diagnosed without the secret leaving the environment.
//
// Requires the `pg` package: npm install pg
const { Client } = require('pg');

const CONN = process.env.SUPABASE_DB_URL;

if (!CONN) {
  console.error('SUPABASE_DB_URL is not set in this process.');
  console.error('');
  console.error('On Windows, a variable set with `set` or in another terminal');
  console.error('does not reach an already-running process. Use:');
  console.error('  setx SUPABASE_DB_URL "postgresql://..."');
  console.error('which writes it to the user registry, then re-run.');
  process.exit(2);
}

function describe(url) {
  // Host and user only. Never the password.
  try {
    const u = new global.URL(url);
    return `${u.username}@${u.hostname}:${u.port || 5432}${u.pathname}`;
  } catch (e) {
    return '(unparseable connection string)';
  }
}

const VERIFY = [
  [
    'a) fl_* columns exist',
    `select column_name, data_type
       from information_schema.columns
      where table_schema = 'public'
        and table_name = 'dsp_version_config'
        and column_name like 'fl\\_%'
      order by column_name`,
  ],
  [
    'b) fl_* values on every version',
    `select app_version, fl_enabled, fl_max_per_s, fl_delta_l
       from public.dsp_version_config
      order by app_version`,
  ],
  [
    'c) rows visible at all (bypassrls sanity)',
    `select count(*) as dsp_rows from public.dsp_version_config`,
  ],
];

async function run(client, label, sql) {
  process.stdout.write(`\n### ${label}\n`);
  try {
    const r = await client.query(sql);
    if (r.rows.length === 0) {
      console.log('(0 rows)  <- if this is unexpected, check bypassrls first');
      return;
    }
    console.table(r.rows);
  } catch (e) {
    console.error(`FAILED: ${e.message}`);
  }
}

(async () => {
  const mode = process.argv[2] || 'verify';
  console.log(`connecting as ${describe(CONN)}`);

  const client = new Client({
    connectionString: CONN,
    ssl: { rejectUnauthorized: false },
  });
  await client.connect();
  console.log('connected');

  if (mode === 'verify') {
    for (const [label, sql] of VERIFY) {
      await run(client, label, sql);
    }
  } else if (mode === 'sql') {
    const sql = process.argv[3];
    if (!sql) {
      console.error('usage: node scripts/db.js sql "select ..."');
      process.exit(2);
    }
    await run(client, 'ad hoc', sql);
  } else {
    console.error(`unknown mode: ${mode}`);
    process.exit(2);
  }

  await client.end();
})().catch((e) => {
  console.error(`connection failed: ${e.message}`);
  process.exit(1);
});
