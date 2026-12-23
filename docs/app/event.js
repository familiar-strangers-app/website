// An event's public page: what someone sees after scanning an event QR or opening a shared event link. Works without signing in.
// Strangers see the area only (venue and city); the street address is for people who've RSVPed. Members-only events
// show strangers a short version. Signed-in members go straight to the event in the app.
// A hidden event (hidden events 03) answers anyone who isn't one of its readers with only { private, host, signed_in }:
// the private page, the business's name and Sign in, nothing of the event. It's its own state (priv), never read as an
// event, and told apart from a missing event (null) and a failed read (loadFailed). A guest link on a hidden event gets
// the event from guest_invite_view's own `event` key instead, unless the invite is someone else's (hidden events 11): to a
// signed-in member who isn't a reader it answers private with `not_yours`, and the private page says so in one line.
import { sb, h, isGone, forgetGoneSession, untilLoaded, appDialog } from './lib.js?v=20261223181517';
import { t, loadLocale, pickLocale, LOCALES, locale, formatDate } from './i18n.js?v=20261223181517';
import { posterBlock, titleOf, descOf } from './poster.js?v=20261223181517';
import { read } from './db.js?v=20261223181517';
import { noteJoinLink } from './doors.js?v=20261223181517';

const root = document.getElementById('app');
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const params = new URLSearchParams(location.search);
const id = (params.get('id') || '').trim().toLowerCase();
const validId = UUID.test(id);
// g: an invite to someone who isn't on the app (7c PR 3). It lets them answer without an account.
const g = (params.get('g') || '').trim().toLowerCase();
const validG = validId && UUID.test(g);
const pageUrl = () => new URL('event.html?id=' + id, location.href).href;
let ev = null, priv = null, loadFailed = false, guest = null, saving = false, saveFailed = false, session = null;
// connecting with whoever invited you (hidden events 11): `connectTo` is this load's answer, and what became of the request
let connectTo = null, connecting = false, requested = false;

// The language file, through db.js. If it can't be loaded: "Couldn't connect" with Try again, in the chosen language
// (never a page of raw keys, never a dead link), until it can.
const words = code => untilLoaded(() => loadLocale(code),
  el => root.replaceChildren(el ? h('main', { class: 'wrap' }, el) : h('p', { class: 'boot' }, '…')));

