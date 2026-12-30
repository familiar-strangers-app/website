// The emails about someone's own account, and the app owner's reply to a report (new-look 58 part 4), in three languages.
// What the app owner typed goes in as it is. Everything else that's read is in ACCOUNT_WORDS, and nowhere else.
// Pure functions: run.ts sends what this returns.
import { esc, FONT, FOOT, FROM_ADDRESS, HEAD, POSTAL, SMALL } from './template.ts';

export const SUPPORT = 'support@familiarstrangers.org';   // where a reply to one of these goes
export type AccountKind = 'account_on_hold' | 'account_off_hold' | 'account_hold_ended' | 'account_closed' | 'report_reply';
export type AccountEmail = { id: string; kind: AccountKind; email: string; locale: string | null; message: string | null };
type Words = { subject: Record<AccountKind, string>; line: Record<'account_off_hold' | 'account_hold_ended' | 'account_closed', string>; reply: string };

// EMAIL WORDS NOT FINAL: the designer writes these (new-look 58 part 4, question 4). While this line is here,
// tools/deploy_functions.py deploys nothing that holds this file, and tools/email_words_check.py fails. Take the line out
// with the last placeholder.
export const ACCOUNT_WORDS: Record<string, Words> = {
  en: {
    subject: {
      account_on_hold: 'Your account is on hold', account_off_hold: 'Your account is off hold', account_hold_ended: 'Your account is off hold',
      account_closed: 'Your account is closed', report_reply: 'About your report',
    },
    line: { account_off_hold: 'Your account is off hold.', account_hold_ended: 'Your account is off hold.', account_closed: 'Your account is closed.' },
    reply: 'Reply to this email to write to us.',
  },
  ja: {
    subject: {
      account_on_hold: 'アカウントを一時停止しています', account_off_hold: 'アカウントの一時停止を解除しました', account_hold_ended: 'アカウントの一時停止を解除しました',
      account_closed: 'アカウントを閉鎖しました', report_reply: 'いただいた報告について',
    },
    line: { account_off_hold: 'アカウントの一時停止を解除しました。', account_hold_ended: 'アカウントの一時停止を解除しました。', account_closed: 'アカウントを閉鎖しました。' },
    reply: '私たちへのご連絡は、このメールに返信してください。',
  },
  'es-419': {
    subject: {
      account_on_hold: 'Tu cuenta está en pausa', account_off_hold: 'Tu cuenta ya no está en pausa', account_hold_ended: 'Tu cuenta ya no está en pausa',
      account_closed: 'Tu cuenta está cerrada', report_reply: 'Sobre tu reporte',
    },
    line: { account_off_hold: 'Tu cuenta ya no está en pausa.', account_hold_ended: 'Tu cuenta ya no está en pausa.', account_closed: 'Tu cuenta está cerrada.' },
    reply: 'Responde a este correo para escribirnos.',
  },
};

export function accountEmail(r: AccountEmail) {
  const w = ACCOUNT_WORDS[r.locale || 'en'] || ACCOUNT_WORDS.en;
  const subject = w.subject[r.kind], body = String(r.message ?? '').trim() || w.line[r.kind as keyof Words['line']];
  if (!subject || !body) throw new Error('an account email with nothing to say');   // never an empty one
  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 14px;overflow-wrap:anywhere">${esc(body).replace(/\r?\n/g, '<br>')}</p>
<p style="margin:0">${esc(w.reply)}</p>
${FOOT}
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div></div>`;
  return { from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, reply_to: SUPPORT, subject, html, text: [body, '', w.reply, '', '--', POSTAL].join('\n') };
}
