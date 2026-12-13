// Renders the invite and confirm emails in every language and checks the webhook's signature check,
// without sending anything. Run: node --experimental-strip-types tools/emails_check.mjs
// Writes the English invite and confirm to /tmp/k/ so they can be looked at in a browser.
import { inviteEmail, guestInviteEmail, confirmEmail, thanksEmail, coverReminderEmail, workConfirmEmail, WORDS, WORK_WORDS } from '../supabase/functions/emails/template.ts';
import { verify } from '../supabase/functions/resend-webhook/verify.ts';
import { approvalEmail, claimEmail } from '../supabase/functions/emails/wire_template.ts';
import { createHmac } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';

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

// News wire (W5c): the reminder to pick Monday's cover, to admins
const cv = coverReminderEmail({ week: '2026-12-14', kind: 'saturday', profile_id: 'x', email: 'tim@example.invalid', first_name: 'Tim', deadline: '2026-12-13T11:00:00Z' });
check('cover: from hello@, to the admin', cv.from === 'Familiar Strangers <hello@familiarstrangers.org>' && cv.to === 'tim@example.invalid', cv.from);
check('cover: Saturday subject, then a last call on Sunday', cv.subject === 'Pick Monday’s News wire cover'
  && coverReminderEmail({ week: '2026-12-14', kind: 'sunday', profile_id: 'x', email: 'x', first_name: null, deadline: '' }).subject.startsWith('Last call'));
check('cover: links to Admin → This week\'s cover', cv.html.includes('https://familiarstrangers.org/app/#/admin/wire/cover') && cv.text.includes('/app/#/admin/wire/cover'));
check('cover: says what happens if nothing is picked', cv.text.includes('11:59 pm (Auckland)') && cv.text.includes('most people were into'));
check('cover: a name can\'t inject HTML', !coverReminderEmail({ week: 'w', kind: 'saturday', profile_id: 'x', email: 'x', first_name: '<b>Eve', deadline: '' }).html.includes('<b>Eve'));
writeFileSync('/tmp/k/email_cover.html', cv.html);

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