function langPicker() {
  return h('select', { class: 'lang', 'aria-label': t('lang.label'), onchange: async e => { await words(e.target.value); show(); } },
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

// A guest's answer: going or maybe brings back the street address (the database decides), not going hides it again
function applyGuest() {
  if (!ev || !guest) return;
  ev.address = guest.address || null;
  if (guest.description && !ev.description) ev.description = guest.description;
}
function guestHello() {
  const from = guest.from_name || '';
  return h('div', { class: 'guesthi' },
    h('p', { class: 'invited', text: guest.first_name ? t('guest.hi', { name: guest.first_name, from }) : t('guest.hi_noname', { from }) }),
    guest.message ? h('p', { class: 'pre guestmsg', text: guest.message }) : null);
}
function guestAnswer() {
  if (!guest.can_rsvp) return h('p', { class: 'hint guestclosed', i18n: 'guest.closed' });
  const opt = (v, key) => h('button', { type: 'button', class: 'btn' + (guest.rsvp === v ? ' on' : ' ghost'), 'data-rsvp': v,
    'aria-pressed': String(guest.rsvp === v), disabled: saving, i18n: key, onclick: () => answer(v) });
  return h('div', { class: 'guestrsvp' },
    h('p', { class: 'evq', i18n: 'guest.question' }),
    h('div', { class: 'btns' }, opt('going', 'rsvp.going'), opt('maybe', 'rsvp.maybe'), opt('not_going', 'rsvp.not_going')),
    saveFailed ? h('p', { class: 'err', role: 'alert', i18n: 'guest.save_failed' })
      : guest.rsvp ? h('p', { class: 'hint guestsaved', role: 'status', text: t('guest.saved_' + guest.rsvp, { from: guest.from_name || '' }) })
      : h('p', { class: 'hint', i18n: 'guest.no_account' }));
}
async function answer(v) {
  if (saving) return;
  saving = true; saveFailed = false; show();
  let res = null;
  // three tries, so a dropped connection never loses an answer without saying so
  for (let i = 0; i < 3; i++) {
    const { data, error } = await sb.rpc('guest_rsvp', { p_token: g, p_status: v });
    if (!error) { res = data; break; }
    await new Promise(r => setTimeout(r, 800 * (i + 1)));
  }
  saving = false;
  if (res && res.ok) { guest = res; if (res.event) ev = res.event; applyGuest(); }
  else if (res && res.why === 'closed') guest.can_rsvp = false;
  else saveFailed = true;
  show();
}

// A member on their own guest invite, not connected with the member who sent it (guest_invite_view's `connect_to`): one
// line and the app's ordinary connection request. Failures read as every Connect button's do in the app (connectFailed
// in app.js), and the button stays.
function connectBlock() {
  return h('div', { class: 'guestconnect' }, h('p', { class: 'hint', text: t('guest.connect_hint', { name: connectTo.first_name || '' }) }),
    requested ? h('span', { class: 'chip', role: 'status', i18n: 'contacts.requested' })
      : h('button', { type: 'button', class: 'btn small', disabled: connecting, i18n: 'contacts.connect', onclick: connect }));
}
async function connect() {
  if (connecting) return;
  const to = connectTo;
  connecting = true; show();
  let error;
  try { ({ error } = await sb.rpc('connect_request', { p_member: to.id, p_message: null, p_source: 'event_invite' })); } catch (e) { error = e; }
  connecting = false; requested = !error; show();
  if (error) connectFailed(error);
}
function connectFailed(error) {
  if (isGone(error)) { forgetGoneSession().then(() => location.reload()); return; }
  if (error.code === 'FS429') {
    const until = error.details && !isNaN(Date.parse(error.details)) ? error.details : null;
    appDialog({ title: t('dir.limit_title'), body: h('p', { class: 'typed reqlimit', text: t(until ? 'dir.limit_body' : 'dir.limit_body_soon', { limit: 20, when: until ? formatDate(until) : '' }) }),
      ok: t('common.close'), cancel: false, cls: 'reqlimitdlg' });
    return;
  }
  console.error(error);
  const el = h('p', { class: 'flash bad', role: 'status', text: t('common.error') });
  document.body.append(el); setTimeout(() => el.remove(), 3500);
}

const joinHref = () => '../join.html' + (validId ? '?e=' + id + (guest ? '&g=' + g : '') : '');

function show() {
  const top = h('header', { class: 'top' }, h('a', { href: '../', class: 'dymo' }, t('app.title')), h('div', { class: 'tools' }, langPicker()));
  const joinLine = () => { const [a, b] = t('evpage.join_line', { join: '\u0000' }).split('\u0000');
    return h('p', { class: 'hint joinline' }, a, h('a', { href: joinHref(), i18n: 'evpage.join' }), b); };
  const msg = (key, retry) => root.replaceChildren(top, h('main', { class: 'wrap' }, h('section', { class: 'card pinned evpub-msg' }, h('p', { class: 'typed', i18n: key }),
    retry ? h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => { root.replaceChildren(h('p', { class: 'boot' }, '…')); load(); } })) : null,
    retry ? null : joinLine())));
  if (!ev && loadFailed) return msg('evpage.load_failed', true);
  if (priv) return privatePage(top);
  if (!ev) return msg('evpage.removed');

  const short = ev.members_only && !(ev.member ?? ev.signed_in) && !guest; // members-only, seen by someone who isn't a member (an invited guest sees it all)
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
    guest ? guestHello() : h('p', { class: 'invited', i18n: 'events.invited' }),
    h('h1', { class: 'evtitle', text: titleOf(ev) }),
    h('p', { class: 'evwhen', text: whenText() }),
    ev.address ? h('p', { class: 'evwhere', text: [ev.venue, ev.address, ev.city].filter(Boolean).join(', ') })
      : [place ? h('p', { class: 'evwhere', text: place }) : null, ended ? null : h('p', { class: 'hint', i18n: 'evpage.address_after' })],
    host.name ? h('p', { class: 'evhost' }, withName('events.hosted_by', hostNode)) : null,
    short ? h('p', { class: 'typed', i18n: 'evpage.members_only' }) : null,
    desc ? h('p', { class: 'pre about', text: desc }) : null,
    guest && !ended ? guestAnswer() : null,
    ended ? null : h('div', { class: 'evbtns' },
      guest ? null : h('button', { class: 'btn', type: 'button', i18n: 'evpage.signin_rsvp', onclick: signIn }),
      short ? null : h('button', { class: 'btn ghost', type: 'button', onclick: addToCalendar }, calIcon(), h('span', { i18n: 'evpage.add_calendar' }))),
    connectTo ? connectBlock() : null,
    joinLine());
  section.replaceChildren(posterEl, details);
  document.title = titleOf(ev) + ' · Familiar Strangers';
  root.replaceChildren(top, h('main', { class: 'wrap evwrap' }, section));
}

