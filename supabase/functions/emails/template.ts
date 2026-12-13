// The words and layout of the invite and confirm emails, in three languages (design chat's email row,
// "Profile and card redesign" canvas). Pure functions: index.ts sends what these return, and
// tools/emails_check.mjs renders them without sending anything.

export const SITE = 'https://familiarstrangers.org';
// This project's own address (so staging's emails link to staging), or production's when run
// outside an edge function, as emails_check.mjs does.
const PROJECT = (globalThis as any).Deno?.env.get('SUPABASE_URL') ?? 'https://wbxeqxogzdcguwahoqnp.supabase.co';
export const FUNCTIONS = `${PROJECT}/functions/v1`;
export const FROM_ADDRESS = 'hello@familiarstrangers.org';
export const POSTAL = 'Familiar Strangers · 64 Taniwha Street, Auckland, New Zealand';

type Words = {
  subject: (from: string, title: string) => string;
  wrote: (from: string, biz: string | null) => string;
  invited: (from: string, biz: string | null) => string;
  hosted: (host: string) => string;
  open: string;
  address_later: string;
  why: (sender: string) => string;
  stop: (sender: string) => string;
  choose: string;
  c_subject: (what: string, sender: string) => string;
  c_body: (what: string) => string;
  c_yes: (what: string) => string;
  c_ignore: string;
  intl: string;
  g_hi: (name: string) => string;
  g_why: (from: string) => string;
  g_no_account: string;
  g_stop_all: string;
};

// English possessive: "Northside Records’", "Ana Ruiz’s"
const poss = (s: string) => /s$/i.test(s) ? `${s}’` : `${s}’s`;

