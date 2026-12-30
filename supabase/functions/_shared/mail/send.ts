// Sending one queued email through Resend, for `emails` and `reminders` (ticket 16). No Deno and no network of its own:
// the caller passes `rpc` and `fetch`, so tools/emails_run_check.mjs can drive it with fakes.
//
// One row: build the email, post it with `Idempotency-Key: fs/<kind>/<ref>` (the same key on every try of the row, so
// Resend drops a repeat), sort the answer into sent or failed, and report it to the database once. Everything about the
// row sits inside one catch, so a row that can't be built, a thrown fetch or a failed report never ends the run.
//
// Reporting: a run starts with `email_reporting_on(<function>)`. When the database answers, every row ends in exactly one
// `email_sent(p_kind, p_key, p_resend_id)` or `email_failed(p_kind, p_key, p_error)`. When it doesn't (a database
// without ticket 16's migration), the run does what the functions did before: the queue's old `_sent` / `_retry` calls,
// or none for reminders.

export type RpcAnswer = { data: any; error: { message?: string } | null };
export type Rpc = (fn: string, args?: Record<string, unknown>) => PromiseLike<RpcAnswer>;
export type Fetch = (url: string, init: { method: string; headers: Record<string, string>; body: string }) => Promise<Response>;

export const RESEND_URL = 'https://api.resend.com/emails';

// Ticket 61, widened by review-fixes 25: outside production the functions hand an email to Resend only when its one
// recipient may be mailed there (mayMailOffProduction: one of Resend's three test addresses, or the owner's one mailbox
// with or without a +label); every other row is recorded as done with SKIPPED_PREFIX + md5 of its idempotency key (its
// own id, the same on every try: event_invites.resend_id and guest_invites.resend_id are unique) and never sent. `welcome`
// asks the same function before it asks Auth. Production is this project's address, the same one private.is_production()
// compares against. Missing, empty or anything else is not production.
export const PRODUCTION_URL = 'https://wbxeqxogzdcguwahoqnp.supabase.co';
export const SKIPPED_PREFIX = 'skipped:not-production:';
// Every answer says which mode the run went in (`sending_to`), so production recording real email as skipped can't go unseen.
export const sendingTo = (allowAll: boolean) => (allowAll ? 'everyone' : "test addresses and the owner's mailbox only");

// True only for production's address (SUPABASE_URL), a trailing slash allowed.
export function isProduction(url: unknown): boolean {
  return typeof url === 'string' && url.replace(/\/+$/, '') === PRODUCTION_URL;
}

// delivered@, bounced@ or complained@resend.dev, each with an optional +label; case and spaces around don't matter.
export function isResendTestAddress(to: unknown): boolean {
  return typeof to === 'string' && /^(delivered|bounced|complained)(\+[a-z0-9._-]+)?@resend\.dev$/.test(to.trim().toLowerCase());
}

// The owner's one mailbox, as a fingerprint only (the repo is public, so the address itself is never written here):
// md5 of `name@domain` in lower case, with no +label.
export const OWNER_MAILBOX_MD5 = '440c4f0af7001b1579d72395f07bb0ec';

// md5 of an address's mailbox: trimmed, lower case, one plain address (a name, at most one +label, one `@`, a domain),
// the label left out. Name and label are letters, digits, dot, underscore and hyphen only, as for Resend's test
// addresses, so nothing a mail server could read as a second address or a display name gets through. Null otherwise.
function mailboxMd5(to: unknown): string | null {
  if (typeof to !== 'string') return null;
  const m = /^([a-z0-9._-]+)(\+[a-z0-9._-]+)?@([a-z0-9.-]+)$/.exec(to.trim().toLowerCase());
  return m ? md5(`${m[1]}@${m[3]}`) : null;
}

// The one rule for who may be mailed off production, used by sendRow and by `welcome`: Resend's test addresses, or
// the owner's mailbox (with or without a plain +label, any case, spaces around). `owner` is the fingerprint to compare with; only the
// checks pass another, a made-up mailbox's.
export function mayMailOffProduction(to: unknown, owner: string = OWNER_MAILBOX_MD5): boolean {
  if (isResendTestAddress(to)) return true;
  const m = mailboxMd5(to);
  return m !== null && m === owner;
}

