import { createClient } from 'npm:@supabase/supabase-js@2.121.0';
import { verify } from '../resend-webhook/verify.ts';

// News wire (W1): Resend calls this when a promo arrives at the in. subdomain (event email.received). It only
// records the email's id; wire-process fetches and handles it within a minute. Every call is checked against
// RESEND_INBOUND_WEBHOOK_SECRET (the signing secret of this webhook, separate from the delivery webhook's) before
// anything is recorded. GET only says whether the secret is set, never what it is.
Deno.serve(async (req: Request) => {
  const secret = Deno.env.get('RESEND_INBOUND_WEBHOOK_SECRET') || '';
  const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json' } });
  if (req.method === 'GET') return json({ secret_set: secret.startsWith('whsec_') });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  if (!secret) return json({ error: 'not set up' }, 503);
  const body = await req.text();
  if (body.length > 200_000) return json({ error: 'too big' }, 413);
  const ok = await verify(secret, req.headers.get('svix-id') || '', req.headers.get('svix-timestamp') || '', body, req.headers.get('svix-signature') || '');
  if (!ok) return json({ error: 'bad signature' }, 401);

  let ev: { type?: string; data?: { email_id?: string; to?: string[]; from?: string; subject?: string; message_id?: string } };
  try { ev = JSON.parse(body); } catch { return json({ error: 'bad body' }, 400); }
  if (ev.type !== 'email.received' || !ev.data?.email_id) return json({ received: true, recorded: false });
  const d = ev.data;
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { error } = await admin.rpc('wire_inbound_record', {
    p_resend_id: d.email_id, p_to: Array.isArray(d.to) ? d.to.slice(0, 50).map(String) : [], p_from: String(d.from || ''),
    p_subject: String(d.subject || ''), p_message_id: d.message_id ? String(d.message_id) : null,
  });
  // a 500 makes Resend try again later
  if (error) return json({ error: 'not recorded' }, 500);
  return json({ received: true, recorded: true });
});
