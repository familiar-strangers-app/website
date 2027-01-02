// An event's public page: what someone sees after scanning an event QR or opening a shared event link. Works without signing in.
// Strangers see the area only (venue and city); the street address is for people who've RSVPed. Members-only events
// show strangers a short version. Signed-in members go straight to the event in the app.
// A hidden event (hidden events 03) answers anyone who isn't one of its readers with only { private, host, signed_in }:
// the private page, the business's name and Sign in, nothing of the event. It's its own state (priv), never read as an
// event, and told apart from a missing event (null) and a failed read (loadFailed). A guest link on a hidden event gets
// the event from guest_invite_view's own `event` key instead, unless the invite is someone else's (hidden events 11): to a
// signed-in member who isn't a reader it answers private with `not_yours`, and the private page says so in one line.
import { sb, h, isGone, forgetGoneSession, memberLeft, untilLoaded, land, sessionSoon, asStranger, isOnHold } from './lib.js?v=20270103003608';
import { t, loadLocale, pickLocale } from './i18n.js?v=20270103003608';
import { pubHeader, pubIcon, withNode, shortDay, timeSpan, shortTime } from './pubhead.js?v=20270103003608';
import { avatar, logoBox } from './media.js?v=20270103003608';
import { posterBlock, titleOf, descOf } from './poster.js?v=20270103003608';
import { read } from './db.js?v=20270103003608';
import { waitDialog, unblockDialog, limitDialog, youOnHold } from './scan.js?v=20270103003608';
import { noteJoinLink } from './doors.js?v=20270103003608';

const root = document.getElementById('app');
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const params = new URLSearchParams(location.search);
const id = (params.get('id') || '').trim().toLowerCase();
const validId = UUID.test(id);
// g: an invite to someone who isn't on the app (7c PR 3). It lets them answer without an account.
const g = (params.get('g') || '').trim().toLowerCase();
const validG = validId && UUID.test(g);
// the app couldn't tell in time who's signed in, and sent its event link here: it isn't sent back
const stay = params.get('stay') === '1';
const pageUrl = () => new URL('event.html?id=' + id, location.href).href;
let ev = null, priv = null, loadFailed = false, guest = null, saving = false, saveFailed = false, session = null;
let db = sb;   // what this page reads and answers with: asStranger() while it isn't known who's signed in
// connecting with whoever invited you (hidden events 11): `connectTo` is this load's answer, and what became of the request
let connectTo = null, connecting = false, requested = false;
let held = null;   // this person's own account is on hold (new-look 58 part 4): { going, priv }. They look, as a stranger would, and that's all.
// priv: a private event they're still going to (`private_going`): its title, day and place, and only the calendar to press

// The language file, through db.js. If it can't be loaded: "Couldn't connect" with Try again, in the chosen language
// (never a page of raw keys, never a dead link), until it can.
const words = code => untilLoaded(() => loadLocale(code),
  el => root.replaceChildren(el ? h('main', { class: 'wrap' }, el) : h('p', { class: 'boot' }, '…')));