// A hidden event, for someone who isn't one of its readers: the heading, who hosts it, and Sign in when signed out.
// Nothing else of the event: no title, date, place, poster, calendar or join line. Someone else's guest link adds its line.
function privatePage(top) {
  const host = priv.host || {};
  const hostNode = host.handle ? h('a', { href: 'business.html?h=' + encodeURIComponent(host.handle) }, h('strong', { text: host.name || '' }))
    : h('strong', { text: host.name || '' });
  document.title = t('evpage.private') + ' · Familiar Strangers';
  root.replaceChildren(top, h('main', { class: 'wrap' }, h('section', { class: 'card pinned evpub-msg evpriv' },
    h('h1', { i18n: 'evpage.private' }),
    host.name ? h('p', { class: 'evhost' }, withName('events.hosted_by', hostNode)) : null,
    priv.not_yours ? h('p', { class: 'hint notyours', i18n: 'guest.not_yours' }) : null,
    priv.signed_in === true ? null : h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'button', i18n: 'signin.heading', onclick: signIn })))));
}

async function load() {
  ev = null; priv = null; guest = null; loadFailed = false; connectTo = null; connecting = requested = false;
  // Through db.js: tried again, with a time limit, so a slow connection never looks like a removed event. Only an
  // answer with no event says removed. A sign-in left from a deleted account is forgotten here and the read asked
  // again as a stranger.
  const ask = async a => {
    let r = await read(a);
    if (r.state === 'refused' && isGone(r.error) && session) { await forgetGoneSession(); session = null; r = await read(a); }
    return r;
  };
  if (validId) {
    const r = await ask(s => sb.rpc('public_event', { p_id: id }).abortSignal(s));
    if (r.state !== 'answered') loadFailed = true;
    else if (r.data && r.data.private === true) priv = r.data;   // a hidden event this caller can't read: never an event
    else ev = r.data || null;
  }
  // a guest link on a hidden event: the guest's own invite carries the event (`event`). A token for another event, or
  // none, leaves the private page; a read that fails is "couldn't load", never private (that would tell an invited
  // guest the event isn't for them). `not_yours` comes from this answer on every load, never from anything kept: the
  // browser can change hands.
  if (priv && validG) {
    const r = await ask(s => sb.rpc('guest_invite_view', { p_token: g }).abortSignal(s));
    if (r.state !== 'answered') { priv = null; loadFailed = true; }
    else if (r.data && r.data.event_id === id && r.data.event) { guest = r.data; ev = r.data.event; priv = null; applyGuest(); }
    else if (r.data && r.data.not_yours === true) priv = Object.assign({}, priv, { not_yours: true });
  }
  // a guest link: who invited them, their answer so far. A link that doesn't match, or can't be read, just shows the public page.
  if (ev && validG && !guest) {
    const r = await ask(s => sb.rpc('guest_invite_view', { p_token: g }).abortSignal(s));
    if (r.state === 'answered') guest = r.data && r.data.event_id === id ? r.data : null;
    applyGuest();
  }
  connectTo = guest && guest.connect_to && guest.connect_to.id ? guest.connect_to : null;
  // members go straight to the event in the app, where they can RSVP (a guest link stays here: it's for someone without
  // an account). Only when the database says member: true. Someone signed in who hasn't saved a profile yet stays here
  // (the app would show them the profile form, and sends them back here), and so does everyone on a database from
  // before 'member': never a bounce between the two pages, whichever goes live first. They can still sign in to RSVP.
  if (session && ev && !validG && ev.member === true) { location.replace('./#/event/' + id); return; }
  // signed out: this event is a door, noted as its own Join link would note it, the single credit too (ticket 45)
  if (!session && validId && !loadFailed) noteJoinLink(joinHref());
  show();
}

(async function () {
  await words(pickLocale());
  try { ({ data: { session } } = await sb.auth.getSession()); } catch (e) {}
  // from an invite email: mark the click on that invite (our own tracked link), signed in or not. In the background:
  // the page loads at once and works whether or not the record saves (nothing in load() reads it).
  const clicked = tok => { try { sb.rpc('invite_clicked', { p_token: tok }).then(null, () => {}); } catch (e) {} };
  const inv = (params.get('i') || '').trim().toLowerCase();
  if (validId && UUID.test(inv)) clicked(inv);
  if (validG) clicked(g);
  await load();   // members are sent into the app from there, once the database says they're a member
})();
