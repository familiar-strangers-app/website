import { createClient } from 'npm:@supabase/supabase-js@2';
import { inviteEmail, confirmEmail } from './template.ts';

// Runs every minute from pg_cron (job `invite-emails`). Sends invite emails and confirm emails through Resend.
// The database decides who may be emailed (private.can_email); this only sends what invite_emails_due() hands it.
// Each one is claimed before sending, so two runs never send the same email. A failed send goes back in the queue.
async function send(key: string, payload: Record<string, unknown>) {
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  });
  if (!res.ok) return { ok: false, error: `${res.status} ${(await res.text()).slice(0, 200)}` };
  const j = await res.json();
  return { ok: true, id: j.id as string };
}

Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: allowed } = await admin.rpc('cron_secret_ok', { p: req.headers.get('x-cron-secret') || '' });
  if (!allowed) return new Response('no', { status: 401 });
  const key = Deno.env.get('RESEND_API_KEY');
  if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });

  const out = { invites: 0, invites_failed: 0, confirms: 0, confirms_failed: 0, errors: [] as string[] };

  const { data: invites, error: e1 } = await admin.rpc('invite_emails_due', { lim: 40 });
  if (e1) out.errors.push('invites: ' + e1.message);
  for (const r of invites || []) {
    const sent = await send(key, inviteEmail(r));
    if (sent.ok) { await admin.rpc('invite_email_sent', { p_event: r.event_id, p_profile: r.profile_id, p_resend_id: sent.id }); out.invites++; }
    else { await admin.rpc('invite_email_retry', { p_event: r.event_id, p_profile: r.profile_id }); out.invites_failed++; out.errors.push(sent.error!); }
  }

  const { data: confirms, error: e2 } = await admin.rpc('confirm_emails_due', { lim: 40 });
  if (e2) out.errors.push('confirms: ' + e2.message);
  for (const r of confirms || []) {
    const sent = await send(key, confirmEmail(r));
    if (sent.ok) { await admin.rpc('confirm_email_sent', { p_token: r.token, p_resend_id: sent.id }); out.confirms++; }
    else { await admin.rpc('confirm_email_retry', { p_token: r.token }); out.confirms_failed++; out.errors.push(sent.error!); }
  }
  return Response.json(out);
});
