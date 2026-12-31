// A business's public page: what someone sees after scanning its QR. Works without signing in.
import { sb, h, safeUrl, loadQR } from './lib.js?v=20270101090901';
import { t, setLocale, pickLocale, locale, formatDate } from './i18n.js?v=20270101090901';
import { pubHeader, withNode, dayParts, shortTime } from './pubhead.js?v=20270101090901';
import { logoBox } from './media.js?v=20270101090901';
import { youOnHold } from './scan.js?v=20270101090901';
import { noteDoor } from './doors.js?v=20270101090901';

const root = document.getElementById('app');
const handle = (new URLSearchParams(location.search).get('h') || '').replace(/^@/, '').trim();
let biz = null, loadFailed = false, session = null;

const hostOf = u => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch (e) { return u; } };
const titleOf = ev => (ev.translations?.[locale()]?.title) || ev.title;

// The next event: a date block, the title, and when and where in one line, in the event's own time zone
function nextEvent(ev) {
  let d = null, when = '';
  try { d = dayParts(ev.starts_at, ev.timezone); when = d.weekday + ' · ' + shortTime(ev.starts_at, ev.timezone); }
  catch (e) { d = null; when = formatDate(ev.starts_at, ev.timezone); }
  return [h('h2', { i18n: 'bizpage.next_event' }), h('a', { class: 'nextev', href: 'event.html?id=' + ev.id },
    d ? h('span', { class: 'pubdate' }, h('span', { class: 'mon', text: d.month }), h('span', { class: 'day', text: d.day })) : null,
    h('span', { class: 'evbody' }, h('strong', { text: titleOf(ev) }), h('span', { class: 'hint', text: [when, ev.venue, ev.city].filter(Boolean).join(' · ') })))];
}

function show() {
  const top = pubHeader(async code => { await setLocale(code); show(); });
  const msg = (key, retry) => root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: key }),
    retry ? h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => location.reload() })) : null)));
  if (!biz && loadFailed) return msg('bizpage.load_failed', true);
  if (!biz) return msg('biz.not_found');
  const inApp = './#/b/' + encodeURIComponent(biz.handle);
  const held = biz.on_hold === true;   // their own account is on hold (new-look 58 part 4): they only look
  const follow = held ? null : session
    ? h('a', { class: 'btn', href: inApp, i18n: 'bizpage.open_in_app' })
    : h('button', { class: 'btn', i18n: 'bizpage.signin_to_follow', onclick: () => {
        try { localStorage.setItem('fs_return', JSON.stringify({ to: '#/b/' + biz.handle, at: Date.now() })); } catch (e) {}
        location.href = './'; } });
  const ev = biz.next_event;
  const links = (biz.links || []).filter(l => safeUrl(l.url));
  // The page's own QR, so someone can scan it off this screen with another phone
  const qrBox = h('div', { class: 'pubqr' });
  loadQR().then(QR => {
    const canvas = h('canvas', { class: 'qr', role: 'img', 'aria-label': 'QR' });
    const u = new URL(location.href); u.hash = '';
    QR.toCanvas(canvas, u.toString(), { width: 220, margin: 1, color: { dark: '#111111', light: '#ffffff' } });
    qrBox.replaceChildren(canvas, h('p', { text: t('bizpage.scan_here', { name: biz.name }) }));
  }).catch(() => qrBox.remove());

  root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, held ? youOnHold('youhold.business') : null, h('section', { class: 'card pinned bizpub' },
    h('div', { class: 'bizhead' }, logoBox(biz.logo_path, biz.name, 'lg'), h('div', {},
      h('h1', { class: 'name', text: biz.name }),
      h('p', { class: 'hint', text: ['@' + biz.handle, biz.city, t('biz.followers', { count: biz.followers || 0 })].filter(Boolean).join(' · ') }),
      biz.parent ? h('p', { class: 'hint', text: t('bizpage.office_of', { name: biz.parent.name }) }) : null)),
    biz.description ? h('p', { class: 'pre about', text: biz.description }) : null,
    links.length ? h('p', {}, links.map((l, i) => [i ? ' · ' : null, h('a', { href: safeUrl(l.url), target: '_blank', rel: 'noopener', text: l.label || hostOf(l.url) })])) : null,
    ev ? nextEvent(ev) : null,
    follow ? h('div', { class: 'btns' }, follow) : null,
    session ? null : h('p', { class: 'hint joinline' }, withNode('bizpage.join_line', 'join', h('a', { href: '../join.html', i18n: 'evpage.join' }))),
    held ? null : qrBox)));   // its words are for someone who follows them
}

(async function () {
  await setLocale(pickLocale());
  const { data } = await sb.auth.getSession();
  session = data.session;
  if (/^[A-Za-z0-9_-]{2,40}$/.test(handle)) {
    // try up to three times, so a slow connection never looks like a missing page
    for (let i = 0; i < 3; i++) {
      const { data: b, error } = await sb.rpc('public_business', { p_handle: handle });
      if (!error) { biz = b || null; loadFailed = false; break; }
      loadFailed = true; await new Promise(r => setTimeout(r, 800 * (i + 1)));
    }
  }
  // signed out: this business page is a door, its handle as the link gave it (ticket 45)
  if (!session && biz) noteDoor({ b: handle });
  show();
})();
