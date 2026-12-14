import { createClient } from 'npm:@supabase/supabase-js@2';
import { runEmails } from './run.ts';

// Runs every minute from pg_cron (job `invite-emails`). Sends invite emails (members, and contacts not on the app), confirm emails and the thank-you
// to new sign-ups (signup_thanks_due) through Resend.
// The database decides who may be emailed (private.can_email); this only sends what invite_emails_due() hands it.
// News wire (W5a): the approval email and claim confirm emails, only once WIRE_FROM is set (the wire's own subdomain).
// News wire (W5c): reminders to admins to pick Monday's cover (wire_cover_reminders_due), from hello@.
// Each one is claimed before sending, so two runs never send the same email. Ticket 16: each send is caught on its own,
// carries an idempotency key, and reports its result (run.ts, ../_shared/mail/send.ts).
Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const { data: allowed } = await admin.rpc('cron_secret_ok', { p: req.headers.get('x-cron-secret') || '' });
  if (!allowed) return new Response('no', { status: 401 });
  const key = Deno.env.get('RESEND_API_KEY');
  if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });
  const out = await runEmails({
    rpc: (fn, args) => admin.rpc(fn, args) as any,
    fetch: (url, init) => fetch(url, init),
    key,
    wireFrom: Deno.env.get('WIRE_FROM'),
  });
  return Response.json(out);
});
