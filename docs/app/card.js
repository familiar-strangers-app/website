// What someone sees after scanning a member's QR code. Works without signing in.
import { sb, h, CHANNELS, channelLink, fullName, downloadVcard, safeUrl, savePendingCard, isGone, forgetGoneSession, untilLoaded, loadQR } from './lib.js?v=20261227005253';
import { t, loadLocale, pickLocale } from './i18n.js?v=20261227005253';
import { pubHeader } from './pubhead.js?v=20261227005253';
import { avatar, logoBox } from './media.js?v=20261227005253';
import { read } from './db.js?v=20261227005253';
import { noteJoinLink } from './doors.js?v=20261227005253';

const root = document.getElementById('app');
const params = new URLSearchParams(location.search);
const handle = params.get('h') || '';
const token = params.get('k') || '';
const face = /^[0-9a-f-]{36}$/i.test(params.get('f') || '') ? params.get('f') : null;
// Which share this link came from. Never needed to find the card.
const tag = /^[a-z0-9]{8,16}$/.test(params.get('t') || '') ? params.get('t') : null;

// The language file, through db.js. If it can't be loaded: "Couldn't connect" with Try again, in the chosen language
// (never a page of raw keys, never a dead link), until it can.
const words = code => untilLoaded(() => loadLocale(code),
  el => root.replaceChildren(el ? h('main', { class: 'wrap' }, el) : h('p', { class: 'boot' }, '…')));

// The phone and the desktop word a few things their own way; the stylesheet shows one of the two
const twoWays = (phone, desk) => [h('span', { class: 'onphone', text: phone }), h('span', { class: 'ondesk', text: desk })];

let card = null, loadFailed = false;
let session = null;

function show() {
  const top = pubHeader(async code => { await words(code); show(); });
  if (!card && loadFailed) {
    root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'public.load_failed' }),
      h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => location.reload() })))));
    return;
  }
  if (!card) {
    root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'public.not_found' }))));
    return;
  }
  const status = h('p', { class: 'typed', role: 'status' });
  const chans = CHANNELS.filter(k => card.channels && card.channels[k]).map(k => {
    const v = card.channels[k], link = channelLink(k, v);
    return h('span', { class: 'chip' }, t('channel.' + k) + ': ', link ? h('a', { href: link, target: '_blank', rel: 'noopener', text: v }) : v);
  });

  // signed in, but the profile isn't saved yet (open_card says member: false): they can't connect until it is, so the
  // card waits for them like it does for someone signed out, and the app connects them once the profile is saved
  const noProfile = !!session && card.member === false;
  const add = h('button', { class: 'btn', onclick: async () => {
    if (!session || noProfile) {
      savePendingCard(handle, token, face, tag, session && session.user.id);   // kept while signed in: only for this person
      location.href = './';
      return;
    }
    add.disabled = true;
    const args = { p_handle: handle, p_token: token, p_face: face, p_tag: tag };
    let { error } = await sb.rpc('connect_by_card', args);
    if (error && !/own card/.test(error.message || '')) { await new Promise(r => setTimeout(r, 1200)); ({ error } = await sb.rpc('connect_by_card', args)); }
    add.disabled = false;
    if (error) { status.textContent = /own card/.test(error.message) ? t('public.own_card') : t('common.error'); return; }
    status.textContent = t('public.added');
    add.remove();
  } }, noProfile ? t('public.profile_to_add', { name: card.first_name }) : session ? t('public.add') : t('public.signin_to_add', { name: card.first_name }));

  // The card's own QR, so someone can scan it off this screen. Loaded on its own: if it can't load, the card still works.
  const qrBox = h('div', { class: 'pubqr' }), shown = card.first_name || card.handle;
  loadQR().then(QR => {
    const canvas = h('canvas', { class: 'qr', role: 'img', 'aria-label': 'QR' });
    const u = new URL(location.href); u.hash = '';
    QR.toCanvas(canvas, u.toString(), { width: 220, margin: 1, color: { dark: '#111111', light: '#ffffff' } });
    qrBox.replaceChildren(canvas, h('p', {}, twoWays(t('public.scan_here', { name: shown }), t('public.scan_laptop', { name: shown }))));
  }).catch(() => qrBox.remove());

  const place = [card.face ? null : card.company, card.city].filter(Boolean).join(' · ');
  root.replaceChildren(top, h('main', { class: 'wrap pubwrap cardwrap' }, h('section', { class: 'card pinned pub' }, h('div', { class: 'pubmain' },
    card.avatar_path ? avatar(card, 'xl') : null,
    h('h1', { class: 'name', text: fullName(card) }),
    card.aka ? h('p', { class: 'aka', text: t('profile.aka_line', { name: card.aka }) }) : null,
    h('p', { class: 'handle', text: '@' + card.handle }),
    card.roles ? h('p', { text: card.roles }) : null,
    h('div', { class: 'whereline' },
      card.face && card.face.name ? h('p', { class: 'faceline' }, logoBox(card.face.logo_path, card.face.name), h('strong', { text: card.face.name })) : null,
      place ? h('p', { class: 'hint', text: place }) : null),
    card.face && card.face.description ? h('p', { class: 'hint', text: card.face.description }) : null,
    card.email ? h('p', {}, h('a', { href: 'mailto:' + card.email, text: card.email })) : null,
    card.work_email ? h('p', {}, h('a', { href: 'mailto:' + card.work_email, text: card.work_email })) : null,
    chans.length ? h('p', { class: 'chans' }, chans) : null,
    safeUrl(card.linkedin) ? h('p', {}, h('a', { href: safeUrl(card.linkedin), target: '_blank', rel: 'noopener', text: 'LinkedIn' })) : null,
    card.via ? h('p', { class: 'via', text: t('public.introduced_by', { name: fullName(card.via) }) }) : null,
    h('div', { class: 'btns' }, add,
      h('button', { class: 'btn ghost', onclick: () => downloadVcard(card) }, twoWays(t('public.save_phone'), t('public.save_contact')))),
    status,
    session ? null : h('p', { class: 'hint joinline' }, t('public.not_member') + ' ', h('a', { href: joinHref(), i18n: 'public.join' }))), qrBox)));
}
const joinHref = () => '../join.html?i=' + encodeURIComponent(card.handle) + (token ? '&k=' + encodeURIComponent(token) : '') + (tag ? '&t=' + tag : '');

(async function () {
  await words(pickLocale());
  const { data } = await sb.auth.getSession();
  session = data.session;
  if (handle && /^[0-9a-f-]{36}$/i.test(token)) {
    // open_card is public_card plus counting the open. Through db.js, so a slow or dropped connection is tried again
    // and never looks like a dead link: only an answer with no card says the card doesn't work.
    const ask = s => sb.rpc('open_card', { p_handle: handle, p_token: token, p_face: face, p_tag: tag }).abortSignal(s);
    let r = await read(ask);
    // a sign-in left from a deleted account: forget it here and open the card as a stranger
    if (r.state === 'refused' && isGone(r.error) && session) { await forgetGoneSession(); session = null; r = await read(ask); }
    if (r.state === 'answered') card = r.data || null; else loadFailed = true;
  }
  // signed out: this card is a door, noted as its own Join link would note it, the single credit too (ticket 45)
  if (!session && card) noteJoinLink(joinHref());
  show();
})();
