// The link in the claim confirm email (W5a): /app/claim.html?t=<token>. Whoever reads the inbox the promos came from
// opens it, signed in or not. Nothing happens until they press Confirm, so a mail scanner opening the link can't
// confirm a claim. Each link works once and lasts 7 days. Loads retry, so a slow connection never looks like a dead link.
import { sb, h } from './lib.js?v=20261206215353';
import { t, setLocale, pickLocale, LOCALES, locale } from './i18n.js?v=20261206215353';

const root = document.getElementById('app');
const raw = (new URLSearchParams(location.search).get('t') || '').trim().toLowerCase();
const token = /^[0-9a-f]{64}$/.test(raw) ? raw : null;
let tried = false;   // a retry after a dropped answer may find the link already used: say so kindly

function langPicker() {
  return h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: async e => { await setLocale(e.target.value); run(); } },
    LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() }, l.label)));
}
const top = () => h('header', { class: 'top' }, h('a', { href: '../', class: 'dymo' }, t('app.title')), h('div', { class: 'tools' }, langPicker()));
const page = (...kids) => root.replaceChildren(top(), h('main', { class: 'wrap' }, h('section', { class: 'card pinned emailpage' }, ...kids)));

async function confirmIt() {
  for (let i = 0; i < 3; i++) {
    const { data, error } = await sb.rpc('wire_claim_confirm', { p_token: token });
    if (!error) return { data };
    tried = true;
    await new Promise(r => setTimeout(r, 800 * (i + 1)));
  }
  return { failed: true };
}

function dead() {
  page(h('h1', { i18n: 'claimpage.dead_heading' }), h('p', { class: 'typed', i18n: tried ? 'claimpage.dead_maybe' : 'claimpage.dead' }),
    h('p', { class: 'hint', i18n: 'claimpage.help' }));
}

function run() {
  document.title = t('claimpage.title') + ' · Familiar Strangers';
  if (!token) return dead();
  const btn = h('button', { class: 'btn', i18n: 'claimpage.confirm', onclick: async () => {
    btn.disabled = true;
    const r = await confirmIt();
    if (r.failed) { btn.disabled = false; note.textContent = t('emailpage.load_failed'); return; }
    if (!r.data || !r.data.ok) return dead();
    const st = r.data.status, business = r.data.business || '';
    page(h('h1', { i18n: 'claimpage.done_heading' }),
      h('p', { class: 'typed big', text: t(st === 'approved' ? 'claimpage.done_approved' : st === 'needs_admin' ? 'claimpage.done_needs_admin'
        : st === 'turned_down' ? 'claimpage.done_turned_down' : 'claimpage.done_waiting', { business }) }),
      h('p', { class: 'hint', i18n: 'claimpage.help' }));
  } });
  const note = h('p', { class: 'typed', role: 'status' });
  page(h('h1', { i18n: 'claimpage.heading' }), h('p', { class: 'typed', i18n: 'claimpage.intro' }),
    h('div', { class: 'btns' }, btn), note,
    h('p', { class: 'hint', i18n: 'claimpage.not_you' }));
}

(async function () {
  await setLocale(pickLocale());
  run();
})();
