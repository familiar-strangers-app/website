// The work of the `reminders` function, with the database (`rpc`) and the network (`fetch`) passed in, so
// tools/emails_run_check.mjs can run it with fakes. index.ts keeps only the Deno wiring.
import { call, reportingOn, scrub, sendRow, sendingTo, type Ctx, type Fetch, type Rpc } from '../_shared/mail/send.ts';

const words: Record<string, any> = {
  en: { subject: (t: string) => `Tomorrow: ${t}`, hi: (n: string) => `Hi ${n},`, body: 'A reminder that this is on tomorrow.', regular: 'You get these because you are a regular. You can turn that off on the event page.', open: 'Open the event', bye: 'See you there.', stop: 'Stop event reminders' },
  ja: { subject: (t: string) => `明日：${t}`, hi: (n: string) => `${n}さん`, body: '明日のイベントのお知らせです。', regular: '常連として登録しているためお送りしています。イベントページで解除できます。', open: 'イベントを見る', bye: '会場でお会いしましょう。', stop: 'イベントのリマインダーを止める' },
  'es-419': { subject: (t: string) => `Mañana: ${t}`, hi: (n: string) => `Hola ${n}:`, body: 'Te recordamos que esto es mañana.', regular: 'Te llega porque eres habitual. Puedes desactivarlo en la página del evento.', open: 'Ver el evento', bye: 'Nos vemos ahí.', stop: 'Dejar de recibir recordatorios de eventos' },
};
const esc = (s: string) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));

// One reminder, as Resend takes it. `functions` is this project's `<SUPABASE_URL>/functions/v1`. Throws on a
// timezone JavaScript doesn't know; sendRow catches that and reports the row as failed.
export function reminderEmail(r: any, functions: string) {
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
  return {
    from: 'Familiar Strangers <hello@familiarstrangers.org>', to: r.email, subject: w.subject(r.title), html,
    headers: {
      'List-Unsubscribe': `<${functions}/email-stop?t=${r.stop_token}>`,
      'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
    },
  };
}

// The answer: {due, sent, failed, errors}. Before ticket 16's migration (email_reporting_on fails) nothing is
// reported, as before: a failed reminder is lost, never sent twice. After it, every row reports, and the database
// hands a failed one out again while the event hasn't started.
// Ticket 61: outside production (allowAll not true) the answer also has `not_sent_here`, the rows done without a send
// because their address may not be mailed off production (send.ts, mayMailOffProduction), and `due` leaves them out: private.job_problem_of
// reports a reminders answer whose sent is below its due. Every answer, the failed queue's too, has `sending_to`:
// 'everyone' (production) or "test addresses and the owner's mailbox only"; `owner` is for the checks only.
export async function runReminders(o: { rpc: Rpc; fetch: Fetch; key: string; allowAll?: boolean; owner?: string; functions: string }) {
  const errors: string[] = [];
  const allowAll = o.allowAll === true;
  const ctx: Ctx = { rpc: o.rpc, fetch: o.fetch, key: o.key, reporting: await reportingOn(o.rpc, 'reminders'), allowAll, owner: o.owner, errors };
  const { data, error } = await call(o.rpc, 'reminder_emails_due', { lim: 200 });
  const sending_to = sendingTo(allowAll);
  if (error) return { status: 500, body: { error: scrub(error), sending_to } };
  const due = Array.isArray(data) ? data : [];
  let sent = 0, failed = 0, skipped = 0;
  for (const r of due) {
    let out;
    try {
      out = await sendRow(ctx, { kind: 'reminder', ref: `${r.event_id}:${r.profile_id}`, key: { p_event: r.event_id, p_profile: r.profile_id }, build: () => reminderEmail(r, o.functions), label: 'reminders' });
    } catch (e) { out = { ok: false as const, error: scrub((e as Error)?.message ?? e) }; }
    if (out.ok && out.skipped) skipped++;
    else if (out.ok) sent++;
    else { failed++; errors.push(out.error); }
  }
  if (allowAll) return { status: 200, body: { due: due.length, sent, failed, errors, sending_to } };
  return { status: 200, body: { due: due.length - skipped, sent, failed, errors, sending_to, not_sent_here: skipped } };
}
