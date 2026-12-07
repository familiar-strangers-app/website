// An event's public page: what someone sees after scanning an event QR or opening a shared event link. Works without signing in.
// Strangers see the area only (venue and city); the street address is for people who've RSVPed. Members-only events
// show strangers a short version. Signed-in members go straight to the event in the app.
import { sb, h } from './lib.js?v=20261207185505';
import { t, setLocale, pickLocale, LOCALES, locale } from './i18n.js?v=20261207185505';
import { posterBlock, titleOf, descOf } from './poster.js?v=20261207185505';

const root = document.getElementById('app');
const id = (new URLSearchParams(location.search).get('id') || '').trim().toLowerCase();
const validId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id);
const pageUrl = () => new URL('event.html?id=' + id, location.href).href;
let ev = null, loadFailed = false;

function langPicker() {
  return h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: async e => { await setLocale(e.target.value); show(); } },
    LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() }, l.label)));
}
// "Hosted by {name}" with the name as a link, in any language
function withName(key, node) { const [a, b] = t(key, { name: '\u0000' }).split('\u0000'); return [a, node, b]; }
function calIcon() {
  const ns = 'http://www.w3.org/2000/svg', s = document.createElementNS(ns, 'svg');
  s.setAttribute('width', '18'); s.setAttribute('height', '18'); s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('aria-hidden', 'true');
  s.setAttribute('fill', 'none'); s.setAttribute('stroke', 'currentColor'); s.setAttribute('stroke-width', '2');
  const r = document.createElementNS(ns, 'rect'); [['x', 3], ['y', 5], ['width', 18], ['height', 16]].forEach(([k, v]) => r.setAttribute(k, v));
  const p = document.createElementNS(ns, 'path'); p.setAttribute('d', 'M3 10h18M8 3v4M16 3v4');
  s.append(r, p); return s;
}

// Start and end in the event's own time zone, as the in-app event page shows it
function whenText() {
  const tz = ev.timezone || undefined;
  const fmt = o => new Intl.DateTimeFormat(locale(), { timeZone: tz, ...o });
  try {
    const start = fmt({ weekday: 'long', day: 'numeric', month: 'long', hour: 'numeric', minute: '2-digit' }).format(new Date(ev.starts_at));
    if (!ev.ends_at) return start;
    const day = d => new Intl.DateTimeFormat('en-CA', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(d));
    const end = day(ev.ends_at) === day(ev.starts_at) ? fmt({ hour: 'numeric', minute: '2-digit' }).format(new Date(ev.ends_at))
      : fmt({ weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(new Date(ev.ends_at));
    return start + ' – ' + end;
  } catch (e) { return new Date(ev.starts_at).toLocaleString(); }
}

// Add to my calendar: an .ics file. The street address goes in only if this person is allowed to see it.
function icsFile() {
  const stamp = d => new Date(d).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
  const esc = s => String(s || '').replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/([,;])/g, '\\$1');
  const fold = line => { const out = []; let cur = '', n = 0;   // 75 bytes a line, never splitting a character
    for (const ch of line) { const b = new TextEncoder().encode(ch).length; if (n + b > 74) { out.push(cur); cur = ' '; n = 1; } cur += ch; n += b; }
    return out.concat(cur).join('\r\n'); };
  const end = ev.ends_at || new Date(new Date(ev.starts_at).getTime() + 3 * 3600e3).toISOString();
  const where = [ev.venue, ev.address, ev.city].filter(Boolean).join(', ');
  const about = [descOf(ev), pageUrl()].filter(Boolean).join('\n\n');
  const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Familiar Strangers//Events//EN', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH', 'BEGIN:VEVENT',
    'UID:' + ev.id + '@familiarstrangers.org', 'DTSTAMP:' + stamp(Date.now()), 'DTSTART:' + stamp(ev.starts_at), 'DTEND:' + stamp(end),
    'SUMMARY:' + esc(titleOf(ev)), where ? 'LOCATION:' + esc(where) : null, 'DESCRIPTION:' + esc(about), 'URL:' + pageUrl(),
    'END:VEVENT', 'END:VCALENDAR'].filter(Boolean).map(fold);
  return new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/calendar;charset=utf-8' });
}
function addToCalendar() {
  const a = h('a', { href: URL.createObjectURL(icsFile()), download: (titleOf(ev) || 'event').replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '').slice(0, 40) + '.ics' });
  document.body.append(a); a.click(); a.remove();
}
function signIn() {
  try { localStorage.setItem('fs_return', JSON.stringify({ to: '#/event/' + id, at: Date.now() })); } catch (e) {}
  location.href = './';
}

