// The pages links in our emails open, signed out (design chat's email row):
//   ?stop=<token>     one click from "Stop invites from …": stops them and says so, with "Get their invites again".
//                     For someone not on the app (a guest invite) it's final: one sender, or every email from us.
//                     From an event reminder: reminders off, and a link to Settings to turn them back on.
//   ?t=<token>        "Choose what you hear": that sender's switches and "All emails" only, never the full list
//                     (emails get forwarded). Off is at once; back on sends a confirm email first.
//   ?confirm=<token>  the link in that confirm email
// Every load retries, so a slow connection never looks like a dead link.
import { sb, h } from './lib.js?v=20261227005253';
import { t, setLocale, pickLocale, locale } from './i18n.js?v=20261227005253';
import { pubHeader, withNode } from './pubhead.js?v=20261227005253';

const root = document.getElementById('app');
const q = new URLSearchParams(location.search);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const tok = k => { const v = (q.get(k) || '').trim().toLowerCase(); return UUID.test(v) ? v : null; };
const mode = tok('stop') ? 'stop' : tok('t') ? 'choices' : tok('confirm') ? 'confirm' : null;
const token = mode === 'stop' ? tok('stop') : mode === 'choices' ? tok('t') : mode === 'confirm' ? tok('confirm') : null;

const page = (...kids) => root.replaceChildren(pubHeader(async code => { await setLocale(code); run(); }),
  h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card pinned emailpage' }, ...kids)));
// "Box Brats’ invites", "Jo’s invites": English only, other languages say it with their own words around the name
const whose = name => locale() !== 'en' ? name : name + (/s$/i.test(name) ? '’' : '’s');

async function call(fn, args) {
  for (let i = 0; i < 3; i++) {
    const { data, error } = await sb.rpc(fn, args);
    if (!error) return { data };
    await new Promise(r => setTimeout(r, 800 * (i + 1)));
  }
  return { failed: true };
}
const failed = () => page(h('p', { i18n: 'emailpage.load_failed' }),
  h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => { root.replaceChildren(h('p', { class: 'boot' }, '…')); run(); } })));
const deadLink = () => page(h('h1', { i18n: 'emailpage.dead_heading' }), h('p', { i18n: 'emailpage.dead' }),
  h('p', {}, h('a', { href: './', i18n: 'emailpage.sign_in_all' })));

// "Back on" from outside the app always goes through a confirm email; say which of three things happened
const confirmNote = status => t(status === 'already_sent' ? 'emailpage.confirm_already' : status === 'too_many' ? 'emailpage.confirm_too_many' : 'emailpage.confirm_sent');

