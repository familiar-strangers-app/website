// Weekly usage check: database size, photo storage and monthly sign-ins against what the
// Supabase Pro plan includes, plus the app's slowest queries. Fails (and GitHub emails Tim)
// once anything passes half of what Pro includes, or a query averages over a second.
// Data sent out and processor use aren't visible from here: check Supabase's Usage page monthly.
import { appendFileSync } from 'node:fs';
const SITE = process.env.SITE || 'https://familiarstrangers.org';
const cfg = await (await fetch(SITE + '/config.js', { cache: 'no-store' })).text();
const url = (cfg.match(/SUPABASE_URL:\s*'([^']+)'/) || [])[1], key = (cfg.match(/SUPABASE_ANON_KEY:\s*'([^']+)'/) || [])[1];
if (!url || !key) { console.error('could not read config.js'); process.exit(1); }
let r;
for (let i = 0; i < 3; i++) {
  // usage_report() is only reachable through the ops-check edge function, with a secret (security baseline, 6 Dec)
  try { r = await fetch(`${url}/functions/v1/ops-check?check=usage`, { headers: { 'x-ops-secret': (process.env.OPS_CHECK_SECRET || '').trim() } }); if (r.ok) break; } catch (e) {}
  await new Promise(s => setTimeout(s, 3000));
}
if (!r || !r.ok) { console.error('usage_report did not answer'); process.exit(1); }
const u = await r.json();
const mb = b => (b / 1024 ** 2).toFixed(1) + ' MB', gb = b => (b / 1024 ** 3).toFixed(0) + ' GB';
const rows = [
  ['Database', mb(u.database_bytes), gb(u.database_limit_bytes), u.database_bytes / u.database_limit_bytes],
  ['Photo storage', `${mb(u.storage_bytes)} (${u.photos} photos)`, gb(u.storage_limit_bytes), u.storage_bytes / u.storage_limit_bytes],
  ['Signed in, last 30 days', String(u.monthly_active), String(u.monthly_active_limit), u.monthly_active / u.monthly_active_limit],
];
const problems = rows.filter(x => x[3] >= 0.5).map(x => `${x[0]} is at ${(x[3] * 100).toFixed(0)}% of what Pro includes`);
// The live link check is started every 30 minutes by Supabase (pg_cron job "live-link-check", GitHub token in Vault).
// If the token expires or the job stops, nothing else would notice, so check when it last ran.
let lastRun = 'unknown';
try {
  const gh = await fetch('https://api.github.com/repos/familiar-strangers-app/website/actions/workflows/live-check.yml/runs?per_page=5',
    { headers: Object.assign({ Accept: 'application/vnd.github+json' }, process.env.GH_TOKEN ? { Authorization: 'Bearer ' + process.env.GH_TOKEN } : {}) });
  const runs = (await gh.json()).workflow_runs || [];
  const timed = runs.filter(x => x.event !== 'push');
  if (!timed.length) problems.push('the live link check has no timed runs: check the Supabase job "live-link-check" and the GitHub token in Vault');
  else {
    const hours = (Date.now() - new Date(timed[0].created_at)) / 36e5;
    lastRun = `${timed[0].created_at} (${hours.toFixed(1)} hours ago)`;
    if (hours > 2) problems.push(`the live link check last ran ${hours.toFixed(0)} hours ago: the GitHub token in Supabase Vault may have expired`);
  }
} catch (e) { problems.push('could not ask GitHub when the live link check last ran: ' + e.message); }
for (const q of u.slowest_queries || []) if (q.avg_ms > 1000) problems.push(`a query averages ${q.avg_ms} ms: ${q.query}`);
const md = [`## Usage, ${new Date().toISOString().slice(0, 10)}`, `Members: ${u.members}`, '',
  '| What | Using | Pro includes | Share |', '|---|---|---|---|',
  ...rows.map(x => `| ${x[0]} | ${x[1]} | ${x[2]} | ${(x[3] * 100).toFixed(2)}% |`), '',
  '### Slowest app queries (average)', '', '| ms | calls | query |', '|---|---|---|',
  ...(u.slowest_queries || []).map(q => `| ${q.avg_ms} | ${q.calls} | \`${q.query.replace(/\|/g, '/')}\` |`), '',
  `Live link check last started on its timer: ${lastRun}`, '',
  'Data sent out and processor use: see the Usage page in Supabase.'].join('\n');
console.log(md);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, md + '\n');
if (problems.length) { console.error('\nPAST HALF:\n- ' + problems.join('\n- ')); process.exit(1); }
console.log('\nall well under the Pro limits');
