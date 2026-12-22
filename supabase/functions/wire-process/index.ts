import { createClient, type SupabaseClient } from 'npm:@supabase/supabase-js@2.121.0';
import { prepare, applyResolved, applyDisco, discoPageSays, textHash } from '../_shared/wire/run.ts';
import { dataUriBytes } from '../_shared/wire/image.ts';

// News wire (W1). Runs every minute from pg_cron (job `wire-process`) and takes one waiting promo email at a time,
// so each stays well inside an edge function's CPU budget; if more are waiting it starts itself again.
// For each email: fetch it from Resend, keep the raw email in the private bucket `wire-raw`, check the sender,
// turn the HTML into blocks, open click trackers once to find where they point, check DISCO pages for downloads,
// and hand it all to wire_inbound_parsed(). Pictures go to wire-images, one call each. Raw emails past 90 days
// are deleted here too. Nothing is published and nobody is emailed.
declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void };
const URL_ = Deno.env.get('SUPABASE_URL')!;
const MAX_RAW = 30 * 1024 * 1024;
const UA = 'FamiliarStranger-NewsWire/1.0 (+https://familiarstrangers.org)';

async function readCapped(res: Response, cap: number): Promise<Uint8Array | null> {
  const len = Number(res.headers.get('content-length') || 0);
  if (len > cap) return null;
  const reader = res.body?.getReader();
  if (!reader) return new Uint8Array();
  const parts: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > cap) { try { await reader.cancel(); } catch { /* gone */ } return null; }
    parts.push(value);
  }
  const out = new Uint8Array(total);
  let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}
const timed = (ms: number) => AbortSignal.timeout(ms);

// A click tracker's real address, by opening it once without following it.
async function resolveTracker(url: string): Promise<string | null> {
  try {
    let u = url;
    for (let hop = 0; hop < 4; hop++) {
      const res = await fetch(u, { redirect: 'manual', signal: timed(5000), headers: { 'User-Agent': UA } });
      try { await res.body?.cancel(); } catch { /* fine */ }
      const loc = res.headers.get('location');
      if (res.status < 300 || res.status >= 400 || !loc) return hop ? u : null;
      u = new URL(loc, u).href;
    }
    return u;
  } catch { return null; }
}

async function discoCheck(url: string): Promise<'yes' | 'no' | 'unknown'> {
  try {
    const res = await fetch(url, { signal: timed(6000), headers: { 'User-Agent': UA, Accept: 'text/html' } });
    if (!res.ok) return 'unknown';
    const b = await readCapped(res, 1024 * 1024);
    return b ? discoPageSays(new TextDecoder().decode(b)) : 'unknown';
  } catch { return 'unknown'; }
}

async function handle(admin: SupabaseClient, key: string, item: { id: string; resend_id: string }) {
  const res = await fetch(`https://api.resend.com/emails/receiving/${encodeURIComponent(item.resend_id)}`, { headers: { Authorization: `Bearer ${key}` }, signal: timed(20000) });
  if (res.status === 404) { await admin.rpc('wire_inbound_retry', { p_id: item.id, p_error: 'not found at Resend', p_final: true }); return 'gone'; }
  if (!res.ok) { await admin.rpc('wire_inbound_retry', { p_id: item.id, p_error: `resend ${res.status}` }); return 'retry'; }
  const e = await res.json();

  // keep the original email (90 days, private)
  let raw: string | null = null, raw_path: string | null = null, raw_bytes: number | null = null;
  if (e.raw?.download_url) {
    const r = await fetch(e.raw.download_url, { signal: timed(30000) });
    const bytes = r.ok ? await readCapped(r, MAX_RAW) : null;
    if (r.ok && !bytes) { await admin.rpc('wire_inbound_retry', { p_id: item.id, p_error: 'email over 30 MB', p_final: true }); return 'too big'; }
    if (bytes) {
      const d = new Date();
      raw_path = `raw/${d.getUTCFullYear()}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${item.id}.eml`;
      const up = await admin.storage.from('wire-raw').upload(raw_path, bytes, { contentType: 'message/rfc822', upsert: true });
      if (up.error) { await admin.rpc('wire_inbound_retry', { p_id: item.id, p_error: 'raw upload: ' + up.error.message }); return 'retry'; }
      raw_bytes = bytes.length;
      raw = new TextDecoder('utf-8', { fatal: false }).decode(bytes.subarray(0, 256 * 1024));
    }
  }

  const p = prepare({ from: e.from || '', subject: e.subject || '', html: e.html, text: e.text, message_id: e.message_id, to: e.to, authentication: e.authentication, raw });
  const base = { from_address: p.from_address, from_name: p.from_name, subject: e.subject || '', message_id: e.message_id || null, to: e.to || [],
    raw_path, raw_bytes, checks: p.check };
  if (p.ignored || !p.result) {
    await admin.rpc('wire_inbound_parsed', { p_id: item.id, p: { ...base, ignored: p.ignored || 'empty' } });
    return 'ignored';
  }
  const r = p.result;

  // Click trackers: open each once (up to 10) to see where it goes. Each counts as one click for the sender.
  const trackers = [...new Set(r.links.filter(l => l.tracker).map(l => l.url))].slice(0, 10);
  const resolved = new Map<string, string>();
  await Promise.all(trackers.map(async t => { const to = await resolveTracker(t); if (to) resolved.set(t, to); }));
  applyResolved(r, resolved);

  // DISCO: does the playlist allow downloads? (up to 5 pages)
  const discos = r.links.filter(l => l.provider === 'disco' && l.disco?.downloads === 'unknown').slice(0, 5);
  for (const l of discos) applyDisco(r, l.url, await discoCheck(l.url));

  // pictures sent inside the email: parked in wire-raw for wire-images to pick up
  const sources: string[] = [];
  for (let k = 0; k < r.images.length; k++) {
    const im = r.images[k];
    if (!im.data) { sources.push(im.src); continue; }
    const bytes = dataUriBytes(im.src);
    const path = `tmp/${item.id}/${k}`;
    if (bytes && !(await admin.storage.from('wire-raw').upload(path, bytes, { contentType: 'application/octet-stream', upsert: true })).error) sources.push('tmp:' + path);
    else sources.push('tmp:missing');
  }

  const { error } = await admin.rpc('wire_inbound_parsed', { p_id: item.id, p: {
    ...base, forward: r.forward, text_hash: await textHash(r), images: sources,
    parsed: { title: r.title, summary: r.summary, blocks: r.blocks, links: r.links, look: r.look, warnings: r.warnings },
  } });
  if (error) { await admin.rpc('wire_inbound_retry', { p_id: item.id, p_error: 'save: ' + error.message }); return 'retry'; }
  return 'parsed';
}