export const WORDS: Record<string, Words> = {
  en: {
    subject: (from, title) => `${from} invited you to ${title}`,
    wrote: (f, b) => b ? `${f}, ${b}, wrote:` : `${f} wrote:`,
    invited: (f, b) => b ? `${f}, ${b}, invited you to this.` : `${f} invited you to this.`,
    hosted: host => `Hosted by ${host}`,
    open: 'See the event and RSVP',
    address_later: 'The address shows once you RSVP.',
    why: s => `You got this because you’re linked to ${s} on Familiar Strangers.`,
    stop: s => `Stop invites from ${s}`,
    choose: 'Choose who you hear from',
    c_subject: (w, s) => w === 'all' ? 'Get Familiar Strangers emails again?' : w === 'news' ? `Get ${poss(s)} news again?` : `Get ${poss(s)} invites again?`,
    c_body: w => w === 'all' ? 'Someone asked to turn Familiar Strangers emails back on for this address. Tap below and they’ll start again.'
      : w === 'news' ? 'Someone asked to turn their news back on for this address. Tap below and it’ll start again.'
      : 'Someone asked to turn their invites back on for this address. Tap below and they’ll start again.',
    c_yes: w => w === 'all' ? 'Yes, send me emails again' : w === 'news' ? 'Yes, send me their news' : 'Yes, send me their invites',
    c_ignore: 'Wasn’t you? Ignore this email and nothing changes.',
    intl: 'en-GB',
    g_hi: n => n ? `Hi ${n},` : 'Hi,',
    g_why: f => `You got this because ${f} has you in their contacts on Familiar Strangers, an invite-only app for meeting people through events. You’re not signed up, and you don’t need to be to answer.`,
    g_no_account: 'You can answer without an account.',
    g_stop_all: 'Stop all emails from Familiar Strangers',
  },
  ja: {
    subject: (from, title) => `${from}さんから「${title}」への招待`,
    wrote: (f, b) => `${b ? b + 'の' : ''}${f}さんからのメッセージ:`,
    invited: (f, b) => `${b ? b + 'の' : ''}${f}さんがあなたを招待しました。`,
    hosted: host => `主催:${host}`,
    open: 'イベントを見て出欠を返す',
    address_later: '住所は出欠を返すと表示されます。',
    why: s => `Familiar Strangersで${s}とつながっているため、このメールが届いています。`,
    stop: s => `${s}からの招待を止める`,
    choose: '受け取る相手を選ぶ',
    c_subject: (w, s) => w === 'all' ? 'Familiar Strangersのメールを再開しますか?' : w === 'news' ? `${s}のお知らせを再開しますか?` : `${s}からの招待を再開しますか?`,
    c_body: w => w === 'all' ? 'このアドレスでFamiliar Strangersのメールを再開するよう依頼がありました。下のボタンを押すと再開します。'
      : w === 'news' ? 'このアドレスでお知らせを再開するよう依頼がありました。下のボタンを押すと再開します。'
      : 'このアドレスで招待を再開するよう依頼がありました。下のボタンを押すと再開します。',
    c_yes: w => w === 'all' ? 'はい、メールを再開する' : w === 'news' ? 'はい、お知らせを受け取る' : 'はい、招待を受け取る',
    c_ignore: '心当たりがない場合は、このメールを無視してください。何も変わりません。',
    intl: 'ja-JP',
    g_hi: n => n ? `${n}さん` : 'こんにちは',
    g_why: f => `${f}さんがFamiliar Strangers(イベントを通じて人とつながる招待制アプリ)の連絡先にあなたを登録しているため、このメールが届いています。登録は不要で、そのまま出欠を返せます。`,
    g_no_account: 'アカウントなしで出欠を返せます。',
    g_stop_all: 'Familiar Strangersからのメールをすべて止める',
  },
  'es-419': {
    subject: (from, title) => `${from} te invitó a ${title}`,
    wrote: (f, b) => b ? `${f}, de ${b}, escribió:` : `${f} escribió:`,
    invited: (f, b) => b ? `${f}, de ${b}, te invitó a esto.` : `${f} te invitó a esto.`,
    hosted: host => `Organiza ${host}`,
    open: 'Ver el evento y responder',
    address_later: 'La dirección aparece cuando respondes.',
    why: s => `Te llega porque estás conectado con ${s} en Familiar Strangers.`,
    stop: s => `Dejar de recibir invitaciones de ${s}`,
    choose: 'Elegir de quién recibes correos',
    c_subject: (w, s) => w === 'all' ? '¿Volver a recibir correos de Familiar Strangers?' : w === 'news' ? `¿Volver a recibir noticias de ${s}?` : `¿Volver a recibir invitaciones de ${s}?`,
    c_body: w => w === 'all' ? 'Alguien pidió volver a activar los correos de Familiar Strangers para esta dirección. Toca abajo y volverán a llegar.'
      : w === 'news' ? 'Alguien pidió volver a activar sus noticias para esta dirección. Toca abajo y volverán a llegar.'
      : 'Alguien pidió volver a activar sus invitaciones para esta dirección. Toca abajo y volverán a llegar.',
    c_yes: w => w === 'all' ? 'Sí, quiero recibir correos otra vez' : w === 'news' ? 'Sí, quiero sus noticias' : 'Sí, quiero sus invitaciones',
    c_ignore: '¿No fuiste tú? Ignora este correo y nada cambia.',
    intl: 'es-419',
    g_hi: n => n ? `Hola, ${n}:` : 'Hola:',
    g_why: f => `Te llega porque ${f} te tiene en sus contactos de Familiar Strangers, una app solo por invitación para conocer gente a través de eventos. No tienes cuenta y no la necesitas para responder.`,
    g_no_account: 'Puedes responder sin crear una cuenta.',
    g_stop_all: 'Dejar de recibir todos los correos de Familiar Strangers',
  },
};

