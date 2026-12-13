import { createClient } from 'npm:@supabase/supabase-js@2';

// Runs hourly from pg_cron. Emails a reminder the day before an event
// to people who RSVP'd going/maybe and to regulars of a weekly series.
// The database decides who gets one (reminder_emails_due asks the one "may I send" check, kind 'reminders') and
// claims each row before handing it out, so two runs never send the same reminder. This only sends what it's given.
// Every reminder carries a one-click stop (List-Unsubscribe, through email-stop) and a visible link to the stop page.
const words: Record<string, any> = {
  en: { subject: (t: string) => `Tomorrow: ${t}`, hi: (n: string) => `Hi ${n},`, body: 'A reminder that this is on tomorrow.', regular: 'You get these because you are a regular. You can turn that off on the event page.', open: 'Open the event', bye: 'See you there.', stop: 'Stop event reminders' },
  ja: { subject: (t: string) => `明日：${t}`, hi: (n: string) => `${n}さん`, body: '明日のイベントのお知らせです。', regular: '常連として登録しているためお送りしています。イベントページで解除できます。', open: 'イベントを見る', bye: '会場でお会いしましょう。', stop: 'イベントのリマインダーを止める' },
  'es-419': { subject: (t: string) => `Mañana: ${t}`, hi: (n: string) => `Hola ${n}:`, body: 'Te recordamos que esto es mañana.', regular: 'Te llega porque eres habitual. Puedes desactivarlo en la página del evento.', open: 'Ver el evento', bye: 'Nos vemos ahí.', stop: 'Dejar de recibir recordatorios de eventos' },
};
const esc = (s: string) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
const FUNCTIONS = `${Deno.env.get('SUPABASE_URL')}/functions/v1`;

Deno.serve(async (req) => {
  const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
  const secret = req.headers.get('x-cron-secret') || '';
  const { data: ok } = await admin.rpc('cron_secret_ok', { p: secret });
  if (!ok) return new Response('no', { status: 401 });
  const key = Deno.env.get('RESEND_API_KEY');
  if (!key) return Response.json({ skipped: 'RESEND_API_KEY not set' });

  const { data: due, error } = await admin.rpc('reminder_emails_due', { lim: 200 });
  if (error) return Response.json({ error: error.message }, { status: 500 });
  let sent = 0;
  for (const r of due || []) {
    const w = words[r.locale] || words.en;
    const when = new Intl.DateTimeFormat(r.locale === 'es-419' ? 'es-419' : (r.locale || 'en'), { timeZone: r.timezone || 'UTC', weekday: 'long', hour: 'numeric', minute: '2-digit' }).format(new Date(r.starts_at));
    const where = [r.venue, r.address, r.city].filter(Boolean).join(', ');
    const link = `https://familiarstrangers.org/app/#/event/${r.event_id}`;
    const stopLink = `https://familiarstrangers.org/app/email.html?stop=${r.stop_token}`;
    const html = `<div style="font-family:Menlo,Consolas,monospace;font-size:15px;line-height:1.5;color:#111">
<p>${esc(w.hi(r.first_name || ''))}</p><p>${esc(w.body)}</p>
<p style="border:2px solid #111;padding:12px 14px"><strong>${esc(r.title)}</strong><br>${esc(when)}${where ? '<br>' + esc(where) : ''}</p>
<p><a href="${link}" style="display:inline-block;background:#f5a3c7;border:2px solid #111;color:#111;padding:8px 14px;text-decoration:none;font-weight:bold">${esc(w.open)}</a></p>
<p>${esc(w.bye)}</p>${r.regular ? `<p style="color:#666;font-size:13px">${esc(w.regular)}</p>` : ''}
<p style="color:#666;font-size:13px"><a href="${esc(stopLink)}" style="color:#111">${esc(w.stop)}</a></p></div>`;
    // a failed send isn't retried (the row is claimed); retries come with ticket 16
    try {
      const res = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          from: 'Familiar Strangers <hello@familiarstrangers.org>', to: r.email, subject: w.subject(r.title), html,
          headers: {
            'List-Unsubscribe': `<${FUNCTIONS}/email-stop?t=${r.stop_token}>`,
            'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
          },
        }),
      });
      if (res.ok) sent++;
    } catch (_) { /* one failed send doesn't end the run */ }
  }
  return Response.json({ due: (due || []).length, sent });
});
