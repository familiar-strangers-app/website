// The emails about someone's own account, and the app owner's reply to a report (new-look 58 part 4), in three languages.
// What the app owner typed goes in as it is. Everything else that's read is in ACCOUNT_WORDS, and nowhere else, but for the
// greeting, which is the app's other emails' own.
// Pure functions: run.ts sends what this returns.
import { BTN, esc, FONT, FOOT, FROM_ADDRESS, HEAD, POSTAL, safeName, SITE, SMALL, WORDS } from './template.ts';

export const SUPPORT = 'support@familiarstrangers.org';   // where a reply to one of these goes
export const APP = `${SITE}/app/`;
export type AccountKind = 'account_on_hold' | 'account_off_hold' | 'account_hold_ended' | 'account_closed' | 'report_reply';
// first_name: null, or not there at all from a database that doesn't give it, greets nobody by name
export type AccountEmail = { id: string; kind: AccountKind; email: string; locale: string | null; message: string | null; first_name?: string | null };
type Said = { subject: string; lines: string[] };

// The lines between the greeting and the sign-off, in order. MESSAGE is where what the app owner typed goes, OPEN the button
export const MESSAGE = '[message]', OPEN = '[open]', SIGN = 'Familiar Strangers';
export const ACCOUNT_WORDS: Record<string, Record<AccountKind, Said> & { open: string }> = {
  en: {
    open: 'Open Familiar Strangers',
    account_on_hold: { subject: 'Your Familiar Strangers account is on hold',
      lines: ['You can’t use Familiar Strangers for now. Nothing’s been deleted.', MESSAGE, 'If you’d like to respond, reply to this email and we will take your response into consideration.'] },
    account_off_hold: { subject: 'Your Familiar Strangers account is off hold',
      lines: ['You can use Familiar Strangers again, and your card works again.', OPEN, 'Any questions, reply to this email.'] },
    account_hold_ended: { subject: 'Your Familiar Strangers account is off hold',
      lines: ['The hold on this email has ended, so you can use Familiar Strangers now.', OPEN, 'Any questions, reply to this email.'] },
    account_closed: { subject: 'Your Familiar Strangers account has been closed',
      lines: ['We’ve closed your account, and it can’t be reopened. Your profile, card and contacts have been deleted. Anything you posted on a board stays, without your name on it.',
        'If you think this is a mistake, reply to this email and we’ll read it.'] },
    report_reply: { subject: 'A message from Familiar Strangers', lines: [MESSAGE, 'Reply to this email to write to us.'] },
  },
  ja: {
    open: 'Familiar Strangersを開く',
    account_on_hold: { subject: 'Familiar Strangersのアカウントは一時停止中です',
      lines: ['今はFamiliar Strangersを使えません。何も削除されていません。', MESSAGE, 'お返事がある場合は、このメールに返信してください。いただいた内容を考慮します。'] },
    account_off_hold: { subject: 'Familiar Strangersのアカウントの一時停止は解除されました',
      lines: ['Familiar Strangersをまた使えるようになりました。カードもまた使えます。', OPEN, 'ご質問があれば、このメールに返信してください。'] },
    account_hold_ended: { subject: 'Familiar Strangersのアカウントの一時停止は解除されました',
      lines: ['このメールアドレスの一時停止が終わったので、Familiar Strangersを使えるようになりました。', OPEN, 'ご質問があれば、このメールに返信してください。'] },
    account_closed: { subject: 'Familiar Strangersのアカウントは閉鎖されました',
      lines: ['アカウントを閉鎖しました。元に戻すことはできません。プロフィール、カード、連絡先は削除されました。ボードへの投稿は、名前を外した形で残ります。',
        '間違いだと思われる場合は、このメールに返信してください。必ず読みます。'] },
    report_reply: { subject: 'Familiar Strangersからのメッセージ', lines: [MESSAGE, '私たちへのご連絡は、このメールに返信してください。'] },
  },
  'es-419': {
    open: 'Abrir Familiar Strangers',
    account_on_hold: { subject: 'Tu cuenta de Familiar Strangers está en pausa',
      lines: ['Por ahora no puedes usar Familiar Strangers. No se ha borrado nada.', MESSAGE, 'Si quieres responder, contesta a este correo y tendremos en cuenta tu respuesta.'] },
    account_off_hold: { subject: 'Tu cuenta de Familiar Strangers ya no está en pausa',
      lines: ['Ya puedes volver a usar Familiar Strangers, y tu tarjeta vuelve a funcionar.', OPEN, 'Si tienes preguntas, responde a este correo.'] },
    account_hold_ended: { subject: 'Tu cuenta de Familiar Strangers ya no está en pausa',
      lines: ['La pausa de esta dirección de correo terminó, así que ya puedes usar Familiar Strangers.', OPEN, 'Si tienes preguntas, responde a este correo.'] },
    account_closed: { subject: 'Cerramos tu cuenta de Familiar Strangers',
      lines: ['Cerramos tu cuenta y no se puede volver a abrir. Se borraron tu perfil, tu tarjeta y tus contactos. Lo que publicaste en un tablero se queda, sin tu nombre.',
        'Si crees que es un error, responde a este correo y lo leeremos.'] },
    report_reply: { subject: 'Un mensaje de Familiar Strangers', lines: [MESSAGE, 'Responde a este correo para escribirnos.'] },
  },
};

export function accountEmail(r: AccountEmail) {
  const lang = ACCOUNT_WORDS[r.locale || ''] ? r.locale! : 'en', w = ACCOUNT_WORDS[lang], said = w[r.kind];
  const typed = String(r.message ?? '').trim();
  if (!said?.lines || (said.lines.includes(MESSAGE) && !typed)) throw new Error('an account email with nothing to say');   // never an empty one
  const hi = WORDS[lang].g_hi(safeName(r.first_name).split(/\s+/)[0] || '');
  const p = (s: string) => `<p style="margin:0 0 14px;overflow-wrap:anywhere">${s}</p>`;
  const html = `<div style="${FONT};max-width:560px">${HEAD}
${[hi, ...said.lines].map(x => p(x === OPEN ? `<a href="${esc(APP)}" style="${BTN}">${esc(w.open)}</a>` : esc(x === MESSAGE ? typed : x).replace(/\r?\n/g, '<br>'))).join('\n')}
<p style="margin:0">${esc(SIGN)}</p>
${FOOT}
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div></div>`;
  const text = [hi, ...said.lines.map(x => x === OPEN ? `${w.open}: ${APP}` : x === MESSAGE ? typed : x), SIGN].join('\n\n') + `\n\n--\n${POSTAL}`;
  return { from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, reply_to: SUPPORT, subject: said.subject, html, text };
}
