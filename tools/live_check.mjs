// Checks the LIVE site, not a copy: every page and app file loads, the version just pushed is the one being served,
// and the database's link_health() proves card links, scan-to-connect, RSVPs and event access all work.
// Run by GitHub after every push and every 30 minutes. Exits non-zero (and GitHub emails) on any problem.
const SITE = process.env.SITE || 'https://familiarstrangers.org';
const want = process.env.WANT_VERSION || '';
const problems = [];
const get = async (url, tries = 3) => {
  for (let i = 0; i < tries; i++) {
    try { const r = await fetch(url, { cache: 'no-store' }); if (r.ok) return r; if (i === tries - 1) return r; } catch (e) { if (i === tries - 1) throw e; }
    await new Promise(r => setTimeout(r, 2000 * (i + 1)));
  }
};
async function page(path) {
  try { const r = await get(SITE + path); if (!r.ok) problems.push(`${path} answered ${r.status}`); return r.ok ? await r.text() : ''; }
  catch (e) { problems.push(`${path} did not load: ${e.message}`); return ''; }
}
// every JS module the app and card pages import, followed all the way down
const seen = new Set();
async function walk(path) {
  if (seen.has(path)) return; seen.add(path);
  const src = await page(path);
  for (const m of src.matchAll(/from '\.\/([\w-]+\.js(?:\?v=\w+)?)'/g)) await walk('/app/' + m[1]);
  for (const m of src.matchAll(/i18n\/\$\{code\}\.json(\?v=\w+)?/g)) for (const code of ['en', 'ja', 'es-419']) {
    const j = await page(`/app/i18n/${code}.json${m[1] || ''}`); try { JSON.parse(j); } catch (e) { problems.push(`${code}.json is not valid`); }
  }
}
for (const p of ['/', '/tim/', '/join.html', '/terms.html', '/privacy.html', '/config.js']) await page(p);
for (const p of ['/app/', '/app/card.html', '/app/business.html', '/app/event.html']) {
  const html = await page(p);
  for (const m of html.matchAll(/src="([\w./-]+\.js(?:\?v=\w+)?)"/g)) {
    const u = m[1].startsWith('../') ? m[1].slice(2) : '/app/' + m[1].replace(/^\.\//, '');
    if (/\/(app|card|business|event)\.js/.test(u)) await walk(u); else await page(u);
  }
}
const served = [...seen].map(p => (p.match(/\?v=(\w+)/) || [])[1]).filter(Boolean);
if (want && !served.every(v => v === want)) problems.push(`live site is not on the pushed version ${want} (serving ${[...new Set(served)].join(', ')})`);

// the database side, using the same public key the site uses
const cfg = await page('/config.js');
const url = (cfg.match(/SUPABASE_URL:\s*'([^']+)'/) || [])[1], key = (cfg.match(/SUPABASE_ANON_KEY:\s*'([^']+)'/) || [])[1];
const rpc = async (fn, body) => { try {
  const r = await fetch(`${url}/rest/v1/rpc/${fn}`, { method: 'POST', headers: { apikey: key, Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' }, body: JSON.stringify(body || {}) });
  return { status: r.status, body: await r.json().catch(() => null) };
  } catch (e) { return { status: 'unreachable (' + (e.cause && e.cause.code || e.message) + ')', body: null }; } };
if (url && key) {
  // link_health() is only reachable through the ops-check edge function, with a secret (security baseline, 6 Dec)
  const ops = process.env.OPS_CHECK_SECRET;
  let h;
  if (!ops) h = { status: 'no OPS_CHECK_SECRET in this run', body: null };
  else try {
    const r = await fetch(`${url}/functions/v1/ops-check?check=links`, { headers: { 'x-ops-secret': ops.trim() } });
    h = { status: r.status, body: await r.json().catch(() => null) };
  } catch (e) { h = { status: 'unreachable (' + (e.cause && e.cause.code || e.message) + ')', body: null }; }
  if (h.status !== 200) problems.push(`link_health answered ${h.status}`);
  else if (!h.body.ok) problems.push(...h.body.problems.map(p => 'database: ' + p));
  else console.log(`database: ${h.body.checks} checks passed`);
  const bogus = await rpc('public_card', { p_handle: 'x', p_token: '00000000-0000-4000-8000-000000000000', p_face: null });
  if (bogus.status !== 200) problems.push(`strangers can't reach card links (answered ${bogus.status})`);
  const opened = await rpc('open_card', { p_handle: 'x', p_token: '00000000-0000-4000-8000-000000000000', p_face: null, p_tag: null });
  if (opened.status !== 200) problems.push(`strangers can't open card links (answered ${opened.status})`);
  const biz = await rpc('public_business', { p_handle: 'no-such-business-zz' });
  if (biz.status !== 200) problems.push(`strangers can't open business pages (answered ${biz.status})`);
  const ev = await rpc('public_event', { p_id: '00000000-0000-4000-8000-000000000000' });
  if (ev.status !== 200) problems.push(`strangers can't open event pages (answered ${ev.status})`);
} else problems.push('could not read config.js');

console.log(`checked ${seen.size + 5} files`);
if (problems.length) { console.error('PROBLEMS:\n- ' + problems.join('\n- ')); process.exit(1); }
console.log('all good');