// Start and end in the event's own time zone: "Sat 26 Dec, 8pm to 1am". A night that runs past midnight reads as one
// night; an end 12 hours or more later names its day.
function whenText() {
  const tz = ev.timezone;
  try {
    const day = shortDay(ev.starts_at, tz), from = shortTime(ev.starts_at, tz);
    if (!ev.ends_at) return t('evpage.when', { day, time: from });
    if (new Date(ev.ends_at) - new Date(ev.starts_at) < 12 * 3600e3 || shortDay(ev.ends_at, tz) === day) return t('evpage.when', { day, time: timeSpan(ev.starts_at, ev.ends_at, tz) });
    return t('evpage.from_to', { start: t('evpage.when', { day, time: from }), end: t('evpage.when', { day: shortDay(ev.ends_at, tz), time: shortTime(ev.ends_at, tz) }) });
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
// Whoever it's from: a business's logo, square, or a person's initials, round
const mark = (business, logo, name) => business ? logoBox(logo, name) : avatar({ name });
const iconLine = (icon, cls, text) => h('p', { class: 'iconline ' + cls }, pubIcon(icon), h('span', { text }));
// the street on a smaller line of its own, under the place
const streetUnder = place => h('p', { class: 'iconline evwhere twolines' }, pubIcon('place'), h('span', {}, h('span', { text: place }), h('span', { class: 'hint evstreet', text: ev.address })));
const fullPlace = () => [ev.venue, ev.address, ev.city].filter(Boolean).join(', ');
function guestHello() {
  const from = guest.from_name || '', host = ev.host || {};
  const byHost = !!host.business && host.name === from;
  return h('div', { class: 'guesthi' },
    h('p', { class: 'invited' }, from ? mark(byHost, host.logo_path, from) : null,
      h('strong', { text: guest.first_name ? t('guest.hi', { name: guest.first_name, from }) : t('guest.hi_noname', { from }) })),
    guest.message ? h('p', { class: 'pre guestmsg', text: guest.message }) : null);
}
function guestAnswer() {
  if (!guest.can_rsvp) return h('p', { class: 'hint guestclosed', i18n: 'guest.closed' });
  const opt = (v, key) => h('button', { type: 'button', class: 'segbtn' + (guest.rsvp === v ? ' on' : ''), 'data-rsvp': v,
    'aria-pressed': String(guest.rsvp === v), disabled: saving, i18n: key, onclick: () => answer(v) });
  return h('div', { class: 'guestrsvp' },
    h('p', { class: 'evq label', id: 'evq', i18n: 'guest.question' }),
    h('div', { class: 'seg rsvp-seg', role: 'group', 'aria-labelledby': 'evq' }, opt('going', 'rsvp.going'), opt('maybe', 'rsvp.maybe'), opt('not_going', 'rsvp.not_going')),
    saveFailed ? h('p', { class: 'err', role: 'alert', i18n: 'guest.save_failed' })
      : guest.rsvp ? h('div', { class: 'guestsaved', role: 'status' },
        h('p', {}, h('strong', { i18n: 'guest.saved_' + guest.rsvp }), ' ' + t(guest.rsvp === 'not_going' ? 'guest.seen_not_going' : 'guest.seen', { from: guest.from_name || '' })),
        ev.address ? iconLine('place', 'evaddress', fullPlace()) : null)
      : h('p', { class: 'hint', i18n: 'guest.no_account' }));
}
async function answer(v) {
  if (saving) return;
  saving = true; saveFailed = false; show();
  let res = null;
  if (db !== sb && await sessionSoon(500)) db = sb;   // known by now: it's their own answer
  // three tries, so a dropped connection never loses an answer without saying so
  for (let i = 0; i < 3; i++) {
    const { data, error } = await db.rpc('guest_rsvp', { p_token: g, p_status: v });
    if (!error) { res = data; break; }
    if (isOnHold(error)) { saving = false; return load(); }   // put on hold since it opened: the page says so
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
    requested ? h('span', { class: 'chip asksaid', role: 'status', tabindex: '-1', text: requested === 'unavailable' ? t('block.unavailable', { name: connectTo.first_name || '' }) : t(requested === 'connected' ? 'member.connected' : 'contacts.requested') })
      : h('button', { type: 'button', class: 'btn small', disabled: connecting, i18n: 'contacts.connect', onclick: connect }));
}
async function connect() {
  if (connecting) return;
  const to = connectTo;
  const btn = document.querySelector('.guestconnect button');
  connecting = true; if (btn) btn.setAttribute('aria-busy', 'true');
  let data, error;
  try { ({ data, error } = await sb.rpc('connect_request', { p_member: to.id, p_message: null, p_source: 'event_invite' })); } catch (e) { error = e; }
  connecting = false;
  const st = data && data.state;
  if (!error && st === 'blocked') {   // you've blocked them: asked about first, and the button stays unless a request went
    if (btn) btn.removeAttribute('aria-busy');
    requested = await unblockDialog(to.id, to.first_name || '', 'event_invite', null, { say: (words, bad) => passing(words, bad ? 'bad long' : 'ok', 6000) }) || false;
  } else requested = error || st === 'wait' ? false : st === 'connected' || st === 'unavailable' ? st : 'sent';
  // only this block is drawn again: on to the words that answer the press, or back to the button
  const block = document.querySelector('.guestconnect');
  if (block) { block.replaceWith(connectBlock()); land(document.querySelector('.guestconnect :is(.asksaid,button)')); }
  if (error) connectFailed(error, to.first_name || '');
  else if (!requested && st === 'wait') waitDialog(to.first_name || '', data);   // nothing was sent: they took their last request back
}
function connectFailed(error, name) {
  if (isGone(error)) { forgetGoneSession().then(() => location.reload()); return; }
  if (error.code === 'FS429') return limitDialog(name);
  console.error(error);
  passing(t('common.error'), 'bad');
}
function passing(words, kind, ms = 3500) {
  const el = h('p', { class: 'flash ' + kind, role: 'status', text: words });
  document.body.append(el); setTimeout(() => el.remove(), ms);
}

const joinHref = () => '../join.html' + (validId ? '?e=' + id + (guest ? '&g=' + g : '') : '');

function show() {
  const top = pubHeader(async code => { await words(code); show(); });
  const joinLine = () => h('p', { class: 'hint joinline' }, withNode(guest ? 'guest.join_line' : 'evpage.join_line', 'join', h('a', { href: joinHref(), i18n: 'evpage.join' })));
  const msg = (key, retry) => root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card pinned evpub-msg' }, h('p', { class: 'typed', i18n: key }),
    retry ? h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => { root.replaceChildren(h('p', { class: 'boot' }, '…')); load(); } })) : null,
    retry ? null : joinLine())));
  if (!ev && loadFailed) return msg('evpage.load_failed', true);
  if (priv) return privatePage(top);
  if (!ev) return msg('evpage.removed');

  const theirs = !!held && (held.priv || (held.going && ev.members_only));   // on hold, and still going to one that isn't public: the details, and only the calendar to press
  const short = ev.members_only && !(ev.member ?? ev.signed_in) && !guest && !theirs; // members-only, seen by someone who isn't a member (an invited guest sees it all)
  const ended = ev.cancelled || ev.over;
  const host = ev.host || {};
  const info = { ev, host, house: !!ev.house, url: pageUrl(), noScan: !!held };   // on hold they can't answer, so the poster asks for no scan
  const section = h('section', { class: 'card pinned evpub' });
  const { el: posterEl, layout } = posterBlock(info, { onLayout: l => { section.dataset.layout = l; } });
  section.dataset.layout = layout;
  const hostNode = host.business && host.handle && !theirs ? h('a', { href: 'business.html?h=' + encodeURIComponent(host.handle) }, h('strong', { text: host.name }))
    : h('strong', { text: host.name || '' });
  const place = [ev.venue, ev.city].filter(Boolean).join(', ');
  const desc = short ? null : descOf(ev);
  const answering = guest && !ended && !held && guest.can_rsvp;
  const details = h('div', { class: 'evdetails' },
    ev.cancelled ? h('p', { class: 'banner', i18n: 'evpage.cancelled' }) : ev.over ? h('p', { class: 'banner', i18n: 'evpage.finished' }) : null,
    guest ? guestHello() : held && held.going ? null : h('p', { class: 'invited label', i18n: 'evpage.invited' }),
    h('h1', { class: 'evtitle', text: titleOf(ev) }),
    iconLine('when', 'evwhen', whenText()),
    // a guest's answer shows the street address with it; without one (closed, over, a save that failed) it goes here
    ev.address && !(answering && guest.rsvp && !saveFailed) ? (held && held.going && place ? streetUnder(place) : iconLine('place', 'evwhere', fullPlace()))
      : [place ? iconLine('place', 'evwhere', place) : null, ended || held || ev.address ? null : h('p', { class: 'hint evafter', i18n: 'evpage.address_after' })],
    host.name ? h('p', { class: 'evhost' }, guest && guest.from_name === host.name ? null : mark(host.business, host.logo_path, host.name), h('span', {}, withNode('evpage.run_by', 'name', hostNode))) : null,
    short ? h('p', { class: 'typed', i18n: held ? 'evpage.members_hold' : 'evpage.members_only' }) : null,
    desc ? h('p', { class: 'pre about', text: desc }) : null,
    guest && !ended && !held ? guestAnswer() : null,
    ended ? null : h('div', { class: 'evbtns btns' },
      guest || held ? null : h('button', { class: 'btn', type: 'button', i18n: 'evpage.signin_rsvp', onclick: signIn }),
      short ? null : h('button', { class: 'btn ghost' + (guest ? ' small' : ''), type: 'button', onclick: addToCalendar }, pubIcon('when'), h('span', { i18n: 'evpage.add_calendar' }))),
    connectTo ? connectBlock() : null,
    held ? null : joinLine());
  section.replaceChildren(posterEl, details);
  document.title = titleOf(ev) + ' · Familiar Strangers';
  root.replaceChildren(top, h('main', { class: 'wrap pubwrap evwrap' }, heldBox(ended), section));
}