async function stopPage() {
  const r = await call('email_stop', { p_token: token });
  if (r.failed) return failed();
  if (!r.data || !r.data.ok) return deadLink();
  const sender = r.data.sender || '';
  // someone who isn't on the app (an email invite from a member's contacts): no settings to choose, just say what stopped
  if (r.data.guest) return page(h('h1', { i18n: 'emailpage.done' }),
    h('p', { text: r.data.all ? t('guest.stopped_all') : t('guest.stopped_one', { sender }) }),
    h('p', { class: 'hint', i18n: 'guest.stop_mistake' }));
  // the link in an event reminder: reminders are off; back on is in Settings (no sender, so no choices page)
  if (r.data.kind === 'reminders') return page(h('h1', { i18n: 'emailpage.done' }),
    h('p', { i18n: 'emailpage.stopped_reminders' }),
    h('p', { class: 'hint' }, h('a', { href: './#/settings/emails', i18n: 'emailpage.reminders_back' })));
  stopped(sender);
}
// A member's own stop: what stopped, and the two ways on
function stopped(sender) {
  const note = h('p', { role: 'status' });
  const again = h('button', { type: 'button', class: 'btn ghost', i18n: 'emailpage.get_again', onclick: async () => {
    again.disabled = true;
    const res = await call('email_choice_set', { p_token: token, p_what: 'invites', p_on: true });
    if (res.failed || !res.data || !res.data.ok) { again.disabled = false; note.textContent = t('emailpage.load_failed'); return; }
    if (res.data.status === 'already_sent' || res.data.status === 'too_many') { again.hidden = true; note.textContent = confirmNote(res.data.status); return; }
    checkEmail(sender);
  } });
  page(h('h1', { text: t('emailpage.stopped', { sender }) }),
    h('p', { i18n: 'emailpage.still_hear' }),
    h('div', { class: 'btns' }, again, h('a', { class: 'btn ghost', href: 'email.html?t=' + token, i18n: 'emailpage.choices_heading' })), note,
    // a member's link (a guest's returned before this): the stop is done; a holiday instead is in Settings (batch 3)
    h('p', { class: 'hint holidayinstead' }, h('a', { href: './#/settings/emails', i18n: 'emailpage.holiday_instead' })));
}
// The confirm email is on its way. Nothing is back on until its link is pressed, so "Never mind" has nothing to undo.
function checkEmail(sender) {
  const head = h('h1', { tabindex: '-1', i18n: 'emailpage.check_heading' });
  page(head, h('p', { role: 'status', text: t('emailpage.check_body', { whose: whose(sender) }) }),
    h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn ghost', i18n: 'emailpage.never_mind', onclick: () => stopped(sender) })));
  head.focus();
}

async function choicesPage() {
  const r = await call('email_choices', { p_token: token });
  if (r.failed) return failed();
  const d = r.data;
  if (!d || !d.ok) return deadLink();
  const note = h('p', { role: 'status' });
  const row = (label, sub, on, what) => {
    const box = h('input', { type: 'checkbox', role: 'switch', checked: !!on });
    box.onchange = async () => {
      const want = box.checked;
      box.disabled = true;
      const res = await call('email_choice_set', { p_token: token, p_what: what, p_on: want });
      box.disabled = false;
      if (res.failed || !res.data || !res.data.ok) { box.checked = !want; note.textContent = t('emailpage.load_failed'); return; }
      // off is at once; on waits for the confirm email, so the switch stays off until then
      if (want) { box.checked = false; note.textContent = confirmNote(res.data.status); }
      else note.textContent = t('emailpage.saved_off');
    };
    return h('label', { class: 'switchrow' }, h('span', { class: 'swlabel' }, label, sub ? h('span', { class: 'hint', text: sub }) : null), box, h('span', { class: 'sw', 'aria-hidden': 'true' }));
  };
  page(h('h1', { i18n: 'emailpage.choices_heading' }),
    d.email ? h('p', { class: 'hint', text: t('emailpage.for', { email: d.email }) }) : null,
    h('h2', { text: t('emailpage.from', { sender: d.sender || '' }) }),
    row(t('hear.invites'), null, d.invites, 'invites'),
    d.follows ? row(t('hear.news'), null, d.news, 'news') : null,
    h('h2', { i18n: 'emailpage.everything' }),
    row(t('emailpage.all_emails'), t('emailpage.all_hint'), d.all, 'all'),
    note,
    h('p', { class: 'hint', i18n: 'emailpage.back_on_hint' }),
    h('p', { class: 'hint' }, withNode('emailpage.break_line', 'signin', h('a', { href: './#/settings/emails', i18n: 'signin.heading' }))),
    h('p', { class: 'hint' }, h('a', { href: './#/settings/emails', i18n: 'emailpage.sign_in_all' })));
}

async function confirmPage() {
  const r = await call('email_confirm', { p_token: token });
  if (r.failed) return failed();
  if (!r.data || !r.data.ok) return page(h('h1', { i18n: 'emailpage.dead_heading' }), h('p', { i18n: 'emailpage.confirm_expired' }),
    h('p', {}, h('a', { href: './#/settings/emails', i18n: 'emailpage.sign_in_all' })));
  const what = r.data.what, sender = r.data.sender || '';
  page(h('h1', { i18n: 'emailpage.done' }),
    h('p', { text: what === 'all' ? t('emailpage.back_all') : what === 'news' ? t('emailpage.back_news', { sender }) : t('emailpage.back_invites', { sender }) }),
    h('p', { class: 'hint' }, h('a', { href: './#/settings/emails', i18n: 'emailpage.sign_in_all' })));
}

function run() {
  document.title = t('emailpage.title') + ' · Familiar Strangers';
  if (!mode) return deadLink();
  return mode === 'stop' ? stopPage() : mode === 'choices' ? choicesPage() : confirmPage();
}

(async function () {
  await setLocale(pickLocale());
  run();
})();
