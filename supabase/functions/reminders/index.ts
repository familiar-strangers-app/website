import { createClient } from 'npm:@supabase/supabase-js@2.121.0';
import { runReminders } from './run.ts';
import { isProduction } from '../_shared/mail/send.ts';

// Runs hourly from pg_cron. Emails a reminder the day before an event
// to people who RSVP'd going/maybe and to regulars of a weekly series.
// The database decides who gets one (reminder_emails_due asks the one "may I send" check, kind 'reminders') and
// claims each row before handing it out, so two runs never send the same reminder. This only sends what it's given.
// Every reminder carries a one-click stop (List-Unsubscribe, through email-stop) and a visible link to the stop page.
// Ticket 16: each send is caught on its own, carries an idempotency key, and reports its result (run.ts, ../_shared/mail/send.ts).
Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const secret = req.headers.get('x-cron-secret') || '';
  const { data: ok } = await admin.rpc('cron_secret_ok', { p: secret });
  if (!ok) return new Response('no', { status: 401 });
  const key = Deno.env.get('RESEND_API_KEY');
  if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });
  const { status, body } = await runReminders({
    rpc: (fn, args) => admin.rpc(fn, args) as any,
    fetch: (url, init) => fetch(url, init),
    key,
    allowAll: isProduction(Deno.env.get('SUPABASE_URL')),
    functions: `${Deno.env.get('SUPABASE_URL')}/functions/v1`,
  });
  return Response.json(body, { status });
});