// Outside production: one string `to` that may be mailed there, and no cc or bcc.
function mayHandOver(payload: Record<string, unknown>, owner?: string): boolean {
  return mayMailOffProduction(payload?.to, owner) && payload.cc == null && payload.bcc == null;
}

// An rpc that never throws: a thrown call (network) becomes an error message.
export async function call(rpc: Rpc, fn: string, args?: Record<string, unknown>): Promise<{ data: any; error: string | null }> {
  try {
    const r = await rpc(fn, args);
    return { data: r?.data ?? null, error: r?.error ? String(r.error.message || 'error') : null };
  } catch (e) {
    return { data: null, error: String((e as Error)?.message ?? e) };
  }
}

// Text that may go into an answer or the database: no address, no token, no member id, at most n characters.
export function scrub(s: unknown, n = 200): string {
  return String(s ?? '')
    .replace(/[^\s<>"'(),;:\[\]]+@[^\s<>"'(),;:\[\]]+/g, '[address]')
    .replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi, '[id]')
    .replace(/[0-9a-f]{32,}/gi, '[token]')
    .replace(/[A-Za-z0-9_-]{40,}/g, '[token]')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, n);
}

// md5 as hex, for the confirm refs (the ledger keeps md5 of the token, never the token). Pure, so it runs the same in
// Deno and Node (Web Crypto has no md5).
export function md5(str: string): string {
  const bytes = new TextEncoder().encode(str);
  const len = bytes.length;
  const words = new Uint32Array((((len + 8) >>> 6) + 1) * 16);
  for (let i = 0; i < len; i++) words[i >>> 2] |= bytes[i] << ((i % 4) * 8);
  words[len >>> 2] |= 0x80 << ((len % 4) * 8);
  words[words.length - 2] = (len * 8) >>> 0;
  words[words.length - 1] = Math.floor(len / 0x20000000);
  const S = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
  const K = new Uint32Array(64);
  for (let i = 0; i < 64; i++) K[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 0x100000000) >>> 0;
  let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  for (let off = 0; off < words.length; off += 16) {
    let a = a0, b = b0, c = c0, d = d0;
    for (let i = 0; i < 64; i++) {
      let f: number, g: number;
      if (i < 16) { f = (b & c) | (~b & d); g = i; }
      else if (i < 32) { f = (d & b) | (~d & c); g = (5 * i + 1) % 16; }
      else if (i < 48) { f = b ^ c ^ d; g = (3 * i + 5) % 16; }
      else { f = c ^ (b | ~d); g = (7 * i) % 16; }
      const s = S[(i >>> 4) * 4 + (i % 4)];
      const t = (a + f + K[i] + words[off + g]) >>> 0;
      a = d; d = c; c = b;
      b = (b + ((t << s) | (t >>> (32 - s)))) >>> 0;
    }
    a0 = (a0 + a) >>> 0; b0 = (b0 + b) >>> 0; c0 = (c0 + c) >>> 0; d0 = (d0 + d) >>> 0;
  }
  let hex = '';
  for (const v of [a0, b0, c0, d0]) for (let i = 0; i < 4; i++) hex += ((v >>> (i * 8)) & 0xff).toString(16).padStart(2, '0');
  return hex;
}

export const idempotencyKey = (kind: string, ref: string) => `fs/${kind}/${ref}`;

export type Outcome = { ok: true; id: string; skipped?: true } | { ok: false; error: string };

