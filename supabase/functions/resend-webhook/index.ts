import { createClient } from 'npm:@supabase/supabase-js@2.121.0';
import { verify } from './verify.ts';

// Resend calls this for delivered, opened, bounced and complained (set up by Tim, 6 Dec 2026). Each call is
// checked against RESEND_WEBHOOK_SECRET (Resend signs with Svix) before anything is recorded; anything
// unsigned, wrongly signed or older than 5 minutes is refused. record_email_event() does the rest: per-invite
// tracking, and blocks for bounced or spam-marked addresses (a complaint also mutes that sender).
// GET only says whether the secret is set, never what it is.
const TYPES = new Set(['email.delivered', 'email.opened', 'email.bounced', 'email.complained']);

Deno.serve(async (req: Request) => {
  const secret = Deno.env.get('RESEND_WEBHOOK_SECRET') || '';
  const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json' } });
  if (req.method === 'GET') return json({ secret_set: secret.startsWith('whsec_') });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  if (!secret) return json({ error: 'not set up' }, 503);
  const body = await req.text();
  const ok = await verify(secret, req.headers.get('svix-id') || '', req.headers.get('svix-timestamp') || '', body, req.headers.get('svix-signature') || '');
  if (!ok) return json({ error: 'bad signature' }, 401);

  let ev: { type?: string; data?: { email_id?: string; to?: string[] | string } & Record<string, unknown> };
  try { ev = JSON.parse(body); } catch { return json({ error: 'bad body' }, 400); }
  if (!ev.type || !TYPES.has(ev.type) || !ev.data?.email_id) return json({ received: true, recorded: false });
  const to = Array.isArray(ev.data.to) ? ev.data.to[0] : ev.data.to;
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { error } = await admin.rpc('record_email_event', { p_resend_id: ev.data.email_id, p_type: ev.type, p_email: to || '', p_detail: ev.data });
  // a 500 makes Resend try again later
  if (error) return json({ error: 'not recorded' }, 500);
  return json({ received: true, recorded: true });
});
