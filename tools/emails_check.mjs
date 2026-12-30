// Renders the invite and confirm emails in every language and checks the webhook's signature check,
// without sending anything. Run: node --experimental-strip-types tools/emails_check.mjs
// Writes the English invite and confirm to /tmp/k/ so they can be looked at in a browser.
import { inviteEmail, guestInviteEmail, confirmEmail, thanksEmail, workConfirmEmail, WORDS, WORK_WORDS } from '../supabase/functions/emails/template.ts';
import { verify } from '../supabase/functions/resend-webhook/verify.ts';
import { approvalEmail, claimEmail } from '../supabase/functions/emails/wire_template.ts';
import { accountEmail, ACCOUNT_WORDS } from '../supabase/functions/emails/account_template.ts';
import { createHmac } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';

const errs = [];
const esc4 = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const check = (name, ok, info = '') => { console.log((ok ? 'ok   ' : 'FAIL ') + name + (ok ? '' : '  ' + info)); if (!ok) errs.push(name); };

const base = {
  event_id: '11111111-1111-4111-8111-111111111111', email: 'guest@example.invalid', from_name: 'Ana Ruiz', business: 'Northside Records',
  sender_name: 'Northside Records', message: "I'd like to invite you to our listening night.\nBring a friend <3",
  link_token: '22222222-2222-4222-8222-222222222222', stop_token: '33333333-3333-4333-8333-333333333333', title: 'Listening night',
  starts_at: '2026-12-10T06:00:00Z', ends_at: '2026-12-10T09:00:00Z', timezone: 'Pacific/Auckland', venue: 'The Room', city: 'Auckland',
};
mkdirSync('/tmp/k', { recursive: true });