// Resend's answer, sorted. Only a 2xx is sent: a repeat with the same key and the same body gets the first answer
// again, with its id. Every 409 is a failure (the lead's call, 14 Dec): `invalid_idempotent_request` (the key was used
// with a different body) doesn't say the earlier try went out, so the row is tried again and, if it keeps answering
// 409, ends up stuck where the owner sees it; `concurrent_idempotent_requests` (the same key still in flight) is tried later.
// quiet: only the status and Resend's own name for what was wrong, never its text, which can quote the email.
export async function classify(res: Response, quiet = false): Promise<Outcome> {
  if (res.ok) {
    try { const j = await res.json(); if (j?.id) return { ok: true, id: String(j.id) }; }
    // accepted, but the answer can't be read: tried again with the same key, Resend answers as before, with the id
    catch (_) { /* below */ }
    return { ok: false, error: `${res.status} unreadable answer` };
  }
  let text = '';
  try { text = await res.text(); } catch (_) { /* no body */ }
  if (res.status === 409) {
    let name = '';
    try { name = String(JSON.parse(text)?.name || ''); } catch (_) { /* not JSON */ }
    if (name === 'invalid_idempotent_request' || (!name && text.includes('invalid_idempotent_request')))
      return { ok: false, error: '409 the key was already used with a different email; an earlier try may have gone out' };
  }
  if (quiet) {
    let name = '';
    try { name = String(JSON.parse(text)?.name || ''); } catch (_) { /* not JSON */ }
    return { ok: false, error: `${res.status} ${/^[a-z_]{1,60}$/.test(name) ? name : ''}`.trim() };
  }
  return { ok: false, error: scrub(`${res.status} ${text}`) };
}

// allowAll: true only on production (isProduction(SUPABASE_URL)); otherwise only mayMailOffProduction's addresses are
// sent to. owner: left out by the functions (the real fingerprint); the checks pass a made-up mailbox's.
export type Ctx = { rpc: Rpc; fetch: Fetch; key: string; reporting: boolean; allowAll: boolean; errors: string[]; owner?: string };
export type Row = {
  kind: string; // the ledger's kind
  ref: string; // the ledger's ref, as design Part 1's table
  key: Record<string, unknown>; // p_key for email_sent / email_failed, and the old _sent / _retry arguments
  build: () => Record<string, unknown>; // the Resend payload
  label: string; // for errors: 'invites', 'thanks', …
  oldSent?: string; oldRetry?: string; // the queue's old calls (none for reminders)
  quiet?: boolean; // see classify; a thrown error keeps its name only
};

// Announces this function reports every result. False on a database without ticket 16's migration.
export async function reportingOn(rpc: Rpc, fn: 'emails' | 'reminders'): Promise<boolean> {
  return !(await call(rpc, 'email_reporting_on', { p_fn: fn })).error;
}

export async function sendRow(ctx: Ctx, row: Row): Promise<Outcome> {
  let out: Outcome;
  try {
    const payload = row.build();
    if (ctx.allowAll !== true && !mayHandOver(payload, ctx.owner)) {
      // not production and not an address that may be mailed there: done, never handed to Resend (reported below as sent, with the row's own skip id)
      out = { ok: true, id: SKIPPED_PREFIX + md5(idempotencyKey(row.kind, row.ref)), skipped: true };
    } else {
      const res = await ctx.fetch(RESEND_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${ctx.key}`, 'Content-Type': 'application/json', 'Idempotency-Key': idempotencyKey(row.kind, row.ref) },
        body: JSON.stringify(payload),
      });
      out = await classify(res, row.quiet);
    }
  } catch (e) {
    const err = e as Error;
    out = { ok: false, error: scrub(row.quiet ? `${err?.name || 'Error'}` : `${err?.name || 'Error'}: ${err?.message ?? e}`) };
  }
  let r: { error: string | null } | null = null;
  if (ctx.reporting) {
    r = out.ok
      ? await call(ctx.rpc, 'email_sent', { p_kind: row.kind, p_key: row.key, p_resend_id: out.id })
      : await call(ctx.rpc, 'email_failed', { p_kind: row.kind, p_key: row.key, p_error: out.error });
  } else if (out.ok && row.oldSent) {
    r = await call(ctx.rpc, row.oldSent, { ...row.key, p_resend_id: out.id });
  } else if (!out.ok && row.oldRetry) {
    r = await call(ctx.rpc, row.oldRetry, row.key);
  }
  // the database's 10-minute rule brings back a row whose result wasn't saved; the same key keeps Resend from sending it twice
  if (r?.error) ctx.errors.push(`${row.label}: result not saved: ${scrub(r.error)}`);
  return out;
}