export const esc = (s: unknown) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
// A display name that can't break the From header
export const safeName = (s: unknown) => String(s ?? '').replace(/["<>\r\n\\]/g, '').trim().slice(0, 80);

const FONT = 'font-family:Menlo,Consolas,monospace;font-size:15px;line-height:1.5;color:#111';
const BTN = 'display:inline-block;background:#f5a3c7;border:2px solid #111;color:#111;padding:10px 16px;text-decoration:none;font-weight:bold';
const HEAD = '<p style="margin:0 0 20px"><span style="display:inline-block;border:2px solid #111;padding:4px 10px;font-weight:bold;letter-spacing:2px;font-size:12px">FAMILIAR STRANGERS</span></p>';
const SMALL = 'color:#555;font-size:12px;line-height:1.5';

export function whenText(startsAt: string, endsAt: string | null, tz: string | null, intl: string) {
  const zone = tz || 'Pacific/Auckland';
  const day = new Intl.DateTimeFormat(intl, { timeZone: zone, weekday: 'short', day: 'numeric', month: 'short' }).format(new Date(startsAt));
  // English as drawn: "7pm", "7:30pm"; other languages as their own clocks write it
  const time = (d: string) => intl.startsWith('en')
    ? new Intl.DateTimeFormat('en-US', { timeZone: zone, hour: 'numeric', minute: '2-digit', hour12: true }).format(new Date(d)).replace(':00', '').replace(/\s/g, '').toLowerCase()
    : new Intl.DateTimeFormat(intl, { timeZone: zone, hour: 'numeric', minute: '2-digit' }).format(new Date(d));
  const sameDay = (a: string, b: string) => new Intl.DateTimeFormat('en-CA', { timeZone: zone }).format(new Date(a)) === new Intl.DateTimeFormat('en-CA', { timeZone: zone }).format(new Date(b));
  return `${day} · ${time(startsAt)}${endsAt && sameDay(startsAt, endsAt) ? '–' + time(endsAt) : ''}`;
}

export type Invite = {
  event_id: string; email: string; locale: string; from_name: string; business: string | null; sender_name: string;
  message: string | null; link_token: string; stop_token: string; title: string;
  starts_at: string; ends_at: string | null; timezone: string | null; venue: string | null; city: string | null;
};

export function inviteEmail(r: Invite) {
  const w = WORDS[r.locale] || WORDS.en;
  const firstName = (r.from_name || '').split(/\s+/)[0] || r.from_name;
  const eventLink = `${SITE}/app/event.html?id=${r.event_id}&i=${r.link_token}`;
  const stopLink = `${SITE}/app/email.html?stop=${r.stop_token}`;
  const chooseLink = `${SITE}/app/email.html?t=${r.stop_token}`;
  const when = whenText(r.starts_at, r.ends_at, r.timezone, w.intl);
  const where = [r.venue, r.city].filter(Boolean).join(', ');
  const host = r.business || r.from_name;
  const hostLine = [w.hosted(host), where].filter(Boolean).join(' · ');
  const message = (r.message || '').trim();

  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 8px">${esc(message ? w.wrote(r.from_name, r.business) : w.invited(r.from_name, r.business))}</p>
${message ? `<p style="margin:0 0 20px;white-space:pre-wrap">${esc(message)}</p>` : ''}
<div style="border:2px solid #111;padding:14px 16px;margin:0 0 18px"><strong style="font-size:17px">${esc(r.title)}</strong><br>${esc(when)}<br><span style="color:#555">${esc(hostLine)}</span></div>
<p style="margin:0 0 8px"><a href="${esc(eventLink)}" style="${BTN}">${esc(w.open)}</a></p>
<p style="${SMALL};margin:0 0 28px">${esc(w.address_later)}</p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0 0 6px">${esc(w.why(r.sender_name))}</p>
<p style="${SMALL};margin:0 0 6px"><a href="${esc(stopLink)}" style="color:#111">${esc(w.stop(r.sender_name))}</a> · <a href="${esc(chooseLink)}" style="color:#111">${esc(w.choose)}</a></p>
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;

  const text = [message ? w.wrote(r.from_name, r.business) : w.invited(r.from_name, r.business), message, '', r.title, when, hostLine, '', `${w.open}: ${eventLink}`, w.address_later, '',
    '--', w.why(r.sender_name), `${w.stop(r.sender_name)}: ${stopLink}`, `${w.choose}: ${chooseLink}`, POSTAL].filter(x => x !== null).join('\n');

  return {
    from: `${safeName(r.from_name) || 'Familiar Strangers'} via Familiar Strangers <${FROM_ADDRESS}>`,
    to: r.email,
    subject: w.subject(firstName, r.title),
    html, text,
    headers: {
      'List-Unsubscribe': `<${FUNCTIONS}/email-stop?t=${r.stop_token}>`,
      'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
    },
  };
}

// 7c PR 3: an invite to someone who isn't on the app, from a member's own contacts (guest_invite_emails_due).
// The link lets them RSVP without an account (event.html?id=&g=). Two footer links: stop invites from this
// member or business, or stop every Familiar Strangers email to this address. No "choose" link: they have no settings.
export type GuestInvite = Omit<Invite, 'stop_token'> & { guest_invite_id: string; first_name: string | null; stop_token: string; stop_all_token: string };

export function guestInviteEmail(r: GuestInvite) {
  const w = WORDS[r.locale] || WORDS.en;
  const firstName = (r.from_name || '').split(/\s+/)[0] || r.from_name;
  const guestName = safeName(r.first_name).split(/\s+/)[0] || '';
  const eventLink = `${SITE}/app/event.html?id=${r.event_id}&g=${r.link_token}`;
  const stopLink = `${SITE}/app/email.html?stop=${r.stop_token}`;
  const stopAllLink = `${SITE}/app/email.html?stop=${r.stop_all_token}`;
  const when = whenText(r.starts_at, r.ends_at, r.timezone, w.intl);
  const where = [r.venue, r.city].filter(Boolean).join(', ');
  const host = r.business || r.from_name;
  const hostLine = [w.hosted(host), where].filter(Boolean).join(' · ');
  const message = (r.message || '').trim();
  const lead = message ? w.wrote(r.from_name, r.business) : w.invited(r.from_name, r.business);

  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 12px">${esc(w.g_hi(guestName))}</p>
<p style="margin:0 0 8px">${esc(lead)}</p>
${message ? `<p style="margin:0 0 20px;white-space:pre-wrap">${esc(message)}</p>` : ''}
<div style="border:2px solid #111;padding:14px 16px;margin:0 0 18px"><strong style="font-size:17px">${esc(r.title)}</strong><br>${esc(when)}<br><span style="color:#555">${esc(hostLine)}</span></div>
<p style="margin:0 0 8px"><a href="${esc(eventLink)}" style="${BTN}">${esc(w.open)}</a></p>
<p style="${SMALL};margin:0 0 28px">${esc(w.g_no_account)} ${esc(w.address_later)}</p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0 0 6px">${esc(w.g_why(r.from_name))}</p>
<p style="${SMALL};margin:0 0 6px"><a href="${esc(stopLink)}" style="color:#111">${esc(w.stop(r.sender_name))}</a> · <a href="${esc(stopAllLink)}" style="color:#111">${esc(w.g_stop_all)}</a></p>
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;

  const text = [w.g_hi(guestName), '', lead, message, '', r.title, when, hostLine, '', `${w.open}: ${eventLink}`, `${w.g_no_account} ${w.address_later}`, '',
    '--', w.g_why(r.from_name), `${w.stop(r.sender_name)}: ${stopLink}`, `${w.g_stop_all}: ${stopAllLink}`, POSTAL].join('\n');

  return {
    from: `${safeName(r.from_name) || 'Familiar Strangers'} via Familiar Strangers <${FROM_ADDRESS}>`,
    to: r.email,
    subject: w.subject(firstName, r.title),
    html, text,
    headers: {
      'List-Unsubscribe': `<${FUNCTIONS}/email-stop?t=${r.stop_token}>`,
      'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click',
    },
  };
}

export type Confirm = { token: string; email: string; locale: string; what: string; sender: string | null };

export function confirmEmail(r: Confirm) {
  const w = WORDS[r.locale] || WORDS.en;
  const link = `${SITE}/app/email.html?confirm=${r.token}`;
  const subject = w.c_subject(r.what, r.sender || 'Familiar Strangers');
  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 12px;font-size:18px"><strong>${esc(subject)}</strong></p>
<p style="margin:0 0 18px">${esc(w.c_body(r.what))}</p>
<p style="margin:0 0 18px"><a href="${esc(link)}" style="${BTN}">${esc(w.c_yes(r.what))}</a></p>
<p style="${SMALL};margin:0 0 28px">${esc(w.c_ignore)}</p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;
  const text = [subject, '', w.c_body(r.what), '', `${w.c_yes(r.what)}: ${link}`, '', w.c_ignore, '', '--', POSTAL].join('\n');
  return { from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, subject, html, text };
}

// The thank-you when someone joins the list (7 Dec 2026, Tim's words). English only, like the join form
// (Japanese and Spanish wait for the launch website). From Familiar Strangers <hello@>, the address we ask them to save.
export type Thanks = { signup_id: string; email: string; first_name: string };
export const THANKS = {
  subject: 'Thanks for joining Familiar Strangers',
  hi: (name: string) => name ? `Hi ${name},` : 'Hi,',
  body: 'Thanks for joining Familiar Strangers. Please add us to your address book, so our emails reach your inbox.',
  next: 'I’ll be in touch soon with something new to share.',
  sign: 'Tim',
  why: 'You got this because you joined the list at familiarstrangers.org. Didn’t join? Reply to this email and we’ll take you off.',
};

export function thanksEmail(r: Thanks) {
  const name = safeName(r.first_name).split(/\s+/)[0] || '';
  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 12px">${esc(THANKS.hi(name))}</p>
<p style="margin:0 0 12px">${esc(THANKS.body)}</p>
<p style="margin:0 0 12px">${esc(THANKS.next)}</p>
<p style="margin:0 0 28px">${esc(THANKS.sign)}</p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0 0 6px">${esc(THANKS.why)}</p>
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;
  const text = [THANKS.hi(name), '', THANKS.body, '', THANKS.next, '', THANKS.sign, '', '--', THANKS.why, POSTAL].join('\n');
  return { from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, subject: THANKS.subject, html, text };
}

// News wire W5c: the reminder to pick Monday's cover, to each admin. Saturday 10 am Auckland, and again Sunday 6 pm
// if nothing is picked. English only (admins). From hello@, like the other app emails.
export type CoverReminder = { week: string; kind: 'saturday' | 'sunday'; profile_id: string; email: string; first_name: string | null; deadline: string };
export const COVER = {
  subject: (kind: string) => kind === 'sunday' ? 'Last call: pick Monday’s News wire cover' : 'Pick Monday’s News wire cover',
  body: 'Monday’s cover for the News wire isn’t picked yet. Pick it by Sunday at 11:59 pm (Auckland), or the promo most people were into goes up.',
  button: 'Pick the cover',
  why: 'You got this because you’re an admin of Familiar Strangers.',
};
export function coverReminderEmail(r: CoverReminder) {
  const name = safeName(r.first_name).split(/\s+/)[0] || '';
  const link = `${SITE}/app/#/admin/wire/cover`;
  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 12px">${esc(name ? `Hi ${name},` : 'Hi,')}</p>
<p style="margin:0 0 18px">${esc(COVER.body)}</p>
<p style="margin:0 0 28px"><a href="${esc(link)}" style="${BTN}">${esc(COVER.button)}</a></p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0 0 6px">${esc(COVER.why)}</p>
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;
  const text = [name ? `Hi ${name},` : 'Hi,', '', COVER.body, '', `${COVER.button}: ${link}`, '', '--', COVER.why, POSTAL].join('\n');
  return { from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, subject: COVER.subject(r.kind), html, text };
}

// Ticket 51: the message that confirms a work email, sent to that address (work_email_confirms_due). The link opens
// the app's confirm step, which works only for the member who added the address, signed in. It names nobody: the
// address may not be theirs. The footer's stop link stops every Familiar Strangers email to this address (email-stop).
export type WorkConfirm = { token: string; email: string; locale: string; stop_all_token: string };
export const WORK_WORDS: Record<string, { subject: string; body: string; button: string; after: string; ignore: string; why: string; stop: string }> = {
  en: {
    subject: 'Confirm your work email',
    body: 'Someone added this address as their work email on Familiar Strangers. If that was you, open the link below while you’re signed in to the app.',
    button: 'Confirm this work email',
    after: 'The link works once, for 7 days.',
    ignore: 'Wasn’t you? Ignore this email and nothing changes.',
    why: 'You got this because this address was typed into Familiar Strangers.',
    stop: 'Stop all emails from Familiar Strangers to this address',
  },
  ja: {
    subject: '仕事用メールアドレスの確認',
    body: 'このアドレスがFamiliar Strangersで仕事用メールアドレスとして追加されました。ご本人の場合は、アプリにサインインした状態で下のリンクを開いてください。',
    button: 'この仕事用メールアドレスを確認する',
    after: 'リンクは7日間、1回だけ使えます。',
    ignore: '心当たりがない場合は、このメールを無視してください。何も変わりません。',
    why: 'このアドレスがFamiliar Strangersに入力されたため、このメールが届いています。',
    stop: 'このアドレスへのFamiliar Strangersからのメールをすべて止める',
  },
  'es-419': {
    subject: 'Confirma tu correo de trabajo',
    body: 'Alguien agregó esta dirección como su correo de trabajo en Familiar Strangers. Si fuiste tú, abre el enlace de abajo con tu sesión iniciada en la app.',
    button: 'Confirmar este correo de trabajo',
    after: 'El enlace sirve una vez, durante 7 días.',
    ignore: '¿No fuiste tú? Ignora este correo y nada cambia.',
    why: 'Te llega porque alguien escribió esta dirección en Familiar Strangers.',
    stop: 'Dejar de recibir todos los correos de Familiar Strangers en esta dirección',
  },
};

export function workConfirmEmail(r: WorkConfirm) {
  const w = WORK_WORDS[r.locale] || WORK_WORDS.en;
  const link = `${SITE}/app/#/work-email/${r.token}`;
  const stopLink = `${SITE}/app/email.html?stop=${r.stop_all_token}`;
  const html = `<div style="${FONT};max-width:560px">${HEAD}
<p style="margin:0 0 12px;font-size:18px"><strong>${esc(w.subject)}</strong></p>
<p style="margin:0 0 18px">${esc(w.body)}</p>
<p style="margin:0 0 8px"><a href="${esc(link)}" style="${BTN}">${esc(w.button)}</a></p>
<p style="${SMALL};margin:0 0 18px">${esc(w.after)}</p>
<p style="${SMALL};margin:0 0 28px">${esc(w.ignore)}</p>
<hr style="border:0;border-top:1px solid #ccc;margin:0 0 12px">
<p style="${SMALL};margin:0 0 6px">${esc(w.why)}</p>
<p style="${SMALL};margin:0 0 6px"><a href="${esc(stopLink)}" style="color:#111">${esc(w.stop)}</a></p>
<p style="${SMALL};margin:0">${esc(POSTAL)}</p></div>`;
  const text = [w.subject, '', w.body, '', `${w.button}: ${link}`, w.after, '', w.ignore, '', '--', w.why, `${w.stop}: ${stopLink}`, POSTAL].join('\n');
  return {
    from: `Familiar Strangers <${FROM_ADDRESS}>`, to: r.email, subject: w.subject, html, text,
    headers: { 'List-Unsubscribe': `<${FUNCTIONS}/email-stop?t=${r.stop_all_token}>`, 'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click' },
  };
}
