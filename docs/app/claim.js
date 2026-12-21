// The link in the claim confirm email (W5a): /app/claim.html?t=<token>. Whoever reads the inbox the promos came from
// opens it, signed in or not. Nothing happens until they press Confirm, so a mail scanner opening the link can't
// confirm a claim. Each link works once and lasts 7 days. Loads retry, so a slow connection never looks like a dead link.
// The approval email links here too: /app/claim.html?s=<sender>&k=<code>. Signed in, that goes straight to the claim
// page in the app. Signed out, it shows the promos waiting and lets the sender say "This isn't us" at once; claiming
// needs an account, so Sign in to claim brings them back to the claim page afterwards. Create your profile goes to the
// join form with the sender and newest promo (?ws=&wp=), so the sign-up records that the News wire brought them in.
// Joining is vetted, so someone new opens the email's link again once they're in (it lasts 30 days).
import { sb, h } from './lib.js?v=20261221103133';
import { t, setLocale, pickLocale, LOCALES, locale } from './i18n.js?v=20261221103133';
import { noteJoinLink } from './doors.js?v=20261221103133';

const root = document.getElementById('app');
const raw = (new URLSearchParams(location.search).get('t') || '').trim().toLowerCase();
const token = /^[0-9a-f]{64}$/.test(raw) ? raw : null;
const qs = new URLSearchParams(location.search);
const senderRaw = (qs.get('s') || '').trim().toLowerCase(), codeRaw = (qs.get('k') || '').trim().toLowerCase();
const sender = /^[0-9a-f-]{36}$/.test(senderRaw) ? senderRaw : null, code = /^[0-9a-f]{64}$/.test(codeRaw) ? codeRaw : null;
const isSenderLink = qs.has('s') || qs.has('k');
const appClaim = () => '#/wire/claim/' + sender + '/' + code;
let tried = false;   // a retry after a dropped answer may find the link already used: say so kindly

function langPicker() {
  return h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: async e => { await setLocale(e.target.value); isSenderLink ? showSender() : run(); } },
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

// ---------- the approval email's link, signed out ----------
let preview;   // undefined: not loaded; null: the link doesn't work
async function rpcRetry(name, args) {
  for (let i = 0; i < 3; i++) {
    const { data, error } = await sb.rpc(name, args);
    if (!error) return { data };
    if (/link expired/.test(error.message || '')) return { data: null, expired: true };
    await new Promise(r => setTimeout(r, 800 * (i + 1)));
  }
  return { failed: true };
}
function goSignIn(href) {
  try { localStorage.setItem('fs_return', JSON.stringify({ to: appClaim(), at: Date.now() })); } catch (e) {}
  location.href = href;
}
function senderDead() {
  page(h('h1', { i18n: 'claimpage.dead_heading' }), h('p', { class: 'typed', i18n: 'claimpage.sender_dead' }), h('p', { class: 'hint', i18n: 'claimpage.help' }));
}
async function loadPreview() {
  if (!sender || !code) return senderDead();
  page(h('p', { class: 'boot' }, '…'));
  const r = await rpcRetry('wire_claim_preview', { p_sender: sender, p_token: code });
  if (r.failed) return page(h('p', { class: 'typed', i18n: 'emailpage.load_failed' }),
    h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: loadPreview })));
  preview = r.data || null;
  showSender();
}
function showSender() {
  document.title = t('claimpage.title') + ' · Familiar Strangers';
  if (preview === undefined) return loadPreview();
  if (!preview) return senderDead();
  const d = preview, n = d.promos.length;
  // only signed out gets here with a preview: the News wire is a door, noted as Create your profile would note it (ticket 45)
  const joinHref = '../join.html?ws=' + sender + (n ? '&wp=' + d.promos[0].id : '');
  noteJoinLink(joinHref);
  const day = s => { try { return new Date(s).toLocaleDateString(locale(), { day: 'numeric', month: 'short', year: 'numeric' }); } catch (e) { return ''; } };
  const note = h('p', { class: 'typed', role: 'status' });
  const notUs = h('button', { type: 'button', class: 'btn small ghost', i18n: 'claim.not_us', onclick: async () => {
    if (!confirm(t('claim.not_us_confirm'))) return;
    notUs.disabled = true;
    const r = await rpcRetry('wire_claim_not_us', { p_sender: sender, p_token: code });
    if (r.failed) { notUs.disabled = false; note.textContent = t('emailpage.load_failed'); return; }
    if (r.expired) return senderDead();
    page(h('h1', { i18n: 'claim.not_us_done_h' }), h('p', { class: 'typed', i18n: 'claim.not_us_done' }), h('p', { class: 'hint', i18n: 'claimpage.help' }));
  } });
  page(h('h1', { text: t('claim.heading', { name: d.name }) }),
    h('p', { class: 'hint', text: [d.domain, d.address].filter(Boolean).join(' · ') }),
    d.claimed ? h('p', { class: 'typed', i18n: 'claimpage.sender_claimed' }) : null,
    h('h2', { text: n === 1 ? t('claim.promos_one') : t('claim.promos', { count: n }) }),
    n ? h('ul', { class: 'claimpromos' }, d.promos.map(p => h('li', {}, h('strong', { text: p.title || '—' }), p.published_at ? ' · ' + day(p.published_at) : ''))) : null,
    d.claimed ? null : h('p', { class: 'typed', i18n: 'claim.intro' }),
    d.claimed ? null : h('p', { class: 'typed', i18n: 'claimpage.sender_signin' }),
    d.claimed ? null : h('div', { class: 'btns' },
      h('button', { type: 'button', class: 'btn', i18n: 'claimpage.sender_signin_btn', onclick: () => goSignIn('./') }),
      h('a', { class: 'btn ghost', href: joinHref, i18n: 'claimpage.sender_join_btn' })),
    h('div', { class: 'claimnotus' }, h('h2', { i18n: 'claim.not_us_h' }), h('p', { class: 'hint', i18n: 'claim.not_us_hint' }), notUs), note,
    h('p', { class: 'hint', i18n: 'claimpage.help' }));
}

(async function () {
  await setLocale(pickLocale());
  if (isSenderLink) {
    let session = null;
    try { ({ data: { session } } = await sb.auth.getSession()); } catch (e) {}
    if (session && sender && code) { location.replace('./' + appClaim()); return; }
    return showSender();
  }
  run();
})();