function show() {
  const top = h('header', { class: 'top' }, h('a', { href: '../', class: 'dymo' }, t('app.title')), h('div', { class: 'tools' }, langPicker()));
  const joinLine = () => { const [a, b] = t('evpage.join_line', { join: '\u0000' }).split('\u0000');
    return h('p', { class: 'hint joinline' }, a, h('a', { href: '../join.html' + (/^[0-9a-f-]{36}$/i.test(id || '') ? '?e=' + id : ''), i18n: 'evpage.join' }), b); };
  const msg = (key, retry) => root.replaceChildren(top, h('main', { class: 'wrap' }, h('section', { class: 'card pinned evpub-msg' }, h('p', { class: 'typed', i18n: key }),
    retry ? h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => { root.replaceChildren(h('p', { class: 'boot' }, '…')); load(); } })) : null,
    retry ? null : joinLine())));
  if (!ev && loadFailed) return msg('evpage.load_failed', true);
  if (!ev) return msg('evpage.removed');

  const short = ev.members_only && !ev.signed_in;          // members-only, seen by a stranger
  const ended = ev.cancelled || ev.over;
  const host = ev.host || {};
  const info = { ev, host, house: !!ev.house, url: pageUrl() };
  const section = h('section', { class: 'card pinned evpub' });
  const { el: posterEl, layout } = posterBlock(info, { onLayout: l => { section.dataset.layout = l; } });
  section.dataset.layout = layout;
  const hostNode = host.business && host.handle ? h('a', { href: 'business.html?h=' + encodeURIComponent(host.handle) }, h('strong', { text: host.name }))
    : h('strong', { text: host.name || '' });
  const place = [ev.venue, ev.city].filter(Boolean).join(', ');
  const desc = short ? null : descOf(ev);
  const details = h('div', { class: 'evdetails' },
    ev.cancelled ? h('p', { class: 'banner', i18n: 'evpage.cancelled' }) : ev.over ? h('p', { class: 'banner', i18n: 'evpage.finished' }) : null,
    h('p', { class: 'invited', i18n: 'events.invited' }),
    h('h1', { class: 'evtitle', text: titleOf(ev) }),
    h('p', { class: 'evwhen', text: whenText() }),
    ev.address ? h('p', { class: 'evwhere', text: [ev.venue, ev.address, ev.city].filter(Boolean).join(', ') })
      : [place ? h('p', { class: 'evwhere', text: place }) : null, ended ? null : h('p', { class: 'hint', i18n: 'evpage.address_after' })],
    host.name ? h('p', { class: 'evhost' }, withName('events.hosted_by', hostNode)) : null,
    short ? h('p', { class: 'typed', i18n: 'evpage.members_only' }) : null,
    desc ? h('p', { class: 'pre about', text: desc }) : null,
    ended ? null : h('div', { class: 'evbtns' },
      h('button', { class: 'btn', type: 'button', i18n: 'evpage.signin_rsvp', onclick: signIn }),
      short ? null : h('button', { class: 'btn ghost', type: 'button', onclick: addToCalendar }, calIcon(), h('span', { i18n: 'evpage.add_calendar' }))),
    joinLine());
  section.replaceChildren(posterEl, details);
  document.title = titleOf(ev) + ' · Familiar Strangers';
  root.replaceChildren(top, h('main', { class: 'wrap evwrap' }, section));
}

async function load() {
  ev = null; loadFailed = false;
  if (validId) {
    // try up to three times, so a slow connection never looks like a removed event
    for (let i = 0; i < 3; i++) {
      const { data, error } = await sb.rpc('public_event', { p_id: id });
      if (!error) { ev = data || null; loadFailed = false; break; }
      loadFailed = true; await new Promise(r => setTimeout(r, 800 * (i + 1)));
    }
  }
  show();
}

(async function () {
  await setLocale(pickLocale());
  let session = null;
  try { ({ data: { session } } = await sb.auth.getSession()); } catch (e) {}
  // from an invite email: mark the click on that invite (our own tracked link), signed in or not
  const inv = (new URLSearchParams(location.search).get('i') || '').trim().toLowerCase();
  if (validId && /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(inv)) {
    try { await sb.rpc('invite_clicked', { p_token: inv }); } catch (e) {}
  }
  // members go straight to the event in the app, where they can RSVP
  if (session && validId) { location.replace('./#/event/' + id); return; }
  await load();
})();
