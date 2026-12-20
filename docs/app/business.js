// A business's public page: what someone sees after scanning its QR. Works without signing in.
import { sb, h, safeUrl } from './lib.js?v=20261220161600';
import { t, setLocale, pickLocale, LOCALES, locale, formatDate } from './i18n.js?v=20261220161600';
import { logoBox } from './media.js?v=20261220161600';
import { noteDoor } from './doors.js?v=20261220161600';

const root = document.getElementById('app');
const handle = (new URLSearchParams(location.search).get('h') || '').replace(/^@/, '').trim();
let biz = null, loadFailed = false, session = null;

function langPicker() {
  return h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: async e => { await setLocale(e.target.value); show(); } },
    LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() }, l.label)));
}
const hostOf = u => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch (e) { return u; } };
const titleOf = ev => (ev.translations?.[locale()]?.title) || ev.title;

function show() {
  const top = h('header', { class: 'top' }, h('a', { href: '../', class: 'dymo' }, t('app.title')), h('div', { class: 'tools' }, langPicker()));
  const msg = (key, retry) => root.replaceChildren(top, h('main', { class: 'wrap' }, h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: key }),
    retry ? h('div', { class: 'btns center' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => location.reload() })) : null)));
  if (!biz && loadFailed) return msg('bizpage.load_failed', true);
  if (!biz) return msg('biz.not_found');
  const inApp = './#/b/' + encodeURIComponent(biz.handle);
  const follow = session
    ? h('a', { class: 'btn', href: inApp, i18n: 'bizpage.open_in_app' })
    : h('button', { class: 'btn', i18n: 'bizpage.signin_to_follow', onclick: () => {
        try { localStorage.setItem('fs_return', JSON.stringify({ to: '#/b/' + biz.handle, at: Date.now() })); } catch (e) {}
        location.href = './'; } });
  const ev = biz.next_event;
  const links = (biz.links || []).filter(l => safeUrl(l.url));
  // The page's own QR, so someone can scan it off this screen with another phone
  const qrBox = h('div', { class: 'pubqr' });
  import('https://esm.sh/qrcode@1.5.4').then(m => {
    const canvas = h('canvas', { class: 'qr', role: 'img', 'aria-label': 'QR' });
    const u = new URL(location.href); u.hash = '';
    m.default.toCanvas(canvas, u.toString(), { width: 220, margin: 1, color: { dark: '#111111', light: '#ffffff' } });
    qrBox.replaceChildren(canvas, h('p', { text: t('bizpage.scan_here', { name: biz.name }) }));
  }).catch(() => qrBox.remove());

  root.replaceChildren(top, h('main', { class: 'wrap' }, h('section', { class: 'card pinned center pub bizpub' }, h('div', { class: 'pubmain' },
    logoBox(biz.logo_path, biz.name, 'lg'),
    h('h1', { class: 'name', text: biz.name }),
    h('p', { class: 'handle', text: ['@' + biz.handle, biz.city, t('biz.followers', { count: biz.followers || 0 })].filter(Boolean).join(' · ') }),
    biz.parent ? h('p', { class: 'hint', text: t('bizpage.office_of', { name: biz.parent.name }) }) : null,
    biz.description ? h('p', { class: 'pre about', text: biz.description }) : null,
    links.length ? h('p', {}, links.map((l, i) => [i ? ' · ' : null, h('a', { href: safeUrl(l.url), target: '_blank', rel: 'noopener', text: l.label || hostOf(l.url) })])) : null,
    ev ? h('div', { class: 'nextev' }, h('p', { class: 'label', i18n: 'bizpage.next_event' }),
      h('p', {}, h('a', { href: 'event.html?id=' + ev.id }, h('strong', { text: titleOf(ev) }))),
      h('p', { class: 'hint', text: [formatDate(ev.starts_at, ev.timezone), ev.venue, ev.city].filter(Boolean).join(' · ') })) : null,
    h('div', { class: 'btns center' }, follow),
    session ? null : h('p', { class: 'hint' }, t('public.not_member') + ' ', h('a', { href: '../join.html', i18n: 'signin.join' }))), qrBox)));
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