for (const locale of Object.keys(WORDS)) {
  const m = inviteEmail({ ...base, locale });
  const w = WORDS[locale];
  check(`${locale}: from is the person who wrote it`, m.from === 'Ana Ruiz via Familiar Strangers <hello@familiarstrangers.org>', m.from);
  check(`${locale}: subject names the event`, m.subject.includes('Listening night') && m.subject.includes('Ana'), m.subject);
  check(`${locale}: message escaped`, m.html.includes('Bring a friend &lt;3') && !m.html.includes('<3'));
  check(`${locale}: event link is tracked`, m.html.includes('/app/event.html?id=' + base.event_id + '&amp;i=' + base.link_token));
  check(`${locale}: footer stop and choose links`, m.html.includes('/app/email.html?stop=' + base.stop_token) && m.html.includes('/app/email.html?t=' + base.stop_token)
    && m.html.includes(w.stop('Northside Records')) && m.html.includes(w.choose));
  check(`${locale}: why and postal address`, m.html.includes(w.why('Northside Records').replace(/'/g, '&#39;')) && m.html.includes('64 Taniwha Street'));
  check(`${locale}: one-click unsubscribe headers`, m.headers['List-Unsubscribe'] === '<https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/email-stop?t=' + base.stop_token + '>'
    && m.headers['List-Unsubscribe-Post'] === 'List-Unsubscribe=One-Click');
  check(`${locale}: area only, never a street address`, m.html.includes('The Room, Auckland') && m.text.includes(w.address_later));
  check(`${locale}: plain-text version has the links`, m.text.includes(base.link_token) && m.text.includes('stop=' + base.stop_token));
  for (const what of ['invites', 'news', 'all']) {
    const c = confirmEmail({ token: '44444444-4444-4444-8444-444444444444', email: 'g@example.invalid', locale, what, sender: 'Northside Records' });
    check(`${locale}: confirm (${what})`, c.html.includes('/app/email.html?confirm=44444444-4444-4444-8444-444444444444') && c.subject.length > 5 && c.html.includes(c.subject.replace(/'/g, '&#39;')) && c.html.includes('64 Taniwha Street'), c.subject);
  }
  if (locale === 'en') {
    writeFileSync('/tmp/k/email_invite.html', m.html);
    writeFileSync('/tmp/k/email_confirm.html', confirmEmail({ token: '44444444-4444-4444-8444-444444444444', email: 'g@example.invalid', locale, what: 'invites', sender: 'Northside Records' }).html);
  }
}
// English details from the drawn email
const en = inviteEmail({ ...base, locale: 'en' });
check('en: drawn subject', en.subject === 'Ana invited you to Listening night', en.subject);
check('en: drawn when line', en.html.includes('Thu 10 Dec · 7pm–10pm'), en.html.match(/Thu[^<]*/)?.[0]);
check('en: "Ana Ruiz, Northside Records, wrote:"', en.html.includes('Ana Ruiz, Northside Records, wrote:'));
check('en: confirm subject possessive', confirmEmail({ token: 'x', email: 'x', locale: 'en', what: 'invites', sender: 'Northside Records' }).subject === 'Get Northside Records’ invites again?');
check('en: person invite, no business', inviteEmail({ ...base, locale: 'en', business: null, sender_name: 'Ana Ruiz', message: null }).html.includes('Ana Ruiz invited you to this.'));
check('a name can\'t break the From header', inviteEmail({ ...base, locale: 'en', from_name: 'Eve "x" <evil@x>\r\nBcc: y' }).from.startsWith('Eve x evil@xBcc: y via'));

// 7c PR 3: the invite to a contact who isn't on the app
const gbase = { ...base, business: null, sender_name: 'Ana Ruiz', guest_invite_id: 'g1', first_name: 'Olga',
  stop_all_token: '55555555-5555-4555-8555-555555555555' };
for (const locale of Object.keys(WORDS)) {
  const w = WORDS[locale];
  const g = guestInviteEmail({ ...gbase, locale });
  check(`${locale}: guest link lets them answer without an account`, g.html.includes('/app/event.html?id=' + base.event_id + '&amp;g=' + base.link_token)
    && g.text.includes('&g=' + base.link_token) && !g.html.includes('&amp;i='));
  check(`${locale}: guest footer stops this person, or everything`, g.html.includes('/app/email.html?stop=' + base.stop_token) && g.html.includes('/app/email.html?stop=' + gbase.stop_all_token)
    && g.html.includes(esc4(w.stop('Ana Ruiz'))) && g.html.includes(esc4(w.g_stop_all)) && !g.html.includes('/app/email.html?t='));
  check(`${locale}: guest why line and greeting`, g.html.includes(esc4(w.g_why('Ana Ruiz'))) && g.html.includes(esc4(w.g_hi('Olga'))) && g.html.includes('64 Taniwha Street'));
  check(`${locale}: guest one-click unsubscribe stops this person`, g.headers['List-Unsubscribe'] === '<https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/email-stop?t=' + base.stop_token + '>');
  check(`${locale}: guest email has no street address`, g.html.includes('The Room, Auckland') && g.text.includes(w.address_later));
}
const gen = guestInviteEmail({ ...gbase, locale: 'en' });
check('en: guest subject', gen.subject === 'Ana invited you to Listening night', gen.subject);
check('en: guest "Hi Olga,"', gen.text.startsWith('Hi Olga,'));
check('guest: no name still reads', guestInviteEmail({ ...gbase, locale: 'en', first_name: null }).text.startsWith('Hi,'));
check('guest: a name can\'t inject HTML', !guestInviteEmail({ ...gbase, locale: 'en', first_name: '<b>Eve' }).html.includes('<b>Eve'));
writeFileSync('/tmp/k/email_guest_invite.html', gen.html);

// ticket 51: the work email confirmation, to the address typed in; it names nobody and carries the stop-all link
for (const locale of Object.keys(WORK_WORDS)) {
  const r = { token: '66666666-6666-4666-8666-666666666666', email: 'ana@work.invalid', locale, stop_all_token: '77777777-7777-4777-8777-777777777777' };
  const m = workConfirmEmail(r), w = WORK_WORDS[locale];
  check(`${locale}: work confirm link opens the app's confirm step`, m.html.includes('/app/#/work-email/' + r.token) && m.text.includes('/app/#/work-email/' + r.token));
  check(`${locale}: work confirm stop-all link and one-click header`, m.html.includes('/app/email.html?stop=' + r.stop_all_token) && m.html.includes(esc4(w.stop))
    && m.headers['List-Unsubscribe'] === '<https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/email-stop?t=' + r.stop_all_token + '>');
  check(`${locale}: work confirm to the address, from hello@, with postal address`, m.to === r.email && m.from === 'Familiar Strangers <hello@familiarstrangers.org>'
    && m.subject === w.subject && m.html.includes('64 Taniwha Street'));
}
check('work confirm: an unknown language falls back to English', workConfirmEmail({ token: 't', email: 'e', locale: 'xx', stop_all_token: 's' }).subject === 'Confirm your work email');
writeFileSync('/tmp/k/email_work_confirm.html', workConfirmEmail({ token: 't', email: 'e', locale: 'en', stop_all_token: 's' }).html);

// the thank-you to new sign-ups
const th = thanksEmail({ signup_id: 'x', email: 'sam@example.invalid', first_name: 'Sam Lee' });
check('thanks: from hello@, the address we ask them to save', th.from === 'Familiar Strangers <hello@familiarstrangers.org>', th.from);
check('thanks: subject', th.subject === 'Thanks for joining Familiar Strangers', th.subject);
check('thanks: Hi first name', th.html.includes('Hi Sam,') && th.text.startsWith('Hi Sam,'));
check('thanks: address book line and Tim', th.html.includes('Please add us to your address book') && th.text.includes('\nTim\n'));
check('thanks: postal address and why', th.html.includes('64 Taniwha Street') && th.html.includes('joined the list'));
check('thanks: a name can\'t inject HTML', thanksEmail({ signup_id: 'x', email: 'x', first_name: '<b>Eve' }).html.includes('Hi bEve,') || !thanksEmail({ signup_id: 'x', email: 'x', first_name: '<b>Eve' }).html.includes('<b>Eve'));
check('thanks: no name still reads', thanksEmail({ signup_id: 'x', email: 'x', first_name: '' }).html.includes('Hi,'));
writeFileSync('/tmp/k/email_thanks.html', th.html);

// ticket 72: the thanks, work-confirm and "get these again?" emails in the new look
const hrefs = m => [...m.html.matchAll(/href="([^"]*)"/g)].map(x => x[1]);
const urls = m => m.text.match(/https?:\/\/\S+/g) || [];
// what a reader sees, one entry per paragraph, in order
const seen = html => html.replace(/<!--[\s\S]*?-->/g, '').split(/<\/p>|<br>|<\/div>/).map(x => x.replace(/<[^>]*>/g, '').replace(/&#39;/g, "'").replace(/&amp;/g, '&').trim()).filter(Boolean);
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const POST = 'Familiar Strangers · 64 Taniwha Street, Auckland, New Zealand';
const LOUD = { token: '44444444-4444-4444-8444-444444444444', email: 'g@example.invalid', what: 'invites', sender: 'Loud Cousins' };
const WORK = { token: '66666666-6666-4666-8666-666666666666', email: 'ana@work.invalid', stop_all_token: '77777777-7777-4777-8777-777777777777' };
const HELLO = 'Familiar Strangers <hello@familiarstrangers.org>';
const LOOK = {
  'the label': /<span style="[^"]*font-family:Rubik,[^"]*sans-serif[^"]*font-size:11px[^"]*letter-spacing:\.14em[^"]*">FAMILIAR STRANGERS<\/span>/,
  'the font, with today\'s fallbacks': /^(<!--[\s\S]*?-->\s*)?<div style="font-family:'IBM Plex Mono',Menlo,Consolas,monospace;font-size:14px;line-height:1\.5;color:#111;max-width:560px">/,
  'the footer rule': /<div style="border-top:1px solid #ccc;margin-top:28px;padding-top:12px">/,
};
const PINK = /<a href="[^"]*" style="display:inline-block;background:#f9a8d4;border:2px solid #111;color:#111;font-size:14px;/;
const looks = (name, html, button) => {
  for (const [what, re] of Object.entries(LOOK)) check(`${name}: new look, ${what}`, re.test(html), html.slice(0, 500));
  if (button) check(`${name}: new look, the button`, PINK.test(html) && !html.includes('#f5a3c7'));
};
const plainHtml = (name, html) => check(`${name}: inline styles only, no web font or image`, !/<style|<link|<img|@font-face/i.test(html));

for (const locale of ['en', 'ja', 'es-419']) {
  // links, From, To and headers: pinned as they were before the new look (rule 1)
  for (const what of ['invites', 'news', 'all']) {
    const c = confirmEmail({ ...LOUD, locale, what }), link = 'https://familiarstrangers.org/app/email.html?confirm=' + LOUD.token;
    check(`${locale}: again (${what}): link, From, To and no headers, as before`, same(hrefs(c), [link]) && same(urls(c), [link]) && c.from === HELLO && c.to === LOUD.email && same(Object.keys(c), ['from', 'to', 'subject', 'html', 'text']), JSON.stringify([hrefs(c), urls(c)]));
    looks(`${locale}: again (${what})`, c.html, true);
    plainHtml(`${locale}: again (${what})`, c.html);
  }
  const m = workConfirmEmail({ ...WORK, locale });
  const links = ['https://familiarstrangers.org/app/#/work-email/' + WORK.token, 'https://familiarstrangers.org/app/email.html?stop=' + WORK.stop_all_token];
  check(`${locale}: work confirm: links, From, To and headers, as before`, same(hrefs(m), links) && same(urls(m), links) && m.from === HELLO && m.to === WORK.email
    && same(m.headers, { 'List-Unsubscribe': `<https://wbxeqxogzdcguwahoqnp.supabase.co/functions/v1/email-stop?t=${WORK.stop_all_token}>`, 'List-Unsubscribe-Post': 'List-Unsubscribe=One-Click' }), JSON.stringify([hrefs(m), urls(m), m.headers]));
  looks(`${locale}: work confirm`, m.html, true);
  plainHtml(`${locale}: work confirm`, m.html);
  plainHtml(`${locale}: invite`, inviteEmail({ ...base, locale }).html);
  plainHtml(`${locale}: guest invite`, guestInviteEmail({ ...gbase, locale }).html);
}
{
  const t = thanksEmail({ signup_id: 'x', email: 'tim@example.invalid', first_name: 'Tim' });
  check('thanks: no links, From, To and no headers, as before', same(hrefs(t), []) && same(urls(t), []) && t.from === HELLO && t.to === 'tim@example.invalid' && same(Object.keys(t), ['from', 'to', 'subject', 'html', 'text']));
  looks('thanks', t.html, false);
  plainHtml('thanks', t.html);
  // the words, in order, as the design's wording.md has them
  const words = {
    thanks: [t, 'Thanks for joining Familiar Strangers', ['Hi Tim,', 'Thanks for joining Familiar Strangers. Please add us to your address book, so our emails reach your inbox.', 'I’ll be in touch soon with something new to share.', 'Tim',
      'You got this because you joined the list at familiarstrangers.org. Didn’t join? Reply to this email and we’ll take you off.', POST]],
    again: [confirmEmail({ ...LOUD, locale: 'en' }), 'Get Loud Cousins’ invites again?', ['Get Loud Cousins’ invites again?', 'Someone asked to turn their invites back on for this address. Tap below and they’ll start again.', 'Yes, send me their invites',
      'Wasn’t you? Ignore this email and nothing changes.', POST]],
    'work confirm': [workConfirmEmail({ ...WORK, locale: 'en' }), 'Confirm your work email', ['Confirm your work email', 'This address was added as a work email on Familiar Strangers. To confirm, open the link below while you’re signed into the app.', 'Confirm this work email',
      'The link works once, for 7 days.', 'Wasn’t you? Ignore this email and nothing changes.', 'You got this because this address was typed into Familiar Strangers.', 'Stop all emails from Familiar Strangers to this address', POST]],
  };
  for (const [name, [m, subject, lines]] of Object.entries(words)) {
    check(`${name}: the drawn subject and words, in order`, m.subject === subject && same(seen(m.html), ['FAMILIAR STRANGERS', ...lines]), JSON.stringify(seen(m.html)));
    const text = m.text.split('\n').filter(x => x && x !== '--').map(x => x.replace(/: https:\/\/\S+$/, ''));
    check(`${name}: plain text says the same`, same(text, lines), JSON.stringify(text));
  }
}

// ticket 72: the emails Tim pastes into Supabase Auth (supabase/BY_HAND.md, "Auth settings")
const PASTE = {
  'email-invite.html': { template: 'Invite user', subject: 'You’re in', vars: ['{{ .Data.first_name }}', '{{ .ConfirmationURL }}'], lines: ['Hi {{ .Data.first_name }},', 'You’re in. Tap below to sign in to the Familiar Strangers app and make your card.', 'Sign in',
    'Take a minute to fill out your profile and add a photo. It’s what people see when they scan your card, it helps them recognise you at events.',
    // the drawing's middle sentence, about being found by email or handle, waits for new-look 35 part 2b
    'To start with, you won’t come up when other members search. If you’d like anyone on the app to find you by your name, where you work or what you do, turn on “Let other members find me in search” in your profile.', 'See you soon,', 'Tim', POST] },
  'email-signin.html': { template: 'Magic Link', subject: 'Your sign-in link', vars: ['{{ .ConfirmationURL }}', '{{ .Token }}'], lines: ['Hi,', 'Tap below to sign in, or type the code into the app.', 'Sign in', '{{ .Token }}',
    // no name: an account made from the app's own sign-in form has none. The hour and the other-browser line are kept from the text live on 27 Dec
    'Use one or the other, since each email only works once. The link and code expire in an hour.', 'Signing in on a different browser or a private window? Type the code instead of tapping the button.', 'Wasn’t you? Ignore this email and nothing changes.', POST] },
  'email-change.html': { template: 'Change Email Address', subject: 'Confirm your new sign-in email', vars: ['{{ .ConfirmationURL }}', '{{ .NewEmail }}'], lines: ['Confirm your new sign-in email', 'You asked to sign in to Familiar Strangers with {{ .NewEmail }} from now on. Tap below to confirm.', 'Confirm this email',
    'Wasn’t you? Ignore this email and nothing changes.', POST] },
  // the words live on production on 27 Dec, kept (Tim: "the text is ok"); only the look is ours
  'email-confirm.html': { template: 'Confirm signup', subject: 'Confirm your email address', vars: ['{{ .ConfirmationURL }}'], lines: ['Confirm your email address', 'Follow the link below to confirm this email address and finish signing up.', 'Confirm email address', POST] },
};
for (const [file, want] of Object.entries(PASTE)) {
  const url = new URL('../supabase/' + file, import.meta.url);
  const html = existsSync(url) ? readFileSync(url, 'utf8') : '';
  check(`${file}: exists`, html !== '');
  const comment = html.match(/^<!--([\s\S]*?)-->/)?.[1] || '';
  check(`${file}: starts with its template and subject, and no template code in that comment`, comment.includes(want.template) && comment.includes(`Subject: ${want.subject}`) && !comment.includes('{{'), comment);
  // exactly these, so a mistyped variable (which Supabase would refuse or send blank) is caught
  check(`${file}: its template variables`, same([...new Set(html.match(/\{\{.*?\}\}/g) || [])].sort(), [...want.vars].sort()), JSON.stringify(html.match(/\{\{.*?\}\}/g)));
  check(`${file}: the button is the only link, to the confirmation address`, same(hrefs({ html }), ['{{ .ConfirmationURL }}']));
  check(`${file}: the drawn words, in order, with the postal address`, same(seen(html), ['FAMILIAR STRANGERS', ...want.lines]), JSON.stringify(seen(html)));
  check(`${file}: no @handle`, !html.includes('@handle'));
  looks(file, html, true);
  plainHtml(file, html);
}

// the webhook's signature check, the Svix way
const secretBytes = Buffer.from('a-test-secret-that-is-long-enough');
const secret = 'whsec_' + secretBytes.toString('base64');
const now = 1796500000, id = 'msg_1', body = '{"type":"email.opened","data":{"email_id":"e1"}}';
const sig = createHmac('sha256', secretBytes).update(`${id}.${now}.${body}`).digest('base64');
check('signature: a real one passes', await verify(secret, id, String(now), body, 'v1,' + sig, now));
check('signature: one of several passes', await verify(secret, id, String(now), body, 'v1,AAAA v1,' + sig, now));
check('signature: changed body fails', !(await verify(secret, id, String(now), body + ' ', 'v1,' + sig, now)));
check('signature: old timestamp fails', !(await verify(secret, id, String(now), body, 'v1,' + sig, now + 600)));
check('signature: missing fails', !(await verify(secret, id, String(now), body, '', now)));

// a hold, a closed account and a reply to a report (new-look 58 part 4): the English word for word as the designer wrote it
// (31 Dec), and the same shape in the other two. EMAILS_TO=<folder> keeps each as HTML.
const TYPED = 'Thanks <b>Ana</b> & co.\n\nWe’ve looked into it.', T = '[typed]', B = '[button]', APP_LINK = 'https://familiarstrangers.org/app/', KEEP = process.env.EMAILS_TO;
const DRAWN = {
  account_on_hold: ['Your Familiar Strangers account is on hold', 'You can’t use Familiar Strangers for now. Nothing’s been deleted.', T, 'If you’d like to respond, reply to this email and we will take your response into consideration.'],
  account_off_hold: ['Your Familiar Strangers account is off hold', 'You can use Familiar Strangers again, and your card works again.', B, 'Any questions, reply to this email.'],
  account_hold_ended: ['Your Familiar Strangers account is off hold', 'The hold on this email has ended, so you can use Familiar Strangers now.', B, 'Any questions, reply to this email.'],
  account_closed: ['Your Familiar Strangers account has been closed', 'We’ve closed your account, and it can’t be reopened. Your profile, card and contacts have been deleted. Anything you posted on a board stays, without your name on it.', 'If you think this is a mistake, reply to this email and we’ll read it.'],
  report_reply: ['A message from Familiar Strangers', T, 'Reply to this email to write to us.'],
};
const HI = { en: ['Hi Kit,', 'Hi,'], ja: ['Kitさん', 'こんにちは'], 'es-419': ['Hola, Kit:', 'Hola:'] }, OPENS = { en: 'Open Familiar Strangers', ja: 'Familiar Strangersを開く', 'es-419': 'Abrir Familiar Strangers' };
const typedLines = ['Thanks <b>Ana</b> & co.', 'We’ve looked into it.'], shown = e => seen(e.html).map(x => x.replace(/&lt;/g, '<').replace(/&gt;/g, '>'));
if (KEEP) mkdirSync(KEEP, { recursive: true });
for (const locale of ['en', 'ja', 'es-419']) for (const [kind, [subject, ...lines]] of Object.entries(DRAWN)) {
  const says = lines.includes(T), button = lines.includes(B), row = { id: 'x', kind, email: 'a@example.invalid', locale, message: says ? TYPED : null, first_name: 'Kit' };
  const e = accountEmail(row), at = `${locale}: ${kind}`, own = ACCOUNT_WORDS[locale][kind];
  const say = locale === 'en' ? lines : own.lines.map((x, i) => [T, B].includes(lines[i]) ? lines[i] : x), sub = locale === 'en' ? subject : own.subject;
  check(`${at}: from us, to them, replies to support, nothing else`, e.from === HELLO && e.to === 'a@example.invalid' && e.reply_to === 'support@familiarstrangers.org' && same(Object.keys(e), ['from', 'to', 'reply_to', 'subject', 'html', 'text']));
  check(`${at}: its subject`, e.subject === sub && !/Kit|Ana|report|報告/i.test(e.subject), e.subject);
  check(`${at}: the lines, in order`, own.lines.length === lines.length && same(shown(e), ['FAMILIAR STRANGERS', HI[locale][0], ...say.flatMap(x => x === T ? typedLines : x === B ? [OPENS[locale]] : [x]), 'Familiar Strangers', POST]), JSON.stringify(shown(e)));
  check(`${at}: the plain text says the same`, e.text === [HI[locale][0], ...say.map(x => x === T ? TYPED : x === B ? `${OPENS[locale]}: ${APP_LINK}` : x), 'Familiar Strangers'].join('\n\n') + '\n\n--\n' + POST, e.text);
  check(`${at}: ${button ? 'one link, to the app' : 'no link'}, and what was typed isn’t code`, same(hrefs(e), button ? [APP_LINK] : []) && same(urls(e), button ? [APP_LINK] : []) && !e.html.includes('<b>'), JSON.stringify(hrefs(e)));
  if (locale !== 'en') check(`${at}: not in English`, own.subject !== subject && own.lines.every((x, i) => [T, B].includes(lines[i]) || x !== lines[i]));
  looks(at, e.html, button); plainHtml(at, e.html);
  // no name: a database that doesn't give one, null, nothing; more than one word: the first, as the other emails
  for (const [what, first] of [['no key', undefined], ['null', null], ['nothing', ''], ['spaces', '  ']]) { const { first_name, ...rest } = row, n = accountEmail(first === undefined ? rest : { ...row, first_name: first }); check(`${at}: no name (${what}): greeted without one`, n.html === e.html.replace(esc4(HI[locale][0]), HI[locale][1]) && n.text.startsWith(HI[locale][1] + '\n') && !/undefined|null/.test(n.html + n.text), n.text.slice(0, 40)); }
  if (KEEP) writeFileSync(`${KEEP}/${locale}-${kind}.html`, `<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>${esc4(e.subject)}</title>${accountEmail({ ...row, message: says ? (kind === 'report_reply' ? 'Thanks for telling us.\n\nWe’ve looked into it.' : 'You sent rude replies to people on the SYNC board after they asked you to stop.') : null, first_name: kind === 'report_reply' ? 'Ana' : 'Kit' }).html}`);
}
check('account emails: a name of two words, or one that isn’t only a name', accountEmail({ id: 'x', kind: 'account_closed', email: 'a', locale: 'en', message: null, first_name: 'Mary Ann' }).text.startsWith('Hi Mary,') && !accountEmail({ id: 'x', kind: 'account_closed', email: 'a', locale: 'en', message: null, first_name: '<i>K' }).html.includes('<i>'));
for (const locale of ['xx', null]) { const e = accountEmail({ id: 'x', kind: 'account_closed', email: 'a', locale, message: null, first_name: 'Kit' }); check(`account emails: an unknown language (${locale}) is English`, e.subject === DRAWN.account_closed[0] && e.text.startsWith('Hi Kit,')); }
for (const kind of ['report_reply', 'account_on_hold', 'something_else']) for (const message of [null, '  ']) { let threw = false; try { accountEmail({ id: 'x', kind, email: 'a', locale: 'en', message }); } catch { threw = true; } check(`account emails: ${kind} with no words (${JSON.stringify(message)}) isn't an email`, threw); }

// News wire (W5a): the approval email and the claim confirm email
const WF = 'Familiar Strangers <wire@wire.familiarstrangers.org>';
const ap = approvalEmail({ sender_id: '44444444-4444-4444-8444-444444444444', address: 'news@northside.test', name: 'Northside <Records>', title: 'Night "Bus"', token: 'a'.repeat(64) }, WF);
check('wire approval: from the wire, replies to support', ap.from === WF && ap.reply_to === 'support@familiarstrangers.org' && ap.to === 'news@northside.test');
check('wire approval: subject and claim link', ap.subject === 'Your promo is on the News wire' && ap.html.includes('/app/claim.html?s=44444444-4444-4444-8444-444444444444&amp;k=' + 'a'.repeat(64))
  && ap.text.includes('/app/claim.html?s=44444444-4444-4444-8444-444444444444&k=' + 'a'.repeat(64)));
check('wire approval: names escaped, terms and postal address', ap.html.includes('Northside &lt;Records&gt;') && !ap.html.includes('<Records>') && ap.html.includes('sender terms') && ap.html.includes('64 Taniwha Street'));
const cm = claimEmail({ claim_id: 'c1', address: 'news@northside.test', business: 'DISCO', claimant: 'Sam <b>Rivera</b>', token: 'b'.repeat(64), locale: 'en' }, WF);
check('wire claim: confirm link and who asked', cm.html.includes('/app/claim.html?t=' + 'b'.repeat(64)) && cm.text.includes('DISCO') && !cm.html.includes('<b>Rivera'), cm.text.slice(0, 200));
check('wire claim: from the wire, replies to support', cm.from === WF && cm.reply_to === 'support@familiarstrangers.org');
writeFileSync('/tmp/k/wire_approval_email.html', ap.html); writeFileSync('/tmp/k/wire_claim_email.html', cm.html);

console.log('errors:', JSON.stringify(errs));
process.exit(errs.length ? 1 : 0);