// Going is said only of an event still to come
const heldBox = ended => held ? youOnHold(held.going && !ended ? 'youhold.going' : 'youhold.event') : null;

// A private event, for someone who isn't one of its readers: the heading, who runs it, and Sign in when signed out.
// Nothing else of the event: no title, date, place, poster, calendar or join line. Someone else's guest link adds its line.
function privatePage(top) {
  const host = priv.host || {}, signedOut = priv.signed_in !== true;
  const hostNode = host.handle ? h('a', { href: 'business.html?h=' + encodeURIComponent(host.handle) }, h('strong', { text: host.name || '' }))
    : h('strong', { text: host.name || '' });
  document.title = t('evpage.private') + ' · Familiar Strangers';
  root.replaceChildren(top, h('main', { class: 'wrap pubwrap' }, heldBox(), h('section', { class: 'card pinned evpub-msg evpriv' },
    pubIcon('lock', 28), h('h1', { i18n: 'evpage.private' }),
    host.name ? h('p', { class: 'evhost' }, h('span', {}, withNode(signedOut ? 'evpage.private_who' : 'evpage.run_by', 'name', hostNode))) : null,
    signedOut ? h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'button', i18n: 'signin.heading', onclick: signIn })) : null,
    priv.not_yours ? h('p', { class: 'hint notyours', i18n: 'guest.not_yours' })
      : host.name && !(held && held.going) ? h('p', { class: 'hint', text: t('evpage.private_passed', { name: host.name }) }) : null)));
}

