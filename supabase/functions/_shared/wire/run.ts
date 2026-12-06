// The part of wire-process that doesn't touch the network or the database, so the node tests can run the whole
// email → result step on the hostile test emails. The edge function adds fetching, storage and the database.

import { extract, normText, type Result, type Block } from './promo.ts';
import { checkSender, robotReason, headerList, headerValues, type Check } from './auth.ts';
import { classify } from './links.ts';

export type Email = {
  from: string; subject: string; html?: string | null; text?: string | null; message_id?: string | null; to?: string[];
  authentication?: { spf?: string; dkim?: string; dmarc?: string } | null; raw?: string | null;
};
export type Prepared = { ignored: string | null; check: Check; from_address: string; from_name: string; result: Result | null; headers: [string, string][] };

export function splitFrom(from: string): { name: string; address: string } {
  const m = /^\s*"?([^"<]*?)"?\s*<([^<>\s]+@[^<>\s]+)>\s*$/.exec(from || '');
  if (m) return { name: m[1].trim(), address: m[2].toLowerCase() };
  const a = /([^\s<>"]+@[^\s<>"]+)/.exec(from || '');
  return { name: '', address: (a?.[1] || '').toLowerCase() };
}

export function prepare(e: Email): Prepared {
  const headers = e.raw ? headerList(e.raw.slice(0, 256 * 1024)) : [];
  // the display name: Resend gives the bare address, the raw From header has the name
  const rawFrom = headerValues(headers, 'from')[0] || e.from;
  const f = splitFrom(rawFrom);
  const from_address = splitFrom(e.from).address || f.address;
  const ignored = robotReason(from_address, e.subject || '', headers);
  const check = checkSender(from_address, e.authentication || null, headers);
  if (ignored) return { ignored, check, from_address, from_name: f.name, result: null, headers };
  return { ignored: null, check, from_address, from_name: f.name, result: extract({ html: e.html, text: e.text, subject: e.subject, from: from_address }), headers };
}

// After click trackers have been opened: put the real addresses in and sort them again.
export function applyResolved(r: Result, resolved: Map<string, string>) {
  if (!resolved.size) return;
  const fix = (u: string | undefined | null) => (u && resolved.get(u)) || u;
  for (const l of r.links) { const to = resolved.get(l.url); if (to) { const c = classify(to); if (c) Object.assign(l, c); } }
  const out: Block[] = [];
  for (const b of r.blocks) {
    if ('runs' in b) for (const run of b.runs) if (run.href) run.href = fix(run.href) || undefined;
    if (b.type === 'button') {
      const href = fix(b.href)!;
      const c = classify(href, b.label);
      if (c && (c.kind === 'stream' || c.kind === 'download') && (c.provider || c.kind === 'download')) {
        out.push({ type: 'track', label: b.label, provider: c.provider, stream: c.kind === 'stream' ? c.url : null, download: c.kind === 'download' ? c.url : null });
        continue;
      }
      b.href = href;
    }
    if (b.type === 'image' && b.href) b.href = fix(b.href) || undefined;
    out.push(b);
  }
  r.blocks = out;
  r.warnings = r.warnings.filter(w => w !== 'download_links' && w !== 'disco_check' && w !== 'tracked_links');
  if (r.links.some(l => l.kind === 'download')) r.warnings.push('download_links');
  if (r.links.some(l => l.provider === 'disco' && l.disco?.downloads === 'unknown')) r.warnings.push('disco_check');
  if (r.links.some(l => l.tracker)) r.warnings.push('tracked_links');
}

// What the DISCO page check found: a playlist that allows downloads moves its link to the download slot.
export function applyDisco(r: Result, url: string, downloads: 'yes' | 'no' | 'unknown') {
  for (const l of r.links) if (l.url === url && l.disco) l.disco.downloads = downloads;
  if (downloads === 'yes') {
    for (const l of r.links) if (l.url === url) l.kind = 'download';
    for (const b of r.blocks) if (b.type === 'track' && b.stream === url) { if (!b.download) b.download = url; b.stream = null; }
  }
  r.warnings = r.warnings.filter(w => w !== 'disco_check' && w !== 'download_links');
  if (r.links.some(l => l.provider === 'disco' && l.disco?.downloads === 'unknown')) r.warnings.push('disco_check');
  if (r.links.some(l => l.kind === 'download')) r.warnings.push('download_links');
}

// What a DISCO page says about downloads, if it says anything before its scripts run.
export function discoPageSays(html: string): 'yes' | 'no' | 'unknown' {
  const m = /"(allow_?downloads?|downloads?_?(?:allowed|enabled)|is_?downloadable|downloadable|can_?download|enable_?downloads?)"\s*:\s*(true|false)/i.exec(html);
  if (m) return m[2].toLowerCase() === 'true' ? 'yes' : 'no';
  return 'unknown';
}

export async function sha256hex(s: string | Uint8Array): Promise<string> {
  const d = typeof s === 'string' ? new TextEncoder().encode(s) : s;
  const h = new Uint8Array(await crypto.subtle.digest('SHA-256', d));
  return [...h].map(b => b.toString(16).padStart(2, '0')).join('');
}
export const textHash = (r: Result) => sha256hex(normText(r.text));