Deno.serve(async (req) => {
  const admin = createClient(URL_, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const cron = req.headers.get('x-cron-secret') || '';
  const { data: allowed } = await admin.rpc('cron_secret_ok', { p: cron });
  if (!allowed) return new Response('no', { status: 401 });
  // ?selftest: runs the pipeline on a built-in promo, to check the deployed code reads it as the tests expect
  if (new URL(req.url).searchParams.has('selftest')) {
    const p = prepare({ from: 'news@northside.co.nz', subject: 'Fwd: Night Bus', authentication: { dmarc: 'pass' }, raw: null,
      html: '<p>---------- Forwarded message ---------<br>From: Northside &lt;news@northside.co.nz&gt;<br>Subject: Night Bus</p><h1>Night Bus</h1><p>Out <b>Friday</b>.</p><table><tr><td bgcolor="#111"><a href="https://northside.disco.ac/p/1/x">Listen</a></td></tr><tr><td bgcolor="#111"><a href="https://www.dropbox.com/s/x/a.wav">Download</a></td></tr></table><p><a href="https://x.test/u">Unsubscribe</a></p><script>alert(1)</script>' });
    const r = p.result!;
    const t = r.blocks.find(b => b.type === 'track') as { stream: string; download: string } | undefined;
    return Response.json({ ok: p.check.result === 'pass' && r.forward?.from_address === 'news@northside.co.nz' && !!t?.stream && !!t?.download && !r.text.includes('Unsubscribe') && !r.text.includes('alert'),
      blocks: r.blocks.length, title: r.title, warnings: r.warnings, has_key: !!(Deno.env.get('RESEND_RECEIVE_KEY') || Deno.env.get('RESEND_API_KEY')), receive_key: !!Deno.env.get('RESEND_RECEIVE_KEY') });
  }
  const key = Deno.env.get('RESEND_RECEIVE_KEY') || Deno.env.get('RESEND_API_KEY');
  const out: Record<string, unknown> = {};
  const call = (fn: string) => fetch(`${URL_}/functions/v1/${fn}`, { method: 'POST', headers: { 'Content-Type': 'application/json', 'x-cron-secret': cron }, body: '{}' });

  if (key) {
    const { data: due, error } = await admin.rpc('wire_inbound_due', { lim: 1 });
    if (error) out.error = error.message;
    for (const it of due || []) {
      try { out[it.id] = await handle(admin, key, it); }
      catch (err) { await admin.rpc('wire_inbound_retry', { p_id: it.id, p_error: String(err).slice(0, 300) }); out[it.id] = 'error'; }
    }
    // more waiting? start again in a fresh call
    if ((due || []).length) {
      const { data: q } = await admin.rpc('wire_queue_counts');
      if (q?.inbound) EdgeRuntime.waitUntil(call('wire-process'));
    }
  } else out.skipped = 'no Resend key';

  // pictures: one call of wire-images each, a few at a time
  const { data: q } = await admin.rpc('wire_queue_counts');
  const imgs = q?.images || 0;
  if (imgs) { out.images = imgs; for (let k = 0; k < Math.min(imgs, 6); k++) EdgeRuntime.waitUntil(call('wire-images')); }

  // raw emails past 90 days
  const { data: old } = await admin.rpc('wire_raw_due', { lim: 50 });
  if (old?.length) {
    const rm = await admin.storage.from('wire-raw').remove(old.map((o: { path: string }) => o.path));
    if (!rm.error) { await admin.rpc('wire_raw_deleted', { p_ids: old.map((o: { id: string }) => o.id) }); out.raw_deleted = old.length; }
  }
  return Response.json(out);
});