async function load() {
  ev = null; priv = null; guest = null; held = null; loadFailed = false; connectTo = null; connecting = requested = false;
  // Through db.js: tried again, with a time limit, so a slow connection never looks like a removed event. Only an
  // answer with no event says removed. A sign-in left from a deleted account is forgotten here and the read asked
  // again as a stranger.
  const ask = async a => {
    let r = await read(a);
    if (r.state === 'refused' && isGone(r.error) && session) { await forgetGoneSession(); session = null; r = await read(a); }
    return r;
  };
  if (validId) {
    const r = await ask(s => db.rpc('public_event', { p_id: id }).abortSignal(s));
    if (r.state !== 'answered') loadFailed = true;
    else if (r.data && r.data.private === true) priv = r.data;   // a hidden event this caller can't read: never an event
    else ev = r.data || null;
    if (r.data && r.data.on_hold === true) held = { going: r.data.my_rsvp === 'going', priv: r.data.private_going === true };
  }
  // a guest link on a hidden event: the guest's own invite carries the event (`event`). A token for another event, or
  // none, leaves the private page; a read that fails is "couldn't load", never private (that would tell an invited
  // guest the event isn't for them). `not_yours` comes from this answer on every load, never from anything kept: the
  // browser can change hands.
  if (priv && validG) {
    const r = await ask(s => db.rpc('guest_invite_view', { p_token: g }).abortSignal(s));
    if (r.state !== 'answered') { priv = null; loadFailed = true; }
    else if (r.data && r.data.event_id === id && r.data.event) { guest = r.data; ev = r.data.event; priv = null; applyGuest(); }
    else if (r.data && r.data.not_yours === true) priv = Object.assign({}, priv, { not_yours: true });
  }
  // a guest link: who invited them, their answer so far. A link that doesn't match, or can't be read, just shows the public page.
  // Not over a private event somebody on hold is going to: their own answer stands, and a guest invite names who sent it.
  if (ev && validG && !guest && !(held && held.priv)) {
    const r = await ask(s => db.rpc('guest_invite_view', { p_token: g }).abortSignal(s));
    if (r.state === 'answered') guest = r.data && r.data.event_id === id ? r.data : null;
    applyGuest();
  }
  if (held && guest && guest.rsvp === 'going') held.going = true;
  connectTo = !held && guest && guest.connect_to && guest.connect_to.id ? guest.connect_to : null;
  // members go straight to the event in the app, where they can RSVP (a guest link stays here: it's for someone without
  // an account). Only when the database says member: true. Someone signed in who hasn't saved a profile yet stays here
  // (the app would show them the profile form, and sends them back here), and so does everyone on a database from
  // before 'member': never a bounce between the two pages, whichever goes live first. They can still sign in to RSVP.
  if (session && !stay && !held && ev && !validG && ev.member === true) { location.replace('./#/event/' + id); return; }
  // signed out: this event is a door, noted as its own Join link would note it, the single credit too (ticket 45)
  if (!session && validId && !loadFailed) noteJoinLink(joinHref());
  show();
}

(async function () {
  await words(pickLocale());
  // a sign-in that can't be renewed on this connection never holds the event or an answer up: the page opens as for a
  // stranger, and stays as drawn if the renewal is answered later
  const now = await sessionSoon(stay ? 2000 : 6000);
  session = now || null; if (now === undefined) db = asStranger();
  if (session) sb.auth.onAuthStateChange((event, s) => { if (session && !(s && s.user.id === session.user.id)) memberLeft(); });   // another tab signed them out
  // from an invite email: mark the click on that invite (our own tracked link), signed in or not. In the background:
  // the page loads at once and works whether or not the record saves (nothing in load() reads it).
  const clicked = tok => { try { db.rpc('invite_clicked', { p_token: tok }).then(null, () => {}); } catch (e) {} };
  const inv = (params.get('i') || '').trim().toLowerCase();
  if (validId && UUID.test(inv)) clicked(inv);
  if (validG) clicked(g);
  await load();   // members are sent into the app from there, once the database says they're a member
})();
