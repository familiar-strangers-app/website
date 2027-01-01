import { sb, h, field, fieldError, hintFor, CHANNELS, looksLikePhone, cleanHandle, channelLink, fullName, isFormer, formerText, downloadVcard, cardUrl, newTag, icon, ICONS, backLink, moreMenu, searchField, dropdown, star, appDialog, noSuchFn, safeUrl, pendingCard, savePendingCard, dropPendingCard, dropSignedInPendingCard, initials, isHandle, isAddress, dropSearches, lastSearches, keepSearch, dropSearch, isGone, isClosed, isOnHold, forgetGoneSession, memberLeft, sessionSoon, onGoneRefusal, loadFailedCard, land, untilLoaded, loadQR, planLine, planUntil, skipDoubleTap } from './lib.js?v=20270101103146';
import { track, flush, startTracking, stopTracking } from './activity.js?v=20270101103146';
import { read, sendSame, sendTurn, sameMember, temporary } from './db.js?v=20270101103146';
import { renderHelp, helpText, helpSlug } from './help.js?v=20270101103146';
import { iconsCard, iconsRow } from './icons.js?v=20270101103146';
import { t, loadLocale, pickLocale, locale, LOCALES, formatDate, sentenceGap } from './i18n.js?v=20270101103146';
import { avatar, logoBox, mediaUrl, imageField, removePictures, picturesStanding, partnersEditor, partnersStrip } from './media.js?v=20270101103146';
import { placePicker } from './places.js?v=20270101103146';
import { posterBlock, drawEvent, eventImageBlob, lookOf, layoutFor, LAYOUTS, shortWhen } from './poster.js?v=20270101103146';
import { graph, cityHeat, rsvpChart } from './network.js?v=20270101103146';
import { renderNote, plainNote, noteEditor, noteLinks, refHref, KIND_CODE } from './notes.js?v=20270101103146';
import { initBoards, boardsView, boardView, boardFormView, boardMembersView, boardModView, boardNewPostView, boardPostView, notesView, boardsIModerate, businessBoardsIModerate, inviteToBoardDialog, boardLibraryView, rpc as rpcTwice } from './boards.js?v=20270101103146';
import { initWire, wireIssueView, wireFeedView, wireBusinessView, wirePromoView, syncTimezone } from './wire.js?v=20270101103146';
import { businessWireSection } from './wire_biz.js?v=20270101103146';
import { initWireSender, wireClaimView, wireStatsView, wirePromoStatsView } from './wire_sender.js?v=20270101103146';
import { initWireEditor, wireEditView, wirePromosView, startPromo } from './wire_editor.js?v=20270101103146';
import { adminStatus, adminTouched, adminIdle, askFirst, lockView, switchItem } from './admin_lock.js?v=20270101103146';
import { dataTable, statusPill, kv as tkv } from './table.js?v=20270101103146';
import { inviteToEvent, inviteSaid, skipAheadLines } from './skipped.js?v=20270101103146';
import { addPeopleButton } from './bizimport.js?v=20270101103146';
import { noteDoor } from './doors.js?v=20270101103146';
import { pubHeader, withNode, dayMonth, dayParts, shortTime, deletedOn, fullDay } from './pubhead.js?v=20270101103146';
import { initSounds, sounds, readSounds, saveSounds, hear, said, SOUND_KINDS } from './sound.js?v=20270101103146';
import { initRoles, profileRolesView, otherRolesLine, readRoles, loadRoles, listed, fitting, say as sayRole, own as ownRole, mainRole, roleOf, roleAt, roleSpot, roleSaves, saveRoleAt, pickAgain, GONE } from './roles.js?v=20270101103146';
import { cardAt, cardHash, cardPage, scanCard, sayBox, sentSay, badged, longDay, startedBy, waitDialog, waitBox, limitDialog, limitSay, REQUEST_LIMIT, setBlocked, myBlocks, unavailableBox, unblockDialog, cardOnHold } from './scan.js?v=20270101103146';
import { cityLine, cityPicker, cityFinder, loadCities, otherCities } from './cities.js?v=20270101103146';
import { watchAsks } from './asks.js?v=20270101103146';

const app = document.getElementById('app');
// This release's stamp (tools/stamp.py writes it, like the ?v= tags). Files loaded later check it before they run (release.js).
const STAMP = '20270101103146';
window.__fsStamp = STAMP;
let session = null;
let me = null;      // my profile row
let priv = null;    // my private details
// The private details' read answered (a row, or none yet): only then may a save write them (ticket 38). False until the
// first read answers, and again after a read that failed (priv keeps the last good copy; privReady() reads again).
let privLoaded = false;
let isAdmin = false;  // admin, with the authenticator code entered (the database decides)
const NOT_ADMIN = { listed: false, unlocked: false, staff: false, backoffice: false };
let adm = NOT_ADMIN;   // admin_status(): on the list, code entered, staff, office account
let unseenNotes = 0;   // in-app notes not yet seen, for the menu

// Every profile column members may read (the QR token is kept secret)
const PROFILE_COLS = 'id,handle,first_name,last_name,city,city_id,country_code,roles,role_id,company,linkedin,locale,auto_accept,searchable,find_level,find_by_email,aka,avatar_path,card_photo,pass_on,deleting_at,created_at,updated_at';

// With no screen in the address the app opens your profile; the card is one tap from there, so a share is
// recorded only when someone chooses to show it (Tim, 18 Dec).
const partsOf = hash => (hash.replace(/^#\/?/, '') || 'profile').split('/');
// While a card is over a page (new-look 04), that page and its menu still go by the page's own address
const route = () => partsOf(navNow && navNow.base ? navNow.base.at : location.hash);

function flash(msg, kind, ms = 3500) {
  const el = h('p', { class: 'flash ' + (kind || ''), role: 'status', text: msg });
  (document.querySelector('dialog.asksheet[open]') || showing || document.body).append(el);   // an open card, or what it asks, is over everything else, so it's said in there
  setTimeout(() => el.remove(), ms);
  said(msg, kind);   // "Saved", after a Done or Save: the flourish, for whoever has sound on (sound.js)
}
// What an invite to an event says afterwards. When it names people left out (an event in the app only), it stays long
// enough to read the names.
function flashInvited(data, said) {
  const n = data.left_out.length;
  flash(inviteSaid(data, said), n ? 'ok long' : 'ok', n ? 6000 + 300 * n : undefined);
}
// The "Couldn't connect" screen for a language file that couldn't be loaded: no header, since there are no words for
// it; the screen's own two words are built into i18n.js. With no card, the loading "…" (while it tries again).
const bareShow = card => here().whole(card ? h('main', { class: 'wrap' }, card) : h('p', { class: 'boot' }, '…'));

function fail(err) {
  // the account was deleted on another device while this one was signed in: sign this one out and start again
  if (isGone(err)) { signInGone(err); return; }
  if (held && isOnHold(err)) return;   // their one page is up, and says so
  console.error(err); flash(t('common.error'), 'bad');
}

// ---------- header ----------
async function changeLang(code, saved) {   // saved: the member's row has it already
  await untilLoaded(() => loadLocale(code), bareShow);
  if (me && !held && !saved) await sb.from('profiles').update({ locale: code }).eq('id', me.id);
  if (me) me.locale = code;
  render();
}
function langPicker(pick = changeLang) {
  const sel = h('select', { 'aria-label': t('lang.label'), class: 'lang', onchange: e => pick(e.target.value) },
    LOCALES.map(l => h('option', { value: l.code, disabled: !l.ready, selected: l.code === locale() },
      l.ready ? l.label : `${l.label} (${t('lang.soon')})`)));
  return sel;
}

function legalLinks() {
  return h('p', { class: 'hint legal' }, h('a', { href: '../terms.html', target: '_blank', i18n: 'legal.terms' }), ' · ', h('a', { href: '../privacy.html', target: '_blank', i18n: 'legal.privacy' }));
}

// The menu's Sign out. Once it has worked, a card kept for later goes with it, whoever kept it.
async function signOut() { const { error } = await sb.auth.signOut() || {}; if (!error) { dropPendingCard(); dropSearches(); if (!listening) location.reload(); } }
let listening = false;   // boot has set up the sign-in listener; before that (the first reads' failure screen) Sign out reloads

// Every screen without the menu: the header of the pages a link opens (pubhead.js), with Sign out for someone signed in
function header() {
  const el = pubHeader(changeLang);
  if (session) el.querySelector('.tools').append(h('button', { class: 'link', onclick: signOut, i18n: 'nav.signout' }));
  return el;
}

const openDrawer = () => document.body.classList.add('drawer');
const closeDrawer = () => document.body.classList.remove('drawer');

// The frame (new-look 64): the menu down the side (behind a button on a phone) and the phone's header. There are three
// menus, and one shows at a time: a business's while one of yours is open (openBiz()), App admin's on every #/admin page
// (always, for the app owner's account, which has no other), and otherwise the member's. The menus read nothing: they are
// built from the address, adm and the businesses already looked up. App admin's is drawn round the lock too, so a read
// here would skip the 30-minute check or set it off.
// Icons only the menus use, from the drawings.
Object.assign(ICONS, { building: 'M4 20V8l8-4 8 4v12M9 20v-6h6v6', key: 'M8 19a4 4 0 1 0 0-8a4 4 0 0 0 0 8M11 12l9-9M17 6l3 3',
  inbox: 'M4 5h16v14H4zM4 13h5l1 2h4l1-2h5', next: 'M9 5l7 7-7 7', flag: 'M5 21V4h12l-2 4 2 4H5', blocked: 'M12 21a9 9 0 1 0 0-18a9 9 0 0 0 0 18M6 6l12 12',
  lock: 'M6 11h12v10H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3', claim: 'M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6zM9 12l2 2 4-4', cover: 'M4 4h16v16H4zM4 15l5-5 4 4 3-3 4 4',
  taste: 'M4 14v-2a8 8 0 0 1 16 0v2M4 14h3v6H4zM17 14h3v6h-3z', stats: 'M4 20V10M10 20V4M16 20v-7M21 20H3', reports: 'M12 4l9 16H3zM12 10v4M12 17h.01', clock: 'M12 21a9 9 0 1 0 0-18a9 9 0 0 0 0 18M12 7v5l3 2' });
const menuKind = () => adm.backoffice || (adm.listed && route()[0] === 'admin') ? 'admin' : openBiz() ? 'biz' : 'member';
// What the drawn menu depends on besides the member's own businesses: when it changes, the frame is drawn again
let frameDrawn = '';
const frameKey = () => { const kind = menuKind(), o = kind === 'biz' ? openBiz() : null;
  return JSON.stringify(o ? [kind, o.mode, o.b.id, o.b.name, o.b.handle, o.b.logo_path, o.b.role] : [kind]); };
const navItem = (href, key, ic, on, extra) => h('a', { href, class: 'nav-item' + (on ? ' on' : ''), 'aria-current': on ? 'page' : null, onclick: closeDrawer },
  icon(ic, 18), h('span', { i18n: key }), extra);
const navGroup = (key, ...items) => [h('p', { class: 'navgroup', i18n: key }), ...items];
const navHelp = () => navItem('#/help', 'nav.help', 'help', route()[0] === 'help');
const navBack = () => h('a', { href: '#/profile', class: 'side-back', onclick: closeDrawer }, icon('back', 18), h('span', { text: t('nav.back_to', { name: fullName(me) }) }));
// ...and in the two menus that start with it, on a computer, the speaker at its right (elsewhere it's beside the app's name)
const navBackRow = () => h('div', { class: 'side-backrow' }, navBack(), speaker('.side-backrow'));
const navNav = (...items) => h('nav', { 'aria-label': t('nav.menu'), class: 'side-nav' }, ...items);
// The end of the member's menu and of the app owner's account's: the language, the account switch, Sign out, small print
const navEnd = () => [h('div', { class: 'side-meta' }, langPicker(), switchItem(adm), h('button', { class: 'link', onclick: signOut, i18n: 'nav.signout' })), legalLinks()];
// A business's logo, square; its initials when it has none
function navLogo(b, size) {
  return mediaUrl(b.logo_path) ? logoBox(b.logo_path, b.name, size) : h('span', { class: 'logo ' + size, 'aria-hidden': 'true',
    text: initials(b.name) });
}
// The speaker at the top of every menu (new-look 104 part 3): one setting with the switch in Settings. A save that fails
// leaves it as it was and says so under the row it's in, or by the ordinary message when that's no longer on screen.
Object.assign(ICONS, { speaker: 'M3 9v6h4l5 4V5L7 9z', speakeroff: 'M3 9v6h4l5 4V5L7 9zM15.5 9l6 6M21.5 9l-6 6', waves: 'M15.5 9.2a4 4 0 0 1 0 5.6M18.3 6.4a8 8 0 0 1 0 11.2' });
function speakerIcon(on) {
  const ic = icon(on ? 'speaker' : 'speakeroff', 20);
  if (on) { const waves = icon('waves').firstChild; waves.setAttribute('class', 'waves'); ic.append(waves); }
  return ic;
}
// Saves a change to it: true when it worked, false when it didn't, null when there's nothing to say here (notKept, or
// whoever pressed has gone and someone else may be signed in)
async function keepSounds(change) {
  const mine = sameMember(), error = await saveSounds(change);
  return !mine() ? null : error ? notKept(error) : true;
}
function speaker(row) {
  let note = null;
  const b = h('button', { type: 'button', class: 'iconbtn speaker', onclick: async () => {
    if (b.getAttribute('aria-busy')) return;
    note = note || notSavedNote(b.closest(row)); note.clear();
    b.setAttribute('aria-busy', 'true');
    const ok = await keepSounds({ on: !sounds().on });
    b.removeAttribute('aria-busy');
    if (ok === false) { if (b.isConnected && matchMedia('(max-width:899px)').matches && !document.body.classList.contains('drawer')) flash(t('common.error'), 'bad'); else note.show(b); }   // a phone's menu, shut
    else if (ok) track('setting_sounds' + (sounds().on ? '_on' : '_off'));
  } });
  b.draw = () => {
    const { on } = sounds();
    b.setAttribute('aria-label', t(on ? 'sounds.turn_off' : 'sounds.turn_on')); b.title = t(on ? 'sounds.is_on' : 'sounds.is_off');
    b.replaceChildren(speakerIcon(on));
  };
  b.draw();
  return b;
}
function navSearch() {
  let q0 = ''; if (route()[0] === 'search') { try { q0 = decodeURIComponent(route()[1] || ''); } catch (e) {} }
  const q = h('input', { type: 'search', value: q0, placeholder: t('search.placeholder'), 'aria-label': t('search.heading') });
  return h('form', { class: 'side-search', role: 'search', onsubmit: e => { e.preventDefault(); closeDrawer(); const words = q.value.trim(); if (session) keepSearch(session.user.id, words); location.hash = '#/search/' + encodeURIComponent(words); } },
    icon('search', 16), q);
}
function sidebar() {
  const kind = menuKind();
  frameDrawn = frameKey();
  return h('aside', { class: 'side for-' + kind + (kind === 'admin' && adm.backoffice ? ' for-owner' : ''), id: 'side' },
    h('div', { class: 'side-top' }, h('button', { type: 'button', class: 'iconbtn sq side-close', 'aria-label': t('common.close'), onclick: closeDrawer }, icon('x', 18)),
      h('a', { href: '../', class: 'dymo' }, t('app.title')), speaker('.side-top')),
    ...(kind === 'admin' ? adminMenu() : kind === 'biz' ? bizMenu(openBiz()) : memberMenu()));
}

// The member's own menu. One item is black: a business's page and the Businesses view light Businesses, every other page
// about your contacts and lists lights Contacts.
function memberMenu() {
  const [r, arg] = route();
  const section = r === 'contacts' && arg === 'businesses' ? 'businesses' : { b: 'businesses', lists: 'contacts', event: 'events', log: 'events', series: 'events', person: 'contacts', m: 'contacts', network: 'contacts', following: 'contacts', card: 'profile', post: 'boards', '': 'profile' }[r] || r;
  const item = (key, to, ic, extra) => navItem('#/' + to, key, ic, section === (to === 'contacts/businesses' ? 'businesses' : to), extra);
  const count = unseenNotes ? h('span', { class: 'navcount', text: String(unseenNotes), 'aria-label': t('notes_page.unseen', { count: unseenNotes }) }) : null;
  return [navSearch(),
    navNav(...navGroup('nav.g_you', item('nav.profile', 'profile', 'profile'), navBiz(), item('nav.notes', 'notes', 'bell', count)),
      ...navGroup('nav.g_network', item('nav.contacts', 'contacts', 'contacts'), item('nav.businesses', 'contacts/businesses', 'building')),
      ...navGroup('nav.g_whats_on', item('nav.events', 'events', 'events'), item('nav.boards', 'boards', 'boards'), item('nav.wire', 'wire', 'wire'))),
    h('div', { class: 'side-foot' }, navHelp(),
      item('nav.feedback', 'feedback', 'feedback', fbNotice ? h('span', { class: 'navdot', 'aria-hidden': 'true' }) : null),
      item('nav.settings', 'settings', 'settings'),
      adm.listed ? item('nav.admin', 'admin', 'admin') : null,   // a staff admin: the app owner's account never has this menu
      ...navEnd())];
}

// A business's menu, in place of your own while one of your businesses is open: only what this member may use
// (bizSections). Lists and Edit page wait at the foot until its Contacts and its page have them.
function bizMenu({ b, mode }) {
  const at = {}; bizSections(b).forEach(s => { at[s.key] = s; });
  const item = (key, label, ic) => at[key] ? navItem(at[key].href, label, ic, key === mode || at[key].modes.includes(mode)) : null;
  return [navBackRow(), h('div', { class: 'side-biz' }, navLogo(b, 'side-logo'), h('strong', { text: b.name })), navSearch(),
    navNav(navItem('#/b/' + b.handle + '/manage', 'nav.biz_page', 'building', mode === 'manage'),
      item('team', 'dash.team', 'key'), item('contacts', 'nav.biz_contacts', 'contacts'), item('inbox', 'biz.inbox', 'inbox'),
      ...navGroup('nav.g_we_run', item('events', 'dash.events', 'events'), item('promos', 'nav.biz_wires', 'wire'))),
    h('div', { class: 'side-foot' }, navHelp(), item('lists', 'dash.lists', 'lists'), item('edit', 'biz.edit', 'pen'))];
}

// The number of open reports, beside Reports in the app owner's account's menu (new-look 58 part 3): none when there are
// none, when it couldn't be read, and while the lock is up. Read as an App admin page opens, after the lock, at most twice
// a minute; the Reports page says the number itself, and a read that was already on its way then changes nothing.
let openReports = null, reportsAt = 0;
const reportCount = () => openReports ? h('span', { class: 'navcount', text: String(openReports), 'aria-label': t('reports.open_count', { count: openReports }) }) : null;
function setOpenReports(n) {
  openReports = n || null; reportsAt = Date.now();
  const a = document.querySelector('#side a[href="#/admin/reports"]');
  if (a) { a.querySelectorAll('.navcount').forEach(x => x.remove()); a.append(reportCount() || ''); }
}
async function readOpenReports() {
  const at = reportsAt = Date.now();
  const r = await read(s => sb.rpc('admin_reports_open_count').abortSignal(s));
  if (reportsAt === at) setOpenReports(r.state === 'answered' ? r.data : null);
}

// The App admin menu. An item is black on its own address and everything under it.
function adminMenu() {
  const [r, a, b] = route();
  const cur = r !== 'admin' ? '' : a === 'wire' ? ({ claims: 'claims', cover: 'cover', covers: 'cover', tastemakers: 'taste' }[b] || 'pen')
    : ['flags', 'roles', 'blocked', 'private', 'feedback', 'reports', 'stats', 'jobs'].includes(a) ? a : 'join';
  const item = (id, to, key, ic, extra) => navItem('#/admin' + to, key, ic, cur === id, extra);
  return [adm.backoffice ? null : navBackRow(), h('p', { class: 'side-label', i18n: 'nav.admin' }),
    navNav(...navGroup('nav.g_people', item('join', '', 'admin.heading', 'contacts'), item('flags', '/flags', 'aflags.heading', 'flag'), item('roles', '/roles', 'roles.heading', 'star'),
        item('blocked', '/blocked', 'blocked.heading', 'blocked'), adm.backoffice ? item('private', '/private', 'admin.private_heading', 'lock') : null),
      ...navGroup('nav.wire', item('pen', '/wire', 'wire.pen', 'wire'), item('claims', '/wire/claims', 'aclaims.heading', 'claim'), item('cover', '/wire/cover', 'cover.heading', 'cover'),
        item('taste', '/wire/tastemakers', 'tm.heading', 'taste')),
      ...navGroup('nav.g_app', item('feedback', '/feedback', 'feedback.inbox', 'boards'),
        adm.backoffice ? item('reports', '/reports', 'reports.heading', 'reports', reportCount()) : null, item('stats', '/stats', 'stats.heading', 'stats'), item('jobs', '/jobs', 'admin.jobs_nav', 'clock'))),
    h('div', { class: 'side-foot' }, navHelp(), ...(adm.backoffice ? navEnd() : []))];
}

// The phone's header: the menu button, where you are, and search (none in App admin)
function phoneBar() {
  const kind = menuKind(), o = kind === 'biz' ? openBiz() : null;
  return h('div', { class: 'mbar' },
    h('button', { class: 'menu', 'aria-label': t('nav.menu'), onclick: openDrawer }, icon('menu', 20), fbNotice || unseenNotes ? h('span', { class: 'navdot', 'aria-hidden': 'true' }) : null),
    kind === 'admin' ? h('a', { href: '#/admin', class: 'mbar-label', i18n: 'nav.admin' })
      : o ? h('a', { href: '#/b/' + o.b.handle + '/manage', class: 'mbar-biz' }, navLogo(o.b, 'nav-logo'), h('strong', { text: o.b.name }))
      : h('a', { href: '#/profile', class: 'dymo small' }, t('app.title')),
    kind === 'admin' ? null : h('a', { href: '#/search', class: 'menu', 'aria-label': t('search.heading') }, icon('search', 20)));
}
// The businesses arrived, or changed, after the page was drawn, so another menu belongs here (or this one's name, logo or
// items changed): draw the menu and the header again, keeping what was typed in search and where the focus was.
function redrawFrame(side) {
  const bar = document.querySelector('.mbar'), at = document.activeElement, box = side.querySelector('.side-search input'), now = sidebar();
  const inSide = side.contains(at), inBar = bar && bar.contains(at), newBox = now.querySelector('.side-search input');
  if (box && newBox) newBox.value = box.value;
  side.replaceWith(now);
  const newBar = phoneBar(); if (bar) bar.replaceWith(newBar);
  const to = inSide ? (at === box && newBox) || (at.matches('.speaker') && [...now.querySelectorAll('.speaker')].find(b => b.getClientRects().length)) || now.querySelector('.side-nav a') : inBar ? newBar.querySelector('.menu') : null;
  if (to) to.focus({ preventScroll: true });
}

// My businesses (ticket 10): under Profile, each business you're an admin or team member of, by logo and name, opening its
// dashboard (#/b/<handle>/manage), where its own menu takes over. More than BIZ_FOLD fold behind "N more". A small "+" adds another; with none, a full "+ Add a business" line. If the lookup fails the menu
// says so with Try again, never a wrong list or "+ Add a business" as if you had none. myBiz: undefined until the
// first lookup answers, null if it couldn't be checked, else the list (myTeamBusinesses). Checked again at most once a
// minute, and straight away after it failed or after you made a business (myBizAt = 0).
const BIZ_FOLD = 3;
const ADD_BIZ = '#/contacts/businesses/new';
const BIZ_TOOLS = ['manage', 'contacts', 'inbox', 'stats', 'promos', 'new-event', 'edit', 'team', 'network'];
let myBiz, myBizAt = 0, myBizLoading = null, bizUnfolded = false;
function refreshMyBiz(focus) {
  if (!myBizLoading) myBizLoading = myTeamBusinesses().catch(() => null).then(list => {
    myBiz = list; myBizAt = Date.now(); myBizLoading = null;
    const side = document.getElementById('side'); if (!side) return;
    if (frameKey() !== frameDrawn) { redrawFrame(side); return; }
    const el = side.querySelector('.navbiz'); if (!el) return;
    const had = focus || el.contains(document.activeElement), now = navBiz();
    el.replaceWith(now);
    if (had) { const x = now.querySelector('a,button'); if (x) x.focus(); }   // after Try again, focus goes to what replaced it
  });
  return myBizLoading;
}
// A business's sections, for its dashboard and the menu: only those this member may use. Inbox, Team and Edit page
// are for admins. `modes` are the #/b/<handle>/<mode> screens that light the section in the menu.
function bizSections(b) {
  const admin = b.role === 'admin', at = '#/b/' + b.handle;
  return [
    { key: 'events', label: 'dash.events', href: '#/events/by/' + b.handle, modes: ['new-event'] },
    { key: 'promos', label: 'dash.promos', href: at + '/promos', modes: ['promos', 'stats'] },
    { key: 'lists', label: 'dash.lists', href: '#/contacts/lists/of/' + b.id, modes: [] },
    { key: 'contacts', label: 'dash.contacts', href: at + '/contacts', modes: ['contacts'] },
    admin ? { key: 'inbox', label: 'biz.inbox', href: at + '/inbox', modes: ['inbox'] } : null,
    admin ? { key: 'team', label: 'dash.team', href: at + '/team', modes: ['team', 'network'] } : null,
    admin ? { key: 'edit', label: 'biz.edit', href: at + '/edit', modes: ['edit'] } : null].filter(Boolean);
}
// The business of yours whose dashboard, tools or lists are open, if any: { b, mode }
function openBiz() {
  if (!myBiz) return null;
  const [r, arg, sub, id] = route();
  if (r === 'b' && arg && BIZ_TOOLS.includes(sub)) { const b = myBiz.find(x => (x.handle || '').toLowerCase() === arg.toLowerCase()); return b ? { b, mode: sub } : null; }
  if (r === 'contacts' && arg === 'lists' && sub === 'of') { const b = myBiz.find(x => x.id === id); return b ? { b, mode: 'lists' } : null; }
  if (r === 'events' && arg === 'by' && sub) { const b = myBiz.find(x => (x.handle || '').toLowerCase() === sub.toLowerCase()); return b ? { b, mode: 'events' } : null; }
  return null;
}
function navBiz() {
  const wrap = h('div', { class: 'navbiz' });
  if (myBiz === undefined) return wrap;
  if (myBiz === null) {
    wrap.append(h('p', { class: 'navbiz-failed', role: 'alert' }, h('span', { i18n: 'nav.biz_failed' }), ' ',
      h('button', { type: 'button', class: 'link', i18n: 'common.try_again', onclick: () => refreshMyBiz(true) })));
    return wrap;
  }
  if (!myBiz.length) {
    wrap.append(h('a', { href: ADD_BIZ, class: 'nav-item navbiz-add', onclick: closeDrawer }, icon('plus', 18), h('span', { i18n: 'nav.add_business' })));
    return wrap;
  }
  const many = myBiz.length > BIZ_FOLD;
  const shown = many && !bizUnfolded ? myBiz.slice(0, BIZ_FOLD) : myBiz;
  shown.forEach(b => wrap.append(h('a', { href: '#/b/' + b.handle + '/manage', class: 'nav-item navbiz-item', onclick: closeDrawer },
    navLogo(b, 'nav-logo'), h('span', { text: b.name }), icon('next', 18))));
  wrap.append(h('div', { class: 'navbiz-foot' },
    many ? h('button', { type: 'button', class: 'link navbiz-more', 'aria-expanded': bizUnfolded ? 'true' : 'false',
      text: bizUnfolded ? t('nav.biz_fewer') : t('nav.biz_more', { count: myBiz.length - shown.length }),
      onclick: () => { bizUnfolded = !bizUnfolded; const el = document.querySelector('#side .navbiz'); if (el) { el.replaceWith(navBiz()); const m = document.querySelector('#side .navbiz-more'); if (m) m.focus(); } } }) : null,
    h('a', { href: ADD_BIZ, class: 'navbiz-plus', 'aria-label': t('nav.add_business'), title: t('nav.add_business'), onclick: closeDrawer }, h('span', { class: 'navbiz-plusbox' }, icon('plus', 16)))));
  return wrap;
}

// Edit screens: once something changes, Save and Cancel stay pinned at the top,
// and leaving without saving asks first. A form fires 'saved' once its save has gone
// through, so a slow save never counts as unsaved, and so the Save pinned here can be heard (sound.js); page() drops the guard of the screen
// it replaces, so a screen shown without a hash change can't inherit it. It fires 'notsaved' when Save stopped before
// saving anything (a warning cancelled), so leaving asks again, and 'saving' when the save starts later than Save was
// pressed (a warning read and confirmed), so the time spent reading doesn't count as saving.
let leaveGuard = null;
function editBar(form, cancel) {
  let dirty = false, saving = false, timer = null;
  const started = () => { saving = true; clearTimeout(timer); timer = setTimeout(() => { saving = false; }, 8000); };
  const bar = h('div', { class: 'savebar', hidden: true },
    h('span', { class: 'savebar-note', i18n: 'edit.unsaved' }),
    h('div', { class: 'btns' },
      cancel ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.cancel', onclick: () => {
        dirty = false; if (cancel === 'back') history.back(); else location.hash = cancel; } }) : null,
      h('button', { type: 'button', class: 'btn small', i18n: 'common.save', onclick: () => form.requestSubmit() })));
  const mark = () => { if (!dirty) { dirty = true; bar.hidden = false; } };
  form.addEventListener('input', mark);
  form.addEventListener('change', mark);
  form.addEventListener('submit', started, true);
  form.addEventListener('saving', started);
  form.addEventListener('saved', () => { dirty = false; bar.hidden = true; });
  form.addEventListener('notsaved', () => { clearTimeout(timer); saving = false; });
  leaveGuard = () => dirty && !saving;
  return bar;
}

// Saves from the event and series edit forms (hidden events 10). A save sends the `rev` its row had when the form opened
// (null when it had none) and asks for the row back. The database refuses it (FS409) when the row has changed since, and
// answers with no row when the row is gone (a series edit removes nights nobody has answered). The form then says so in
// `line`, keeps everything typed, and offers Reload, which opens it again without asking.
// whileLocked: from the press until its answer nothing in the form can be changed or pressed, so there is never a second
// save, or a change made after the save was read (Tim, 23 Dec: "Lock the form"). Every control is disabled, and inert
// covers what arrives meanwhile (place results still being looked up).
async function whileLocked(form, write, free) {   // free: a button that can still be pressed meanwhile
  const at = document.activeElement, off = [...form.elements].filter(el => !el.disabled && el !== free);
  off.forEach(el => { el.disabled = true; }); form.inert = !free;
  try { return await write(); } finally {
    off.forEach(el => { el.disabled = false; }); form.inert = false;
    if (form.contains(at)) at.focus({ preventScroll: true });   // a disabled control loses the focus
  }
}
// What a save's answer means: true when it went through; otherwise it has said why
function savedOrSaid(form, line, { data, error }, key, reload) {
  const stale = error ? error.code === 'FS409' : !(data && data.length);
  if (error && !stale) { fail(error); return false; }
  if (!stale) { form.dispatchEvent(new Event('saved')); return true; }
  if (!form.isConnected) { flash(t(key), 'bad', 8000); return false; }   // they left before the answer: the form's own line is gone with it
  line.replaceChildren(h('span', { i18n: key }), ' ', h('button', { type: 'button', class: 'btn small', i18n: 'common.reload', onclick: reload }));
  form.dispatchEvent(new Event('notsaved'));
  line.scrollIntoView({ block: 'center' });   // Save is also in the bar at the top, far from this line
  return false;
}

// "Until" can't be before the first night (review-fixes 65; the database refuses it). `first` is the field that sets the
// first night, and firstDay() its date as YYYY-MM-DD ('' when nothing repeats). Until's min follows it, and the line in
// `err` goes once the dates are right. Answers a check to run on submit, before anything is sent: false when it said so.
// A browser that holds the field to its min never sends the submit, so its own bubble is replaced by the same line.
function untilAfter(until, first, firstDay, err) {
  let said = false;
  const early = () => !!until.value && !!firstDay() && until.value < firstDay();
  const say = () => { said = true; err.replaceChildren(h('span', { i18n: 'series.until_before_first' }));
    until.focus({ preventScroll: true }); err.scrollIntoView({ block: 'center' }); };   // Until is far above the line, and Save is also in the bar at the top
  const follow = () => { until.min = firstDay(); if (said && !early()) { said = false; err.replaceChildren(); } };
  [first, until].forEach(el => ['input', 'change'].forEach(on => el.addEventListener(on, follow)));
  until.addEventListener('invalid', e => { if (early()) { e.preventDefault(); say(); } });
  follow();
  return { follow, ok: form => { if (!early()) return true; say(); form.dispatchEvent(new Event('notsaved')); return false; } };
}

// ---------- navigations (review-fixes 39) ----------
// Each render() starts a navigation, and starting one makes every earlier one stale. The screen is drawn only through a
// navigation (nav.page, nav.show, nav.whole), and a stale one's draw does nothing: the screen, the menu, the leave guard,
// focus and scroll stay as the current navigation has them. A stale navigation can't move the address either (nav.go,
// nav.swap). A view takes its navigation with here() before its first await: render() runs each view inside nav.run(),
// where here() answers that navigation; anywhere else here() answers the current one. A view calls another view, or
// itself (a redraw after a save, Try again), through nav.run(() => …), which does nothing once the navigation is stale.
// Helpers that draw are handed the view's page. tools/nav_check.py checks that every draw goes this way.
// A redraw after a small action is nav.run(() => view(…), 'again') (review-fixes 23): the screen stays as it is while
// the view reads again (its "Loading…" line isn't drawn, so the page never shrinks and jumps to the top), and once the
// new screen is drawn the window goes back to where it was.
// On a computer a card opens over the page you're on (nav.show, new-look 04). The card's navigation keeps that page's as its
// base: the page's own is still live, so what it was reading still arrives and draws beneath the card, and closing the card
// makes it the current one again, with nothing drawn or read (nav.resume). While it's beneath, the page can't move the
// address: nav.go and nav.swap wait until the card closes, and nav.address keeps what its address has become.
let navNow = null, navIn = null;
let asking = null;   // what an open card of yours asks (askOverCard); it ends with the navigation
const addressNow = () => location.hash || '#/profile';
// Does a box on the page hold something the person put there and hasn't saved? Then the page stays as it is. Each box is
// compared with what it held before it was first touched; `saved`, on a form, makes what's in it now the start. Words in a search box aren't anything to save.
const boxHeld = x => ['checkbox', 'radio'].includes(x.type) ? x.checked : x.value ?? (x.textContent.trim() && x.innerHTML);
const heldFirst = new WeakMap(), touched = new WeakSet(), BOXES = 'input,textarea,select,[contenteditable]';
const boxIn = e => e.target.closest && e.target.closest(BOXES);
['focusin', 'beforeinput'].forEach(on => document.addEventListener(on, e => { const x = boxIn(e); if (x && !touched.has(x)) heldFirst.set(x, boxHeld(x)); }, true));
['input', 'change'].forEach(on => document.addEventListener(on, e => { const x = boxIn(e); if (!x) return; touched.add(x);
  if (!heldFirst.has(x)) heldFirst.set(x, ['checkbox', 'radio'].includes(x.type) ? !x.checked : x.defaultValue ?? ''); }, true));   // never focused: a switch in Safari
document.addEventListener('saved', e => { if (e.target.querySelectorAll) e.target.querySelectorAll(BOXES).forEach(x => heldFirst.set(x, boxHeld(x))); }, true);
const typedBeneath = () => !!(leaveGuard && leaveGuard()) || [...app.querySelectorAll(BOXES)].some(x => x.type !== 'search' && !x.closest('.filtersheet') && touched.has(x) && boxHeld(x) !== heldFirst.get(x));
// The page a card is over: { nav, at: its address, crossed: the window has been narrower than a pop-up needs since,
// old: a request that came up over the card (asks.js) put it out of date, so it's read again as the card closes }. Answers
// it for a card's address, and for the page's own address when the card is closing and the page is there to go back to.
function beneath() {
  if (!navNow || !session || !me || held || closed) return null;
  const base = navNow.base;
  if (SHOWS.test(location.hash)) return base || (wideShow() && pageUnder() && !SHOWS.test(navNow.at) ? { nav: navNow, at: navNow.at, crossed: false } : null);
  return base && base.at === addressNow() && !base.crossed && !(base.old && !base.nav.due && !typedBeneath()) && wideShow() && pageUnder() && !base.at.startsWith('#/admin') ? base : null;
}
const isLoadingLine = kids => kids.length === 1 && kids[0] instanceof Element && kids[0].matches('p.hint') && kids[0].textContent === t('common.loading');
const backToLink = to => { const a = to && document.activeElement === document.body && app.querySelector(`main a[href="${CSS.escape(to)}"]`); if (a) a.focus({ preventScroll: true }); };
function startNav() {
  stopAsks();
  const nav = { at: addressNow(), over: beneath(), base: null, due: null };
  if (nav.over && SHOWS.test(location.hash)) nav.base = nav.over;
  let keep = null, draws = 0;   // keep: the scroll position to put back, while a redraw is under way; draws: screens drawn
  const under = () => navNow !== nav && !!navNow.base && navNow.base.nav === nav;   // a card is over it
  nav.live = () => navNow === nav || under();
  nav.run = (fn, again) => { if (!nav.live()) return; if (again === 'again') return redraw(fn); const was = navIn; navIn = nav; try { return fn(); } finally { navIn = was; } };
  // A redraw that ends (or throws) without drawing a screen, say its read failed: the old screen, whose controls the
  // action may have left disabled, gives way to "Couldn't connect" with Try again, and nothing is kept for later draws
  const redraw = fn => {
    keep = { y: window.scrollY };
    const before = draws, was = navIn; navIn = nav;
    let out;
    const done = () => { if (draws !== before) return; keep = null;
      if (nav.live()) { drawPage(loadFailedCard(() => nav.run(fn, 'again'))); draws++; } };
    try { out = fn(); } catch (e) { done(); throw e; } finally { navIn = was; }
    Promise.resolve(out).then(done, e => { done(); console.error(e); });
    return out;
  };
  nav.page = (...kids) => nav.run(() => {   // true when drawn
    if ((keep || nav.base) && isLoadingLine(kids)) return true;
    const k = keep; keep = null; draws++;
    if (!under()) { nav.base = null; closeShow(); }
    drawPage(...kids); pageAt = under() ? navNow.base.at : addressNow();
    if (k) window.scrollTo(0, k.y);
    if (k && k.from) backToLink(k.from);
    return true;
  });
  nav.stay = (y, from) => { keep = { y, from }; };   // from: the card's address that closed; its link gets the focus back
  nav.show = (...a) => nav.run(() => { keep = null; draws++; if (drawShow(...a)) behind(); return true; });
  // what a card's address says instead of its card (it couldn't be read, it's gone): over a page, that's in the pop-up too
  nav.instead = (title, ...kids) => nav.base ? nav.show('#/profile', title, ...kids) : nav.page(...kids);
  // a card opened from its own address has no page to be over: your profile is drawn behind it
  const behind = () => {
    const back = Object.assign({}, nav);
    back.live = () => nav.live() && !!showing;
    back.run = fn => { if (!back.live()) return; const was = navIn; navIn = back; try { return fn(); } finally { navIn = was; } };
    back.page = (...kids) => back.run(() => { drawPage(...kids); pageAt = '#/profile'; return true; });
    back.run(() => profileReadView());
  };
  nav.whole = (...nodes) => nav.run(() => { keep = null; draws++; navNow.base = null; closeShow(); pageAt = null; app.replaceChildren(...nodes); return true; });
  const move = fn => nav.run(() => { if (under()) nav.due = fn; else fn(); });
  nav.go = to => move(() => { location.hash = to; });
  nav.swap = to => move(() => { location.replace(to); });
  nav.address = to => nav.run(() => {   // the same page, under another address
    if (!under()) { if (location.hash !== to) history.replaceState(null, '', to); return; }
    navNow.base.at = pageAt = to; const x = showing && showing.querySelector('.showtop a'); if (x) x.setAttribute('href', to);
  });
  // the card over this page has closed: the page as it was, and the focus where it was (on the card's link if that's gone)
  nav.resume = () => {
    const from = showAt; navNow = nav; nav.at = addressNow();
    closeShow(true); backToLink(from);
    const due = nav.due; nav.due = null; if (due) due();
  };
  navNow = nav;
  return nav;
}
const here = () => navIn || navNow;
startNav();   // the screens boot draws before the first render() (the words or the first reads couldn't load)

let leftAt = null;   // where the focus was, and the caret, when the page was last drawn over (settle)
function drawPage(...kids) {
  const caret = getSelection(); leftAt = { el: document.activeElement, node: caret && caret.focusNode, offset: caret && caret.focusOffset };
  closeDrawer();
  leaveGuard = null;
  if (!me && !onCard()) { app.replaceChildren(header(), h('main', { class: 'wrap' }, ...kids)); app.querySelectorAll('form[data-guard]').forEach(f => f.prepend(editBar(f, f.dataset.guard))); return; }
  app.replaceChildren(h('div', { class: 'shell' }, sidebar(), h('div', { class: 'scrim', onclick: closeDrawer }),
    h('div', { class: 'content' }, phoneBar(), h('main', { class: 'wrap' }, feedbackBanner(), ...kids))));
  app.querySelectorAll('form[data-guard]').forEach(f => f.prepend(editBar(f, f.dataset.guard)));
}

// ---------- signed out ----------
// The captcha on the sign-in box (review-fixes 31): Cloudflare Turnstile, only when config.js has TURNSTILE_SITE_KEY.
// Without a key nothing is loaded and nothing is sent. With one, the script is loaded on the sign-in screen only, and the
// box never dies on our side: Submit waits at most CAPTCHA_WAIT for a token, then sends without one and the server decides.
const CAPTCHA_WAIT = 8000;
const TURNSTILE_SRC = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
const captchaKey = () => String((window.FS_CONFIG || {}).TURNSTILE_SITE_KEY || '').trim();
let turnstileLoading = null;
function loadTurnstile() {
  if (window.turnstile) return Promise.resolve(window.turnstile);
  return turnstileLoading = turnstileLoading || new Promise((ok, no) => {
    const s = document.createElement('script');
    s.src = TURNSTILE_SRC; s.async = true;
    s.onload = () => window.turnstile ? ok(window.turnstile) : no(new Error('turnstile missing'));
    s.onerror = () => { turnstileLoading = null; s.remove(); no(new Error('turnstile blocked')); };
    document.head.append(s);
  });
}
// One widget. box.token() answers its token, or null once it has failed or CAPTCHA_WAIT has passed; box.drop() removes it.
// A token works once, so the sign-in form makes a fresh box after every request.
let captchaNow = null;   // the one widget on screen; a redrawn sign-in screen (a new language) removes the last one
function captchaBox(key) {
  if (captchaNow) captchaNow.drop();
  const box = captchaNow = h('div', { class: 'captcha' });
  let id = null, token = null, failed = false, dropped = false, waiting = [];
  const answer = v => { const w = waiting; waiting = []; w.forEach(f => f(v)); };
  loadTurnstile().then(ts => {
    if (dropped) return;
    id = ts.render(box, { sitekey: key, language: locale() === 'es-419' ? 'es' : locale(), theme: 'light', size: 'flexible',
      callback: v => { token = v; failed = false; answer(v); },
      'expired-callback': () => { token = null; },
      'error-callback': () => { token = null; failed = true; answer(null); } });
  }).catch(() => { failed = true; answer(null); });
  box.token = () => token ? Promise.resolve(token) : failed ? Promise.resolve(null)
    : new Promise(ok => { waiting.push(ok); setTimeout(() => ok(null), CAPTCHA_WAIT); });
  box.drop = () => { dropped = true; answer(null); if (id != null && window.turnstile) { try { window.turnstile.remove(id); } catch (e) {} } id = null; };
  return box;
}
// What a refused sign-in email means. Each is one list, so a code the staging probe finds is added in one line.
const NO_ACCOUNT_CODES = ['signup_disabled', 'otp_disabled'];
const isNoAccount = e => NO_ACCOUNT_CODES.includes(e.code) || /signups? not allowed/i.test(e.message || '');
const CAPTCHA_CODES = ['captcha_failed'];
const isCaptchaRefused = e => CAPTCHA_CODES.includes(e.code) || /captcha/i.test(e.message || '');
const isTooMany = e => e.status === 429 || /rate limit/i.test(e.message || '') || e.code === 'over_email_send_rate_limit';

// The email a code has gone to, while its code is waited for: a sign-in screen drawn again (a new language) shows the code
// step for it. In memory only, never stored. "Use a different email" and a finished sign-in clear it.
let codeSentTo = null;
function signInView(notice) {
  const nav = here(), { page } = nav;
  const email = h('input', { type: 'email', required: true, autocomplete: 'email', value: codeSentTo || '' });
  const emailField = field('signin.email', email);   // kept between draws, with what was typed and what's wrong with it
  let sentTo = codeSentTo, captcha = null;
  const dropCaptcha = () => { if (captcha) captcha.drop(); captcha = null; };
  const form = h('form', { class: 'card pinned centred newform signin' });
  const askEmail = () => {
    dropCaptcha();
    const key = captchaKey();
    captcha = key ? captchaBox(key) : null;
    form.replaceChildren(...[
      h('h1', { i18n: 'signin.heading' }),
      notice ? h('p', { class: 'error', text: notice }) : null,
      h('p', { class: 'typed', i18n: 'signin.intro' }),
      emailField,
      captcha,
      h('button', { class: 'btn block', type: 'submit', i18n: 'signin.button' }),
      h('p', { class: 'hint' }, t('signin.notmember') + ' ', h('a', { href: '../join.html', i18n: 'signin.join' })),
      h('p', { class: 'hint' }, h('a', { href: '#/help/getting-started', i18n: 'help.getting_started' })),
      legalLinks()].filter(Boolean));
    form.onsubmit = async e => {
      e.preventDefault(); fieldError(email);
      const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
      sentTo = email.value.trim();
      const options = { shouldCreateUser: true, emailRedirectTo: location.origin + location.pathname };
      const captchaToken = captcha ? await captcha.token() : null;
      if (captchaToken) options.captchaToken = captchaToken;
      const { error } = await sb.auth.signInWithOtp({ email: sentTo, options });
      btn.disabled = false;
      dropCaptcha();   // a token works once: the email step always comes back with a fresh widget
      if (error) {
        // rate limiting wins over both of the others
        const words = isTooMany(error) ? 'signin.too_many' : isCaptchaRefused(error) ? 'signin.captcha_failed' : isNoAccount(error) ? 'signin.no_account' : null;
        if (words) { notice = null; askEmail(); fieldError(email, t(words)); return; }
        if (captchaKey()) askEmail();   // a fresh widget; with no captcha the screen stays as it was
        return fail(error);
      }
      notice = null;   // the email went: the page's words (an expired link) don't come back with "Use a different email"
      if (nav.live()) codeSentTo = sentTo;   // not from a screen already drawn again while the email was on its way
      askCode();
    };
  };
  const askCode = () => {
    const code = h('input', { inputmode: 'numeric', autocomplete: 'one-time-code', maxlength: 10 });   // no pattern: a code typed with spaces is fine
    form.replaceChildren(
      h('h1', { i18n: 'signin.code_heading' }),
      h('p', { class: 'typed', i18n: 'signin.sent' }),
      field('signin.code_label', code),
      h('button', { class: 'btn block', type: 'submit', i18n: 'signin.code_button' }),
      h('p', { class: 'hint' }, h('button', { type: 'button', class: 'link', i18n: 'signin.other_email', onclick: () => { codeSentTo = null; askEmail(); } })));
    form.onsubmit = async e => {
      e.preventDefault(); fieldError(code);
      const token = code.value.replace(/\s/g, '');
      if (!token) return;
      const btn = form.querySelector('button[type=submit]'); btn.disabled = true;
      const { error } = await sb.auth.verifyOtp({ email: sentTo, token, type: 'email' });
      btn.disabled = false;
      if (error) fieldError(code, t('signin.code_bad'));
    };
    code.focus();
  };
  if (codeSentTo) askCode(); else askEmail();
  page(form);
}

function waitingView() {
  const nav = here(), { page } = nav;
  page(h('section', { class: 'card pinned centred newform' }, h('h1', { i18n: 'waiting.heading' }), h('p', { class: 'typed', i18n: 'waiting.body' })));
}

// ---------- profile: who you are, ways to reach you and who sees what, with the switches right here ----------
// A save that failed under a switch or a choice: the words show there (savesItself). An account that's gone or on hold
// turns the app to its own page, which says so: null, so nothing more is said. Any other: false.
const notKept = error => { if (isGone(error) || (held && isOnHold(error))) { fail(error); return null; } console.error(error); return false; };
// "That didn’t save" under a switch or a choice, and read out: show(box) puts it there, clear() takes it away. When the
// row has left the page (they went on before the answer came), the ordinary message says it instead.
function notSavedNote(row) {
  let note = null, by = null;
  const clear = () => { if (note) { note.remove(); by.removeAttribute('aria-describedby'); note = null; } };
  return { clear, show: box => {
    clear();
    if (!row.isConnected) return flash(t('common.error'), 'bad');
    note = hintFor(by = box, 'settings.not_saved', null, 'p'); note.className = 'notsaved'; note.setAttribute('role', 'alert');
    row.after(note);
  } };
}
// Boxes that save as soon as one is changed. All of them wait for the answer; when it didn't save, back() puts them back
// and the words show under `row`. Answers changed(box, save), and save() answers true when it worked
// (null: it didn't, and the app has said so itself).
function savesItself(row, boxes, back) {
  const note = notSavedNote(row);
  return async (box, save) => {
    const had = document.activeElement === box;
    note.clear();
    boxes.forEach(x => { x.disabled = true; });
    const ok = await save();
    boxes.forEach(x => { x.disabled = false; });
    if (ok) flash(t('common.saved')); else { back(); if (ok !== null) note.show(box); }
    if (had && document.activeElement === document.body) box.focus();   // a box that can't be used for a moment loses the focus
    return ok;
  };
}
// A switch as a box and its row. sub is the line under its label: words, or words with a link in them
function switchParts(label, on, sub) {
  const box = h('input', { type: 'checkbox', role: 'switch', checked: !!on });
  return [box, h('label', { class: 'switchrow' }, h('span', { class: 'swlabel' }, label, sub ? h('span', { class: 'hint' }, sub) : null), box, h('span', { class: 'sw', 'aria-hidden': 'true' }))];
}
// A switch that saves as soon as it's flipped. save(on) returns true when it worked. The words of a failed save go in
// after the row, so the row has to be in the page by then.
function switchRow(label, on, save, sub) {
  const [box, row] = switchParts(label, on, sub);
  const changed = savesItself(row, [box], () => { box.checked = !box.checked; });
  box.onchange = () => changed(box, () => save(box.checked));
  return row;
}
// Who can find you (new-look 104): the three choices, and the "Find me by email" switch under them. The one control for
// Settings, the first-time form and the profile. What differs:
//   save         Settings and the profile: each change saves at once. save({ find_level }) or save({ find_by_email }), only
//                what changed, answers true when it worked. Without it nothing is saved, and el.value() is what to save.
//   nobodyHint   the switch's line while the third choice is picked, as a key. Without it the line never changes.
//   hint         the switch's line otherwise, as a key: the profile's is shorter.
// With the third choice picked the switch shows off and can't be pressed; what it was stays, and any other choice shows it.
function findControl(p, { save, nobodyHint, hint: hintKey = 'profile.find_email_hint' } = {}) {
  const LEVELS = [['anyone', 'profile.find_anyone', 'profile.find_anyone_hint'], ['exact', 'profile.find_handle'], ['nobody', 'profile.find_nobody', 'profile.find_nobody_hint']];
  let level = LEVELS.some(([v]) => v === p.find_level) ? p.find_level : 'exact', byEmail = !!p.find_by_email;
  const radios = LEVELS.map(([v]) => h('input', { type: 'radio', name: 'find_level', value: v }));
  const hint = h('span');
  const [box, row] = switchParts(t('profile.find_email'), false, hint);
  box.name = 'find_by_email';
  const draw = () => {
    const off = level === 'nobody';
    radios.forEach(r => { r.checked = r.value === level; });
    box.checked = byEmail && !off; box.disabled = off;
    hint.textContent = t(off && nobodyHint || hintKey);
  };
  const choices = h('div', { role: 'radiogroup', 'aria-label': t('profile.find_heading') }, LEVELS.map(([, key, sub], i) =>
    h('label', { class: 'ch' }, radios[i], h('span', {}, h('span', { i18n: key }), sub ? h('span', { class: 'hint', i18n: sub }) : null))));
  const all = [...radios, box], picked = savesItself(choices, all, draw), flipped = savesItself(row, all, draw);
  radios.forEach(r => r.addEventListener('change', async () => {
    if (!save || await picked(r, () => save({ find_level: r.value }))) level = r.value;
    draw();
  }));
  box.addEventListener('change', async () => {
    const on = box.checked;
    if (!save || await flipped(box, () => save({ find_by_email: on }))) byEmail = on;
    draw();
  });
  draw();
  const el = h('div', { class: 'findctl' }, choices, row);
  el.value = () => ({ find_level: level, find_by_email: byEmail });
  return el;
}
// Saves who can find you, only what changed: findControl's save on the profile and in Settings
async function saveFind(v) {
  const { error } = await sb.from('profiles').update(v).eq('id', me.id);
  if (error) return notKept(error);
  Object.assign(me, v);
  if (v.find_level) { me.searchable = v.find_level === 'anyone'; track('find_level_' + v.find_level); } else track('setting_find_by_email' + (v.find_by_email ? '_on' : '_off'));
  return true;
}
// A line of words with a link where it says {link}
const withLink = (key, link) => { const [before, after] = t(key).split('{link}'); return [before, link, after]; };

// ---------- your profile, at #/profile (new-look 04) ----------
// `at`: the section to open, for a link that leads to it (#/profile/birthday)
function profileReadView(at) {
  const nav = here(), { page } = nav, p = me, edit = editInPlace(nav);
  const birthday = birthdaySection(edit), ways = waysSection(edit);
  page(h('section', { class: 'card pinned mypage' },
    oldPhotoSpot(),
    h('div', { class: 'mypage-cols' },
      h('div', {},
        h('div', { class: 'mypage-top' }, avatar(p, 'lg'),
          edit.opener(h('button', { type: 'button', class: 'btn small ghost withicon', id: 'you-edit', 'aria-labelledby': 'you-edit you-name', onclick: () => nav.go('#/profile/name') }, icon('pen', 14), h('span', { i18n: 'common.edit' })))),
        h('h1', { class: 'profname', id: 'you-name', text: fullName(p) }),
        p.aka ? h('p', { class: 'aka', text: t('profile.aka_line', { name: p.aka }) }) : null,
        h('p', { class: 'handle', text: '@' + p.handle }),
        roleSpot('p', { class: 'mypage-role' }, () => [mainRole(), me && me.company].filter(Boolean).join(' · ')),
        otherRolesLine(),
        p.city ? h('p', { class: 'hint mypage-city' }, icon('place', 13), h('span', { text: p.city })) : null,
        h('a', { class: 'btn block withsax', href: '#/card' }, icon('share', 16), h('span', { i18n: 'card.show_share_mine' })),
        citiesSection(nav, edit), birthday.el),
      h('div', { class: 'mypage-main' },
        h('section', { class: 'editsec titled', id: 'found', 'aria-labelledby': 'found-h' },
          h('div', { class: 'sechead' }, h('h2', { id: 'found-h', i18n: 'profile.found_heading' })),
          h('p', { class: 'label', 'aria-hidden': 'true', i18n: 'profile.find_heading' }),
          findControl(me, { save: saveFind, nobodyHint: 'profile.find_off', hint: 'profile.find_email_own' }),
          h('p', { class: 'hint' }, withLink('profile.found_same', h('a', { href: '#/settings/privacy', i18n: 'nav.settings' })))),
        ways.el,
        storySection(edit),
        h('p', { class: 'hint mypage-foot' }, icon('lock', 12), ' ', t('profile.who_sees') + sentenceGap(), h('a', { href: '#/settings/privacy', i18n: 'profile.who_sees_link' }))))));
  if (at === 'birthday') { birthday.open(); birthday.el.scrollIntoView({ block: 'center' }); }
}

// Your main city, on the profile (new-look 65c). One that was only ever typed, on no list of ours, shows as typed.
const mainCity = () => me.city && me.city_id ? cityLine({ name: me.city, country_code: me.country_code }) : null;
const cityButton = attrs => h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t(me.city ? 'cities.change_label' : 'cities.add_label'), i18n: me.city ? 'settings.change' : 'common.add', ...attrs });
function citiesSection(nav, edit) {
  const main = mainCity(), rest = key => [' ', h('span', { class: 'hint', text: '· ' + t(key) })];
  const others = cityTags(nav, edit.opener(h('button', { type: 'button', class: 'btn small ghost', i18n: 'cities.other_add', onclick: () => nav.go('#/profile/cities/add') })));
  return h('section', { class: 'editsec titled', id: 'cities', 'aria-labelledby': 'cities-h' },
    h('div', { class: 'sechead' }, h('h2', { id: 'cities-h', i18n: 'cities.heading' }), edit.opener(cityButton({ onclick: () => nav.go('#/profile/cities') }))),
    h('p', { class: 'cityline' }, me.city ? [h('strong', { text: main || me.city }), rest(main ? 'cities.main_line' : 'cities.not_ours_pick')] : t('cities.none')),
    h('h3', { class: 'cityothers', i18n: 'cities.other_heading' }), others.el, others.said, h('p', { class: 'hint', i18n: 'cities.other_hint' }));
}
// Your other cities as tags (new-look 103), on the profile and the cities page: only you ever see them. A tag's X takes the
// city off at once. `add` is the button after the tags. They're read again as the page opens, and nothing waits for them.
//   .el, .said   the tags, and the line for what didn't save, each to go where the page has it
//   .tell(r)     says how a change went (otherCities' answer), here or, once they've left the page, in the bar; true when it saved
function cityTags(nav, add) {
  const mine = otherCities(), own = !!session && session.user.id === me.id;   // someone else can have signed in under this page: theirs isn't read into it
  const el = h('div', { class: 'citytags', tabindex: '-1' }), said = h('div');
  const tell = r => {
    if (r.state === 'gone') return false;
    if (r.state === 'ok') { flash(t('common.saved')); return true; }
    if (r.error && notKept(r.error) === null) return false;
    const words = t({ limit: 'cities.limit', full: 'cities.full' }[r.state] || 'settings.not_saved');
    if (nav.live() && said.isConnected) said.replaceChildren(h('p', { class: 'notsaved', role: 'alert', text: words })); else flash(words, 'bad', 8000);
    return false;
  };
  const remove = async (c, at) => {
    said.replaceChildren();
    const done = mine.remove(c), xs = el.querySelectorAll('.cityx');
    (xs[at] || xs[at - 1] || [add, el.closest('section').querySelector('.othercity input')].find(b => b && !b.hidden && !b.disabled) || el).focus({ preventScroll: true });
    tell(await done);
  };
  const tag = (c, i) => { const words = mine.tag(c);
    return h('span', { class: 'citytag', 'data-key': c.id }, h('span', { text: words }), h('button', { type: 'button', class: 'cityx', 'aria-label': t('cities.remove', { city: words }), onclick: () => remove(c, i) }, icon('x', 16))); };
  const draw = () => {
    const on = document.activeElement, key = on && el.contains(on) && on !== add && on.closest('.citytag') ? on.closest('.citytag').dataset.key : null, was = on === add;
    el.replaceChildren(...own && mine.list ? mine.list.map(tag)
      : !own || mine.failed ? [h('div', { class: 'cityfail', role: 'alert' }, h('p', { i18n: 'app.load_failed' }), h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { if (!own) return location.reload(); el.focus({ preventScroll: true }); mine.load(); } }))]
      : [h('p', { class: 'hint', role: 'status', i18n: 'common.loading' })], add);
    if (was) add.focus({ preventScroll: true });
    else if (key) { const b = el.querySelector(`[data-key="${CSS.escape(key)}"] .cityx`); if (b) b.focus({ preventScroll: true }); }
  };
  if (own) { mine.drawn = draw; mine.load(); } else draw();
  return { el, said, tell, add: mine.add };
}

// Your profile as it is now: another device may have changed it since the app opened. What answers is the copy from then on.
async function readMe(uid) {
  const saves = roleSaves();
  const r = await read(s => sb.from('profiles').select(PROFILE_COLS).eq('id', uid).maybeSingle().abortSignal(s));
  if (r.state === 'answered' && !r.data) return { state: 'failed' };
  if (roleSaves() !== saves) return readMe(uid);   // a role saved meanwhile may not be in it
  if (r.state === 'answered' && session && session.user.id === uid && me && me.id === uid) Object.assign(me, r.data);
  return r;
}
// Your private details as they are now. What answers is the copy from then on.
async function readPriv(uid) {
  const r = await read(s => sb.from('profile_private').select('*').eq('id', uid).maybeSingle().abortSignal(s));
  if (r.state === 'answered' && session && session.user.id === uid) { priv = r.data; privLoaded = true; }
  return r;
}

// ---------- ways to reach you, and which of them are on your card ----------
// Whether a way is on the card, as the card's own read has it (20261229101249_card_way_switches.sql): its own switch, or
// until that was ever saved the older one that covered it
const CARD_WAYS = [...CHANNELS, 'linkedin'];
function onMyCard(shows, way, workId) {
  const s = shows || {}, each = s.work_emails;
  if (way === 'work_email') return each && typeof each === 'object' && !Array.isArray(each) ? each[workId] === true : s.work_email === true;
  if (way === 'email') return s.email === true;
  if (typeof s[way] === 'boolean') return s[way];
  return way === 'linkedin' || (typeof s.channels === 'boolean' ? s.channels : true);
}
const wayName = way => t(way === 'linkedin' ? 'profile.linkedin' : 'channel.' + way);
const workName = w => w.biz ? w.biz.name : w.business_typed || '';
// A whole web address: http or https, and a host (a space is asked about before this). Stricter than safeUrl, which only asks how it starts
const wholeUrl = v => { try { return !!safeUrl(v) && !!new URL(v).host; } catch (e) { return false; } };
// What's wrong with a way as typed, as a key, or null
const wayWrong = (way, v) => way !== 'linkedin' ? (looksLikePhone(v) ? 'profile.phone_rejected' : null)
  : /\s/.test(v) ? 'profile.linkedin_space' : v && !wholeUrl(v) ? 'profile.linkedin_web' : null;
// What's in the box, as it would be saved: a LinkedIn address typed without https:// (as the drawing has it) gets it
const wayTyped = (way, box) => way === 'linkedin' ? box.value.trim().replace(/^(?=([a-z0-9-]+\.)*linkedin\.com([/?#]|$))/i, 'https://') : cleanHandle(box.value);

function waysSection(edit) {
  const uid = me.id, myEmail = (session.user && session.user.email) || '';
  const mark = on => on ? h('span', { class: 'cardmark on' }, icon('check', 14), h('span', { i18n: 'profile.on_card' })) : h('span', { class: 'cardmark', i18n: 'profile.not_on_card' });
  const line = (label, value, end) => h('div', { class: 'wayline' }, h('div', {}, label, h('div', { class: 'wayval' }, value)), end);
  const label = text => h('div', { class: 'label', text });
  // a work email's business is beside the label on a computer and under the address on a phone: a link, or plain words with no page
  const bizNode = w => w.biz ? h('a', { href: '#/b/' + w.biz.handle, text: w.biz.name }) : h('span', { text: workName(w) });
  const workLineOf = (w, end) => line(
    h('div', { class: 'label' }, t('profile.way_work_email'), workName(w) ? h('span', { class: 'waybiz-wide' }, ' · ', bizNode(w)) : null),
    [w.email, workName(w) ? h('div', { class: 'hint waybiz' }, bizNode(w)) : null], end);
  const waitTag = () => h('a', { class: 'pill waittag', href: '#/profile/work', i18n: 'profile.work_waiting' });
  const view = () => {
    const shows = priv && priv.card_shows, chans = (priv && priv.channels) || {}, url = me.linkedin;
    return [
      line(label(t('profile.way_email')), myEmail, mark(onMyCard(shows, 'email'))),
      myWork.map(w => workLineOf(w, mark(onMyCard(shows, 'work_email', w.id)))),
      myWaiting.map(w => workLineOf(w, waitTag())),
      CHANNELS.filter(k => chans[k]).map(k => line(label(wayName(k)), chans[k], mark(onMyCard(shows, k)))),
      url ? line(label(wayName('linkedin')), safeUrl(url) ? h('a', { href: safeUrl(url), target: '_blank', rel: 'noopener', text: url.replace(/^https?:\/\/(www\.)?/i, '').replace(/\/$/, '') }) : url, mark(onMyCard(shows, 'linkedin'))) : null,
      h('p', { class: 'hint', i18n: 'profile.card_note' })];
  };
  return edit.section({ id: 'ways', title: 'profile.ways', side: 'profile.card_shows', view,
    read: async () => {
      const [r, ok, mine] = await Promise.all([readPriv(uid), loadMyWork(), readMe(uid)]);
      if (mine.state !== 'answered') return mine;
      return r.state === 'answered' && !ok ? { state: 'failed' } : r;   // work emails that couldn't be read are not "none"
    },
    form: data => {
      const pv = data || {}, was = pv.card_shows, chans = pv.channels || {}, linkedWas = me.linkedin || '', saved = k => k === 'linkedin' ? linkedWas : chans[k] || '';
      const changed = new Set();   // the switches pressed here; the others are saved as they are by then
      const toggle = (key, name, on) => {
        const box = h('input', { type: 'checkbox', role: 'switch', name: 'on_' + key, checked: on, 'aria-label': t('profile.way_on_card', { way: name }), onchange: () => changed.add(key) });
        return { box, el: h('label', { class: 'switchrow wayswitch' }, box, h('span', { class: 'sw', 'aria-hidden': 'true' })) };
      };
      const row = (left, end) => h('div', { class: 'wayrow' }, left, end);
      const fixed = (text, value, more) => h('div', { class: 'wayfix' }, label(text), h('div', { class: 'wayval' }, value), more);
      const email = toggle('email', t('profile.way_email'), onMyCard(was, 'email'));
      const works = myWork.map(w => ({ w, name: [t('profile.way_work_email'), workName(w)].filter(Boolean).join(' · ') })).map(x => ({ ...x, sw: toggle('work_' + x.w.id, x.name + ', ' + x.w.email, onMyCard(was, 'work_email', x.w.id)) }));
      const change = () => h('div', { class: 'hint' }, h('a', { href: '#/profile/work', i18n: 'profile.change_work' }));
      const workRows = [...works.map(x => [x.name, x.w, x.sw.el]), ...myWaiting.map(w => [[t('profile.way_work_email'), workName(w)].filter(Boolean).join(' · '), w, waitTag()])];
      const boxes = Object.fromEntries(CARD_WAYS.map(k => {
        const box = h('input', { name: k, value: saved(k), maxlength: k === 'linkedin' ? 300 : 60, autocomplete: 'off', autocapitalize: 'none', spellcheck: 'false', inputmode: k === 'linkedin' ? 'url' : null, placeholder: k === 'linkedin' ? 'https://' : null });
        const sw = toggle(k, wayName(k), !!saved(k) && onMyCard(was, k));
        return [k, { box, sw, el: row(h('label', { class: 'f' }, h('span', { text: wayName(k) }), box), sw.el) }];
      }));
      // The add button shows an empty box for each way not filled in, and one that leads to the work emails page, where a new
      // address is confirmed. Pressed again, the ones still empty go; none of them is ever saved.
      const another = row(h('a', { class: 'f waywork', href: '#/profile/work' }, h('span', { i18n: works.length || myWaiting.length ? 'profile.another_work' : 'profile.way_work_email' }), h('span', { class: 'waybox' })),
        h('span', { class: 'switchrow wayswitch', 'aria-hidden': 'true' }, h('span', { class: 'sw' })));
      const empty = CARD_WAYS.filter(k => !saved(k)), extra = h('div', { id: 'ways-extra' }, empty.map(k => boxes[k].el), another);
      const add = h('button', { type: 'button', class: 'btn small ghost withicon', 'aria-controls': 'ways-extra', onclick: () => {
        const on = add.getAttribute('aria-expanded') !== 'true'; add.setAttribute('aria-expanded', String(on)); showExtra(on);
        if (on) (empty.length ? boxes[empty[0]].box : another.querySelector('a')).focus();
      } }, icon('plus', 14), h('span', { i18n: 'profile.add_way' }));
      const showExtra = on => { empty.forEach(k => { boxes[k].el.hidden = !on && !boxes[k].box.value.trim(); }); another.hidden = !on; };
      add.setAttribute('aria-expanded', 'false'); showExtra(false);
      const typed = k => wayTyped(k, boxes[k].box), edited = k => typed(k) !== saved(k);
      return { kids: [
        h('p', { class: 'hint', i18n: 'profile.switch_note' }), h('p', { class: 'hint', i18n: 'profile.reach_hint' }),
        row(fixed(t('profile.way_email'), myEmail), email.el),
        workRows.map(([name, w, end], i) => row(fixed(name, w.email, i === workRows.length - 1 ? change() : null), end)),
        CARD_WAYS.filter(k => saved(k)).map(k => boxes[k].el), extra, add],
      check: () => {
        CARD_WAYS.forEach(k => fieldError(boxes[k].box));
        for (const k of CARD_WAYS) {
          const wrong = edited(k) && wayWrong(k, typed(k));
          if (wrong) return { show: () => { fieldError(boxes[k].box, t(wrong)); boxes[k].box.focus(); } };
        }
        return true;
      },
      // Two tables: LinkedIn is on the profile; the rest, and every switch, with the private details. Both are read again
      // first, and only what was changed here changes in them, so another device's save stays. The switches go before
      // LinkedIn, its own always among them, so a save that stops halfway never shows more on the card than was asked. A
      // failure at any step leaves the section open, and Save does what's left.
      save: async () => {
        const same = sameMember();
        const [r, ok, mine] = await Promise.all([readPriv(uid), loadMyWork(), readMe(uid)]);
        if (r.state !== 'answered' || !ok || mine.state !== 'answered' || !same()) return { error: r.error || mine.error || new Error('your details not loaded') };
        const now = r.data || {}, there = mine.data.linkedin || null, linkedin = edited('linkedin') ? typed('linkedin') || null : there;
        const channels = { ...now.channels }, card_shows = { ...now.card_shows, work_email: false, work_emails: {} };
        for (const k of CHANNELS) if (edited(k)) { if (typed(k)) channels[k] = typed(k); else delete channels[k]; }
        const at = (key, box, before) => changed.has(key) ? box.checked : before;
        card_shows.email = at('email', email.box, onMyCard(now.card_shows, 'email'));
        for (const k of CARD_WAYS) card_shows[k] = !!(k === 'linkedin' ? linkedin : channels[k])
          && (saved(k) || !edited(k) ? at(k, boxes[k].sw.box, onMyCard(now.card_shows, k)) : boxes[k].sw.box.checked);   // one typed here for the first time is as its switch stands
        for (const w of myWork) {
          const x = works.find(y => y.w.id === w.id);
          card_shows.work_emails[w.id] = at('work_' + w.id, x && x.sw.box, onMyCard(now.card_shows, 'work_email', w.id));
        }
        const keep = async on => {
          card_shows.linkedin = on;
          const { error } = await sb.from('profile_private').upsert({ id: uid, channels, card_shows });
          if (!error && same()) priv = Object.assign(priv || {}, { id: uid, channels, card_shows: { ...card_shows } });
          return error;
        };
        // an address kept off the card, with a new one here that goes on it: the switch waits until the new one is stored
        const on = card_shows.linkedin, moving = linkedin !== there, waits = on && moving && !!there && !onMyCard(now.card_shows, 'linkedin');
        let error = await keep(on && !waits);
        if (error) return { error };
        if (moving) {
          ({ error } = await sb.from('profiles').update({ linkedin }).eq('id', uid));
          if (error) return { error };
          if (same()) me.linkedin = linkedin;
        }
        if (waits && (error = await keep(true))) return { error };
        track('ways_save'); return true;
      } };
    } });
}

// ---------- your birthday ----------
// All three boxes, or none. A day and month from before the year was asked for show filled in. Once the year is saved, the date can't be (birthday_save, 20261229181725_birth_year.sql):
// the section shows it as words. `ageOn`: how old that makes someone today, by the database's day (UTC).
const monthName = m => new Intl.DateTimeFormat(locale(), { month: 'long' }).format(new Date(2024, m - 1, 1));
// "3 May" or "3 May 1988", the day first in English, as drawn
const birthWords = (d, m, y) => new Intl.DateTimeFormat(locale() === 'en' ? 'en-GB' : locale(), { day: 'numeric', month: 'long', year: y ? 'numeric' : undefined }).format(new Date(y || 2024, m - 1, d));
function ageOn(d, m, y) {
  const now = new Date(), before = now.getUTCMonth() + 1 < m || (now.getUTCMonth() + 1 === m && now.getUTCDate() < d);
  return now.getUTCFullYear() - y - (before ? 1 : 0);
}
const realDate = (d, m, y) => { const on = new Date(Date.UTC(y, m - 1, d)); return on.getUTCFullYear() === y && on.getUTCMonth() === m - 1 && on.getUTCDate() === d; };
// Asked before a date of birth is saved, when it makes someone under 18; wherever someone types their own. Answers true once
// save() has: save answers true, or the key of what to say, and the question stays up. Go back leaves what was typed as it is.
const under18Dialog = (d, m, y, save) => appDialog({ title: t('birth.right'), cls: 'setdlg persondlg cancelask birthask', ok: t('birth.yes'), cancel: t('birth.back'), okLast: true, submit: save,
  body: [h('div', { class: 'saybox white' }, h('strong', { text: birthWords(d, m, y) }), h('p', { class: 'hint', text: t('birth.makes', { age: ageOn(d, m, y) }) })), h('p', { i18n: 'birth.final' })] });

function birthdaySection(edit) {
  const uid = me.id, has = v => !!(v && v.birth_day && v.birth_month);
  const note = () => withLink('profile.birthday_note', h('a', { href: '#/settings/privacy', i18n: 'nav.settings' }));
  const view = btn => {
    const locked = !!(priv && priv.birth_year), words = btn.querySelector('span');
    words.textContent = t(locked ? 'common.open' : has(priv) || !privLoaded ? 'common.edit' : 'profile.birthday_add');
    btn.querySelector('.icon').style.display = locked ? 'none' : '';
    return has(priv) ? [h('p', { class: 'birthline' }, birthWords(priv.birth_day, priv.birth_month), ' ',
      h('span', { class: 'hint', text: '· ' + t(priv.birthday_shown ? 'profile.birthday_connections' : 'profile.birthday_only_you') }))] : [];
  };
  return edit.section({ id: 'birthday', title: 'profile.birthday', view, read: () => readPriv(uid),
    form: data => {
      const pv = data || {};
      if (pv.birth_year) return { tag: 'common.open', kids: [
        h('p', { class: 'birthline', text: birthWords(pv.birth_day, pv.birth_month, pv.birth_year) }),
        h('p', { class: 'hint' }, withLink('profile.birthday_locked', h('a', { href: '#/feedback', i18n: 'nav.feedback' }))),
        h('p', { class: 'hint' }, note())] };
      const num = (name, v, len) => h('input', { name, value: v || '', inputmode: 'numeric', maxlength: len, autocomplete: 'off' });
      const day = num('birth_day', pv.birth_day, 2), year = num('birth_year', '', 4);
      const month = h('select', { name: 'birth_month' }, h('option', { value: '', text: '' }), [...Array(12)].map((_, i) => h('option', { value: String(i + 1), selected: pv.birth_month === i + 1, text: monthName(i + 1) })));
      const wrong = h('p', { class: 'fielderr', id: 'birthday-err', role: 'alert' }), all = [day, month, year];
      const mark = on => { wrong.textContent = on.length ? t('profile.birthday_wrong') : '';
        all.forEach(b => { const bad = on.includes(b); if (bad) b.setAttribute('aria-invalid', 'true'); else b.removeAttribute('aria-invalid'); b.setAttribute('aria-describedby', (bad ? wrong.id + ' ' : '') + 'birthday-hint'); }); };
      mark([]);
      const bad = (...on) => ({ show: () => { mark(on); on[0].focus(); } });   // the boxes to look at, which go red
      const n = b => { const v = b.value.normalize('NFKC').trim(); return !v ? null : /^\d+$/.test(v) ? Number(v) : NaN; };
      const typed = () => all.map(n);
      const save = async () => {
        const [d, m, y] = typed();
        if (y == null) {   // all three empty (check() lets no half date through): no birthday
          const { error } = await sb.from('profile_private').upsert({ id: uid, birth_day: null, birth_month: null });
          if (error) return { error };
          // a year saved from another tab meanwhile keeps the date (birth_date_lock), and the save says nothing about it
          const r = await readPriv(uid);
          if (r.state !== 'answered') return { error: r.error || new Error('private details not loaded') };
          return r.data && r.data.birth_year ? 'again' : true;
        }
        const { data: got, error } = await sb.rpc('birthday_save', { p_day: d, p_month: m, p_year: y });
        const state = got && got.state;
        if (state === 'saved') { priv = Object.assign(priv || {}, { id: uid, birth_day: d, birth_month: m, birth_year: y }); return true; }
        if (state === 'locked') return 'again';   // saved from another tab: show the one that's there
        return state === 'out_of_range' ? bad(year) : ['missing', 'not_a_date'].includes(state) ? bad(day, month) : { error: error || new Error('birthday_save: ' + state) };
      };
      const field3 = (key, box) => h('label', { class: 'f' }, h('span', { i18n: key }), box);
      return { save, kids: [
        h('div', { class: 'birth3' }, field3('profile.birth_day', day), field3('profile.birth_month', month), field3('profile.birth_year', year)), wrong,
        h('p', { class: 'hint', id: 'birthday-hint' }, t('profile.birthday_check') + sentenceGap(), note())],
      check: async () => {
        mark([]);
        const [d, m, y] = typed(), none = d == null && m == null && y == null;
        if (none) return true;
        const off = [!(d >= 1 && d <= 31) && day, !m && month, !(y >= 1900 && y <= 9999) && year].filter(Boolean);   // empty, or no such number
        if (off.length) return bad(...off);
        if (!realDate(d, m, y)) return bad(day, month);
        if (Date.UTC(y, m - 1, d) > Date.now()) return bad(year);
        if (ageOn(d, m, y) >= 18) return true;
        let end = 'saved';
        const yes = await under18Dialog(d, m, y, async () => {
          const r = await save();
          if (r === true) return true;
          if (r === 'again') { end = r; return true; }
          if (r.error) notKept(r.error);
          return r.show ? 'profile.birthday_wrong' : 'common.error';
        });
        return yes && end;
      } };
    } });
}

// ---------- your name, photo and what you do, at #/profile/name (new-look 04) ----------
// The main role, and the way to the page where roles are set (new-look 103). It isn't one of the form's boxes, so its Save
// never sends a role
const nameRole = () => h('div', { class: 'f namerole' }, h('span', { id: 'name-role', i18n: 'profile.roles' }),
  h('div', { class: 'rolerow' }, roleSpot('b', { id: 'name-role-is' }, () => mainRole() || t('myroles.none')),
    roleSpot('a', { class: 'btn small ghost', id: 'name-role-go', href: '#/profile/roles', 'aria-labelledby': 'name-role-go name-role', 'aria-describedby': 'name-role-hint' }, () => t(me && me.roles ? 'settings.change' : 'common.add'))),
  h('p', { class: 'hint', id: 'name-role-hint', i18n: 'myroles.name_hint' }));
async function profileNameView() {
  const nav = here(), { page } = nav, uid = me.id, back = backLink('#/profile', t('nav.profile'));
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const got = await readMe(uid);
  if (!nav.live() || !me || me.id !== uid) return;
  if (got.state !== 'answered') return page(back, loadFailedCard(() => nav.run(profileNameView)));   // never a form over a copy that may be old
  const p = me;
  const box = (name, attrs) => h('input', { name, value: p[name] || '', ...attrs });
  const f = {
    first_name: box('first_name', { required: true, maxlength: 80, autocomplete: 'given-name' }),
    last_name: box('last_name', { maxlength: 80, autocomplete: 'family-name' }),
    aka: box('aka', { maxlength: 80, autocomplete: 'nickname', placeholder: t('common.optional') }),
    handle: box('handle', { required: true, maxlength: 31, autocapitalize: 'none', spellcheck: 'false' }),   // no pattern: a handle that won't do gets our words under the box, not the browser's
    company: box('company', { maxlength: 200, autocomplete: 'organization' })
  };
  const city = cityPicker({ value: p }), cityWas = { city: p.city || null, city_id: p.city_id || null };
  const photo = imageField({ path: p.avatar_path, mode: 'crop', aspect: 1, round: true, hint: 'profile.photo_frame', choose: 'profile.photo_change', tooBig: 'media.too_big', cantRead: 'media.wrong_kind' });
  photo.querySelector('.error').before(hintFor(photo.querySelector('button'), 'profile.photo_size', null, 'p'));
  const said = h('p', { class: 'notsaved', role: 'alert', hidden: true });
  let dirty = false, saving = false, cancelled = false;
  const mark = () => { dirty = true; };
  const cancel = h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => { cancelled = true; dirty = false; nav.go('#/profile'); } });
  const wrong = key => { fieldError(f.handle, t(key)); f.handle.focus(); };
  // Only what was changed here is sent, so what another device changes while this page is open stays.
  const typed = k => k === 'handle' ? cleanHandle(f.handle.value) : k === 'first_name' || k === 'last_name' ? f[k].value.trim() : f[k].value.trim() || null;
  const was = Object.fromEntries(Object.keys(f).map(k => [k, typed(k)]));
  const save = async () => {
    const row = Object.fromEntries(Object.keys(f).filter(k => typed(k) !== was[k]).map(k => [k, typed(k)]));
    const now = city.value();
    if (now.city !== cityWas.city || now.city_id !== cityWas.city_id) Object.assign(row, { city: now.city, city_id: now.city_id });   // always together
    let old = [];
    if (photo.changed()) {
      const there = picturePath(uid, QUICK), known = p.avatar_path;
      row.avatar_path = await photo.commit('u', uid);
      old = [known, await there];   // the one this page knows, and the one there now
    }
    const { data, error } = Object.keys(row).length ? await sb.from('profiles').update(row).eq('id', uid).select('city,city_id,country_code') : {};
    if (error || (data && !data.length)) return { error: error || new Error('the profile was not saved') };
    return { row: Object.assign(row, data && data[0]), old };   // the city as it's stored now, with its link and country
  };
  const form = h('form', { class: 'editp', oninput: mark, onchange: mark, onsubmit: async e => {
    e.preventDefault();
    if (saving) return;
    fieldError(f.handle); said.hidden = true;
    if (!/^[A-Za-z0-9_]{2,30}$/.test(typed('handle'))) return wrong('profile.handle_invalid');
    if (!me || me.id !== uid) return fail(new Error('another member is signed in'));
    saving = true;
    const still = sameMember();
    await whileLocked(form, city.settled, cancel);   // letters that aren't a city yet wait for a list that's on its way
    if (cancelled || !still()) return;
    if (!city.check()) { saving = false; return form.isConnected ? undefined : fail(new Error('the city was not a pick')); }   // nothing was saved: said even if they've gone on
    const { error, row, old } = await whileLocked(form, save).catch(x => ({ error: x }));
    if (error) {
      if (!still()) return;   // they've gone: whoever is here now hears nothing of it
      saving = false;
      if (!form.isConnected) return fail(error);
      if (error.code === '23505') return wrong('profile.handle_taken');
      notKept(error); said.textContent = t('common.error'); said.hidden = false;
      return;
    }
    dirty = false;
    if (!me || me.id !== uid) return;
    Object.assign(me, row); myCards = null;   // what was just saved is the copy now
    const removing = clearPictures(uid, old);   // the save has gone through, so the old file goes, whatever comes of the rest
    // Usually it's gone in a moment. A storage that stalls holds nothing up: the profile says so when it's known
    const inTime = await Promise.race([removing.then(() => true), new Promise(ok => setTimeout(() => ok(false), 2000))]);
    if (!inTime) removing.then(({ state }) => {   // said over the page too when the note came in above what they're looking at
      const spot = (state === 'left' || state === 'unsure') && me && photoSpotOf(me.id);
      if (spot && spot.getBoundingClientRect().bottom < 0) flash(t(state === 'left' ? 'profile.old_photo_left' : 'profile.old_photo_unsure'), 'bad');
    });
    flash(t('common.saved'));
    if (!nav.live()) return;   // not if they went elsewhere while the old picture was being removed
    nav.go('#/profile'); scrollTo(0, 0);
  } },
    h('div', { class: 'namephoto' }, photo),
    h('div', { class: 'name2' }, field('profile.first_name', f.first_name), field('profile.last_name', f.last_name)),
    field('profile.aka', f.aka, 'profile.aka_what'),
    field('profile.handle', f.handle, 'profile.handle_keeps'),
    nameRole(),
    field('profile.company_optional', f.company, 'profile.company_hint'),
    field('profile.city_optional', city, 'cities.closest'),
    said,
    h('div', { class: 'btns' }, cancel,
      h('button', { type: 'submit', class: 'btn withsax' }, icon('sax'), h('span', { i18n: 'common.save' }))));
  photo.addEventListener('imgchange', mark);
  page(back, h('section', { class: 'card pinned readpage' }, h('h1', { i18n: 'profile.name_heading' }), form));
  leaveGuard = () => dirty && !saving;
  tidyOldPhotos(uid);   // in the background
}

// ---------- your cities, at #/profile/cities (new-look 65c), and with the search for another open at #/profile/cities/add ----------
// The main city: a pick from our list saves at once. It's read again as the page opens, and a save sends the city and its
// link and nothing else. After one that failed or never answered, the next pick sends only itself, and closing the list
// reads what's there now.
async function profileCitiesView(adding) {
  const nav = here(), { page } = nav, uid = me.id, back = backLink('#/profile', t('nav.profile'));
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const [got, list] = await Promise.all([readMe(uid), loadCities()]);
  if (!nav.live() || !me || me.id !== uid) return;
  if (got.state !== 'answered' || !list) return page(back, loadFailedCard(() => nav.run(() => profileCitiesView(adding))));
  const said = h('p', { class: 'notsaved', role: 'alert', hidden: true }), spot = h('form', { class: 'maincity', onsubmit: e => e.preventDefault() });
  const ours = () => !!me && me.id === uid && !!session && session.user.id === uid;
  let unsure = false;
  const shut = land => {
    if (unsure) return nav.run(profileCitiesView, 'again');
    const change = cityButton({ onclick: () => open(true) });
    said.hidden = true; spot.replaceChildren(h('div', { class: 'cityrow' }, h('strong', { text: mainCity() || me.city || t('cities.none') }), change));
    if (land) change.focus();
  };
  const open = land => {
    const picker = cityPicker({ value: me, onPick: save, onClose: () => shut(true) });
    spot.replaceChildren(picker);
    picker.input.parentNode.after(said);   // between the box and the list, where a phone's keyboard doesn't cover it
    if (land) picker.input.focus();
  };
  const save = async c => {
    if (!ours()) return fail(new Error('another member is signed in'));
    const still = sameMember();
    said.hidden = true;
    // the same pick sent twice leaves what sending it once does, so it's tried again like a read
    const r = await whileLocked(spot, () => sendSame(s => sb.from('profiles').update({ city: c.name, city_id: c.id }).eq('id', uid).select('city,city_id,country_code').abortSignal(s)));
    if (!still() || !ours()) return;
    const row = r.data && r.data[0];
    if (row) {
      Object.assign(me, row); myCards = null; unsure = false;
      flash(t('common.saved'));
      if (nav.live()) shut(true);
      return;
    }
    const error = r.error || new Error('the city was not saved');
    unsure = true;
    if (!nav.live()) { readMe(uid); return fail(error); }
    if (notKept(error) === null) return;
    said.textContent = t('settings.not_saved'); said.hidden = false;
    readMe(uid);   // what's there now, for the profile
  };
  if (me.city_id) shut(); else open();
  // Other cities: a pick saves at once and closes the search; one that didn't save leaves it open, with why under it
  const add = h('button', { type: 'button', class: 'btn small ghost', i18n: 'cities.other_add', onclick: () => find() }), found = h('form', { class: 'othercity', onsubmit: e => e.preventDefault() });
  const others = cityTags(nav, add);
  const close = () => { others.said.replaceChildren(); found.replaceChildren(); add.hidden = false; add.focus({ preventScroll: true }); };
  const find = () => {
    const finder = cityFinder({ onClose: close, onPick: async c => {
      if (!ours()) return fail(new Error('another member is signed in'));
      others.said.replaceChildren();
      if (others.tell(await whileLocked(found, () => others.add(c))) && finder.isConnected) close();
    } });
    others.said.replaceChildren(); add.hidden = true; found.replaceChildren(finder); finder.input.focus();
  };
  page(back, h('section', { class: 'card pinned readpage' }, h('h1', { i18n: 'cities.heading' }),
    h('div', { class: 'citysec' }, h('p', { class: 'label', i18n: 'cities.main_label' }), h('p', { class: 'hint', i18n: 'cities.main_hint' }), spot),
    h('section', { class: 'citysec', 'aria-labelledby': 'others-h' }, h('h2', { class: 'label', id: 'others-h', i18n: 'cities.other_heading' }), h('p', { class: 'hint', i18n: 'cities.other_hint' }), others.el, found, others.said)));
  if (adding) find();
}

// ---------- editing in place (new-look 04) ----------
// A page whose sections are edited one at a time, where they stand. Every page that edits this way uses this:
//   const edit = editInPlace(nav);
//   edit.section({ id, title, view, read, form })   answers { el, open }: el goes on the page, open() opens it
//   edit.opener(button)                             any other button on the page that can't be pressed while one is open
// A section:
//   id, title   the heading's key; an Edit button sits beside it. `button`: the section's own button instead, under the
//               heading, with the panel (class `panel`) opening in the button's place. With a `button`, title can also be an
//               element to stand where the heading would, or null when the form has its own (its id is the section's, then -h).
//   view()      what the closed section shows; asked again each time it closes. It may relabel edit's own button (`btn`).
//   read()      what the form needs, read again each time it opens: db.js's answer. No form and no Save until it has answered.
//   saved()     after a save has closed the section, for a page that draws itself again.
//   side        words over the right-hand column of the open section, as a key; they stay in view with the heading
//   form(data)  answers { kids, save, check, tag }. Without save there is only Close. tag: the word beside the heading, for "Editing".
//     ok, after, quiet   other words for Save, as a key; what goes under the buttons; true to leave out "Saved".
//     check()   before saving: true to go on, 'saved' when it was saved on the way, 'again' to read it all again, or what's
//               wrong as { show }, called once the boxes can be used again. False: stay, and say nothing.
//     save()    true once it's saved, or { error }. The same answers as check() work too.
// One is open at a time. A save locks the section, says "Saved" and closes it; one that fails leaves it open with what was
// typed. Cancel drops what was typed; leaving the page asks first. Nothing is read or saved once another member is signed in.
let dropOpen = null;   // closes whichever is open, whatever is typed in it: another member signed in (boot's listener). The search page empties itself
function editInPlace(nav) {
  const uid = me.id, openers = new Set();
  let isOpen = false;
  const ours = () => nav.live() && !!me && me.id === uid && !!session && session.user.id === uid;
  const nowOpen = on => { isOpen = on; openers.forEach(b => { b.disabled = on; }); };
  const opener = b => { openers.add(b); b.disabled = isOpen; return b; };
  const section = ({ id, title, side, button, panel: panelCls, view = () => [], read, form, saved }) => {
    const hid = id + '-h', under = !!button, heading = title instanceof Element ? title : title && h('h2', { i18n: title });
    if (heading) heading.id = hid;
    const btn = opener(button || h('button', { type: 'button', class: 'btn small ghost withicon', id: id + '-edit', 'aria-labelledby': `${id}-edit ${hid}` }, icon('pen', 14), h('span', { i18n: 'common.edit' })));
    const head = end => h('div', { class: 'sechead' }, heading, end);
    const el = h(under ? 'div' : 'section', { class: 'editsec' + (under ? '' : ' titled'), id });
    const closed = () => { const kids = view(btn); el.replaceChildren(...(under ? [heading, btn] : [head(btn)]), ...h('div', {}, kids).childNodes); };
    const open = () => {
      if (isOpen) return;
      const tag = h('span', { class: 'edittag' }, icon('pen', 14), h('span', { i18n: 'edit.editing' }));
      const body = h('div', { class: 'editbody' });
      const panel = h('form', { class: panelCls || 'editp', 'aria-labelledby': hid, tabindex: '-1', novalidate: true, onsubmit: e => e.preventDefault() });
      const close = () => {
        if (!panel.isConnected) return;
        const had = panel.contains(document.activeElement);
        leaveGuard = null; dropOpen = null; nowOpen(false); closed();
        if (had) btn.focus();
      };
      const load = async () => {
        body.replaceChildren(h('p', { class: 'hint', role: 'status', i18n: 'common.loading' }));
        const r = !ours() ? null : read ? await read().catch(error => ({ error })) : { state: 'answered' };
        if (!nav.live() || !panel.isConnected) return;
        if (r && r.state === 'answered' && ours()) return draw(r.data);
        if (r && r.error) console.error(r.error);
        body.replaceChildren(h('div', { role: 'alert' }, h('p', { i18n: 'app.load_failed' }),
          h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => {
            if (!ours()) return location.reload();   // someone else is signed in now: start again as them
            panel.focus({ preventScroll: true }); load(); } })));
      };
      const again = () => { leaveGuard = null; panel.focus({ preventScroll: true }); return load(); };
      const draw = data => {
        let dirty = false, busy = false, saving = false;
        const { kids, save, check, tag: word, ok = 'common.save', after, quiet } = form(data);
        const said = h('p', { class: 'notsaved', role: 'alert', hidden: true });
        if (word) tag.replaceChildren(h('span', { i18n: word }));
        body.replaceChildren(...h('div', {}, kids, said, h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn ghost', i18n: save ? 'common.cancel' : 'common.close', onclick: close }),
          save ? h('button', { type: 'submit', class: 'btn withsax' }, icon('sax'), h('span', { i18n: ok })) : null), after).childNodes);
        if (!save) return;
        const mark = () => { dirty = true; };
        panel.oninput = mark; panel.onchange = mark;
        leaveGuard = () => dirty && !saving;
        const answer = async step => { try { return await step(); } catch (error) { return { error }; } };
        panel.onsubmit = async e => {
          e.preventDefault();
          if (busy) return;
          if (!ours()) return fail(new Error('another member is signed in'));
          const still = sameMember();
          busy = true; said.hidden = true;
          let r = check ? await answer(check) : true;
          if (r === true) { saving = true; r = await answer(() => whileLocked(panel, save)); saving = false; }
          busy = false;
          if (!still()) return;   // the member who pressed has gone: nothing is said to whoever is here now
          if (r === true || r === 'saved') { dirty = false; if (!quiet) flash(t('common.saved')); if (nav.live()) { close(); if (saved) saved(); } return; }
          if (r && r.error) {
            if (!panel.isConnected) return fail(r.error);   // they left before the answer: the section's own line is gone with it
            notKept(r.error); said.textContent = t('common.error'); said.hidden = false;
          } else if (!panel.isConnected) return;
          else if (r === 'again') again();
          else if (r && r.show) { r.show(); document.activeElement.scrollIntoView({ block: 'center' }); }   // a box above Save can be behind the top bar on a phone
        };
      };
      if (under) btn.replaceWith(panel); else el.replaceChildren(panel);
      panel.append(...(under ? [] : [side ? h('div', { class: 'stay' }, head(tag), h('p', { class: 'label', i18n: side })) : head(tag)]), body);
      dropOpen = () => { if (nav.live()) close(); };
      nowOpen(true); panel.focus({ preventScroll: true });
      load();
    };
    btn.addEventListener('click', open);
    closed();
    return { el, open };
  };
  return { section, opener, ours };
}

// ---------- "What’s your story?" (new-look 82) ----------
// Two answers for someone writing an introduction, last on #/profile: a closed line that opens in place. It looks the
// same whether or not anything is written. The answers are read each time it opens and kept nowhere, in memory or in
// the browser: closing it drops them.
const STORY_MAX = 300, STORY_LEFT = 50;
function storySection(edit) {
  const uid = me.id;
  // a question, its box, what's left of the 300 (only from 50 down: the drawing's own, not withCounter), and its tick
  const ask = (row, k, holder) => {
    const id = 'story-' + k;
    const text = h('textarea', { id, name: k, rows: 3, maxlength: STORY_MAX, placeholder: t(holder), value: row[k] || '' });
    const left = h('p', { class: 'hint storyleft', 'aria-live': 'polite' });
    const count = () => { const n = STORY_MAX - text.value.length; left.textContent = n <= STORY_LEFT ? t('story.left', { count: n }) : ''; };
    text.addEventListener('input', count); count();
    const show = h('input', { type: 'checkbox', name: k + '_show', checked: !!row[k + '_show'], 'aria-describedby': id + '-q' });
    return { text, show, el: [h('label', { for: id, id: id + '-q', class: 'storyq', i18n: 'story.' + k }), text, left,
      h('label', { class: 'ch storytick' }, show, h('span', { i18n: 'story.show' }))] };
  };
  const { el } = edit.section({ id: 'story', title: 'story.heading', panel: 'storybox',
    button: h('button', { type: 'button', class: 'btn ghost storyopen', 'aria-expanded': 'false' }, h('span', { i18n: 'story.open' }), icon('down', 16)),
    read: () => read(s => sb.from('profile_story').select('good_at,how_got_good,good_at_show,how_got_good_show').eq('id', uid).maybeSingle().abortSignal(s)),
    form: data => {
      const row = data || {};   // no row: nothing written yet
      const good = ask(row, 'good_at', 'story.good_at_ph'), how = ask(row, 'how_got_good', 'story.how_got_good_ph');
      return { kids: [
        h('p', { class: 'storylead' }, h('strong', { i18n: 'story.lead_bold' }), sentenceGap(), t('story.lead')),
        good.el, how.el,
        h('div', { class: 'storylater' }, h('strong', { i18n: 'story.later' }), h('p', { class: 'hint', i18n: 'story.later_text' })),
        h('p', { class: 'hint storymax', i18n: 'story.optional' })],
      save: async () => {
        // only what was changed here is sent, so what another device changes while this is open stays
        const typed = { good_at: good.text.value || null, how_got_good: how.text.value || null, good_at_show: good.show.checked, how_got_good_show: how.show.checked };
        const patch = Object.fromEntries(Object.entries(typed).filter(([k, v]) => v !== (k.endsWith('_show') ? !!row[k] : row[k] || null)));
        const { error } = Object.keys(patch).length ? await sb.from('profile_story').upsert({ id: uid, ...patch }) : {};
        return error ? { error } : true;
      } };
    } });
  el.classList.add('story');
  return el;
}

// ---------- your work emails, at #/profile/work (new-look 04) ----------
// One row for each address: a confirmed one has Edit, one still waiting for its link has a box with Send it again and Undo.
// A save sends only the address being changed, and of that only what changed: a role that's sent again would be put back
// over one changed since on another page. Every read and save tries again before it gives up.
const sameAddress = (a, b) => String(a || '').trim().toLowerCase() === String(b || '').trim().toLowerCase();
const allBusinesses = () => read(s => sb.from('businesses').select('id,name,handle,city,logo_path,parent_id').order('name').abortSignal(s));
// a business's logo, its main business's when it has none, its initials when neither does, or an envelope where no page is linked
function workLogo(b, list) {
  if (!b) return h('span', { class: 'logo sm', 'aria-hidden': 'true' }, icon('mail', 18));
  const main = !b.logo_path && b.parent_id && (list || []).find(x => x.id === b.parent_id);
  return navLogo({ name: b.name, logo_path: b.logo_path || (main && main.logo_path) }, 'sm');
}
// Every save here is sent as whoever is signed in, so none is sent, or tried again, once the member it's for has gone.
// still: db.js's sameMember(), taken when their page was drawn.
const sendAs = async (still, ask) => still() ? sendTurn(ask, still) : { state: 'failed', data: null, error: new Error(GONE) };
// The member's own update of one confirmed work email. Answers null, or the error. The role comes back with it, into the copy
// here and `now`: an address that arrives at a business takes the one role they have there.
async function saveWork(still, id, patch, now) {
  const r = await sendAs(still, s => sb.from('work_emails').update(patch).eq('id', id).select('id,title,role_id').abortSignal(s));
  const row = still() && r.state === 'answered' && r.data && r.data[0];
  if (row) [now, myWork.find(w => w.id === id)].forEach(w => { if (w) Object.assign(w, { title: row.title || null, role_id: row.role_id || null }); });
  return r.state !== 'answered' ? r.error : r.data && r.data.length ? null : new Error('that work email is gone');
}
// A work email linked or moved to a page. They have one role at a business: where they have one it stays. It's set there as it is
// first, which makes one that came with an invite their own, so the database gives this email that role, the list's pick and all.
// The roles are read right before, so one changed elsewhere stays too; if they can't be read, or it isn't set, nothing is saved.
async function linkWork(still, id, patch, now) {
  const r = still() ? await readRoles() : { error: new Error(GONE) };
  if (r.state !== 'answered') return r.error || new Error('roles not read');
  const { at } = roleAt(patch.business_id) || {};
  if (!at) return saveWork(still, id, patch, now);
  const error = await saveRoleAt(patch.business_id, { id: at.role, words: at.name }, still), { title, ...alone } = patch;
  return error || saveWork(still, id, alone, now);
}
// A new address waits for the link sent to it (ticket 51): work_email_add, then the business's name as typed goes on the
// waiting request (new-look 93). A picked page's name is saved as the typed one too, so there are words if the page goes.
// replaces: the confirmed work email whose address this changes. Its card, link and code stay, and it keeps its address until
// the new one is confirmed; nothing else on it is written here.
// Answers { status: 'sent' | 'limit' | 'waiting' (nobody knows if an email went) | 'confirmed' (its link was just opened), id },
// { status: 'already' } when it's one of their confirmed work emails, where nothing is changed, or { error, got }: hand `got`
// back when the same is sent again, and no second email goes out. `waits` beside them: it's there, waiting.
const linkSent = new Set();   // waiting addresses an email went to since the app was opened: the database doesn't say it later
async function addWorkEmail({ still, email, business, name, title, position, replaces = null, got }) {
  const mine = w => sameAddress(w.email, email), had = myWaiting.find(mine);
  let error = null;
  const gone = () => ({ error: new Error(GONE) });
  for (let i = 0; i < 3 && !got; i++) {
    if (!still()) return gone();
    const r = await read(s => sb.rpc('work_email_add', { p_email: email, p_business: business, p_title: title, p_position: position, p_replaces: replaces }).abortSignal(s), { tries: 1 });
    if (r.state === 'answered') got = r.data || {};
    else if (r.state === 'refused') return { error: r.error };
    else {   // no answer: it may have gone through, so look before another email is sent
      error = r.error;
      if (!still()) return gone();
      const there = !had && await loadMyWork() && still() && myWaiting.find(mine);
      if (there) got = { id: there.id, status: 'waiting' };
    }
  }
  if (!still()) return gone();
  if (!got) return { error };
  if (got.status === 'sent') { linkSent.add(got.id); track('work_email_add'); }
  if (!got.id) return { status: 'already' };
  if (name || (had && had.business_typed)) {
    const r = await sendAs(still, s => sb.rpc('work_email_name_set', { p_request: got.id, p_name: name }).abortSignal(s));
    if (r.state !== 'answered') return { error: r.error, got, waits: { status: got.status, id: got.id } };
    if ((r.data || {}).status === 'gone') {   // its link was opened first, so a new one's name goes on the work email itself
      if (replaces) return { status: 'confirmed' };
      if (!(await loadMyWork())) return { error: new Error('work emails not loaded'), got };
      const w = still() && myWork.find(mine), failed = w && await saveWork(still, w.id, { business_typed: name });
      return failed ? { error: failed, got } : { status: 'confirmed', id: w && w.id };
    }
  }
  return { status: got.status, id: got.id };
}

// The Business box (new-look 93, 04): what's typed is kept as it is, and no page is made. Under it, while typing, the
// listed businesses with a close name and, last, the name as typed; only picking a listed one links its page, and changing
// the words after that drops it. list() answers the businesses, or none. was: { id, name }, what's saved.
// value() answers { id, name }, or null when it stands as it was: not touched, or the same words typed again and no row picked.
const plainName = v => String(v || '').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
function closeNames(list, typed) {
  const q = plainName(typed), words = q.split(/\s+/);
  const rank = b => {
    const n = plainName(b.name), of = n.split(/\s+/);
    if (n === q) return 0;
    if (n.startsWith(q)) return 1;
    if (n.includes(q)) return 2;
    return words.every(w => of.some(x => x.startsWith(w) || (x.length > 2 && w.startsWith(x)))) ? 3 : 9;
  };
  return list.map(b => [rank(b), b]).filter(([r]) => r < 9).sort((a, b) => a[0] - b[0]).slice(0, 5).map(([, b]) => b);
}
let pressing = false, bizBoxes = 0;   // pressing: a finger or a mouse button is down
addEventListener('pointerdown', () => { pressing = true; }, true);
['pointerup', 'pointercancel'].forEach(on => addEventListener(on, () => { pressing = false; }, true));
// A box with a list under it while something is typed. `find` answers what the list shows for what's in the box, each { go, kids }:
// go() when it's picked, and kids to show. typed() runs at each change. open(on) shows the list or puts it away.
function listUnder(box, el, label, find, typed) {
  let at = -1, shown = [];
  const id = 'listbox' + (++bizBoxes);
  Object.entries({ autocomplete: 'off', role: 'combobox', 'aria-autocomplete': 'list', 'aria-expanded': 'false', 'aria-controls': id }).forEach(([k, v]) => box.setAttribute(k, v));
  const menu = h('div', { class: 'bizmenu', id, role: 'listbox', 'aria-label': label, hidden: true });
  const open = on => { menu.hidden = !on; if (!on) menu.replaceChildren(); el.classList.toggle('open', on); box.setAttribute('aria-expanded', String(on)); mark(-1); };
  const mark = i => {
    at = i; [...menu.children].forEach((o, k) => o.setAttribute('aria-selected', String(k === i)));
    if (i < 0) box.removeAttribute('aria-activedescendant'); else { box.setAttribute('aria-activedescendant', menu.children[i].id); menu.children[i].scrollIntoView({ block: 'nearest' }); }
  };
  menu.addEventListener('mousedown', e => e.preventDefault());   // the box keeps the focus
  box.addEventListener('input', () => {
    typed();
    if (!box.value.trim()) return open(false);
    shown = find();
    menu.replaceChildren(...shown.map((o, i) => h('div', { class: 'bizopt', role: 'option', id: id + '-' + i, 'aria-selected': 'false', onclick: o.go }, o.kids))); open(true);
  });
  box.addEventListener('keydown', e => {
    if (menu.hidden || e.isComposing) return;
    const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
    if (step) { e.preventDefault(); mark(at < 0 && step < 0 ? shown.length - 1 : (at + step + shown.length) % shown.length); }
    else if (e.key === 'Enter' && at >= 0) { e.preventDefault(); shown[at].go(); }
    else if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); open(false); }
  });
  // The list closes once the press that took the focus is over, so the button being pressed doesn't move from under it
  box.addEventListener('blur', () => {
    const shut = () => setTimeout(() => { if (document.activeElement !== box) open(false); }, 50);
    if (pressing) addEventListener('pointerup', shut, { once: true }); else shut();
  });
  el.append(menu);
  return open;
}
function businessBox(list, was = {}) {
  let picked = was.id || null, touched = false, chose = false;
  const box = h('input', { name: 'business', maxlength: 120, value: was.name || '', placeholder: t('work.business_ph') });
  const el = h('div', { class: 'bizbox' }, field('work.business', box, 'work.business_hint'));
  const pick = b => {
    picked = b ? b.id : null; touched = chose = true;
    box.value = b ? b.name : box.value.trim(); open(false);
    box.dispatchEvent(new Event('change', { bubbles: true }));
  };
  const open = listUnder(box, el, t('nav.businesses'), () => [...closeNames(list(), box.value), null].map(b => ({ go: () => pick(b), kids: [workLogo(b, list()),
    h('span', {}, h('b', { text: b ? b.name : t('work.use_name', { name: box.value.trim() }) }), h('span', { class: 'hint', text: b ? b.city || '@' + b.handle : t('work.just_name') }))] })),
    () => { picked = null; touched = true; chose = false; });
  el.value = () => { const name = box.value.trim(); return touched && (chose || name !== String(was.name || '').trim()) ? { id: name ? picked : null, name: name || null } : null; };
  el.page = () => { const v = el.value(); return v ? v.id : was.id || null; };   // the page it's at as it stands, or null
  el.named = () => !!box.value.trim();
  return el;
}
// The role there (new-look 103), found as on the roles page: the list's roles that fit what's typed and, last, the words
// themselves. biz: the Business box beside it. A business has one role, so the box shows the one they have at the page that's
// in that box, until they type here; w: { title, role_id }, the work email's own, for a page where they have none yet.
// value() answers { id, words } (id: the list's; words: what is kept), { id: null, words: null } for an emptied box, or null when not touched.
// adding: the address isn't confirmed yet, so a role they have at that page is shown and can't be changed here. What they had
// typed comes back with another business.
function roleBox(biz, w = {}, adding) {
  let pick = null, touched = false, kept = null, typedHere = '';   // kept: the role shown while it can't be changed
  const now = () => { const b = roleAt(biz.page()); return b && b.at ? { id: b.at.role, words: b.at.name } : { id: w.role_id || null, words: w.title || null }; };
  const said = r => ownRole(r.id, r.words, !biz.page());
  const box = h('input', { name: 'role', maxlength: 120, value: said(now()), placeholder: t('work.title_ph') });
  const el = h('div', { class: 'bizbox' }, field('work.title', box));
  const take = r => { touched = true; pick = r; box.value = r.id ? ownRole(r.id, r.words) : r.words; open(false); box.dispatchEvent(new Event('change', { bubbles: true })); };
  const listRole = i => ({ id: i.role, words: i.name });
  const open = listUnder(box, el, t('work.title'), () => {
    const typed = box.value.trim(), is = listed(typed);
    return [...fitting(typed).slice(0, 5).map(i => ({ go: () => take(listRole(i)), kids: h('span', {}, h('b', { text: sayRole(i) })) })),
      ...(is ? [] : [{ go: () => take({ id: null, words: typed }), kids: h('span', {}, h('b', { text: t('work.use_name', { name: typed }) }), h('span', { class: 'hint', i18n: 'myroles.not_listed' })) }])];
  }, () => { touched = true; pick = null; });
  // what changing it here changes: for a linked page, or a business that is only a name. With no business there's no line
  const line = h('p', { class: 'hint roleline', 'aria-live': 'polite' });
  const LIST = ['role', 'aria-autocomplete', 'aria-expanded', 'aria-controls'].map(k => [k, box.getAttribute(k)]);
  const hold = r => {
    if (r && !kept) { typedHere = box.value; open(false); }
    if (!r && kept) box.value = typedHere;
    kept = r; box.readOnly = !!r;
    LIST.forEach(([k, v]) => (r ? box.removeAttribute(k) : box.setAttribute(k, v)));   // read out as a plain box that can't be typed in
  };
  const draw = () => {
    const page = biz.page(), b = roleAt(page);
    if (adding) hold(b && b.at ? now() : null);
    if (kept || !touched) box.value = said(now());
    line.textContent = !page && !biz.named() ? '' : b && b.on_team ? t('work.role_everywhere', { business: b.name }) : t('work.role_card');
  };
  ['input', 'change'].forEach(on => biz.addEventListener(on, draw)); draw();
  el.line = line;
  el.value = () => {
    const typed = box.value.trim(), is = listed(typed);
    return kept || !touched ? kept : pick || (is ? listRole(is) : { id: null, words: typed || null });
  };
  return el;
}

async function profileWorkView() {
  const nav = here(), { page } = nav, uid = me.id, still = sameMember();
  const card = (...kids) => page(backLink('#/profile', t('nav.profile')), h('section', { class: 'card pinned readpage' }, h('h1', { i18n: 'work.heading' }), kids));
  card(h('p', { class: 'hint', role: 'status', i18n: 'common.loading' }));
  const [ok, got] = await Promise.all([loadMyWork(), allBusinesses()]);
  if (!nav.live() || !me || me.id !== uid) return;
  if (!ok) return card(h('div', { role: 'alert' }, h('p', { i18n: 'app.load_failed' }), h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(profileWorkView) })));
  let list = got.state === 'answered' ? got.data || [] : null;
  const pageOf = id => (id && (list || []).find(b => b.id === id)) || null;
  const rows = h('div', { class: 'worklist' }), noEmail = new Set();   // noEmail: over the day's limit, so the last press sent nothing
  card(h('p', { class: 'hint', i18n: 'work.hint' }), rows);

  // what a form needs besides its own row: the businesses, read again if they couldn't be
  const withList = async more => {
    const [all, r] = await Promise.all([list ? { state: 'answered', data: list } : allBusinesses(), more ? more() : { state: 'answered', data: null }]);
    if (all.state !== 'answered') return all;
    list = all.data || [];
    return r;
  };
  // ...and their roles, and the list to pick from
  const withRoles = async more => {
    const [r, ...rest] = await Promise.all([withList(more), readRoles(), loadRoles()]);
    return rest.find(x => x.state !== 'answered') || r;
  };
  let edit, undrawn = false;   // undrawn: a form that's still open has saved something the rows don't show yet, so they're drawn again when it closes
  const closing = id => () => { if (undrawn) queueMicrotask(() => { if (undrawn && edit.ours()) redraw(id); }); return []; };
  const top = (w, key, more) => h('div', { class: 'worktop' }, workLogo(w.biz, list),
    h('div', {}, h('b', { id: key + '-addr', text: w.email }), workName(w) || w.title ? roleSpot('span', { class: 'hint' }, () => [workName(w), workRole(w)].filter(Boolean).join(' · ')) : null, more));
  const said = () => h('p', { class: 'notsaved', role: 'alert', hidden: true });
  const say = (line, error) => { notKept(error); line.textContent = t('common.error'); line.hidden = false; };

  // drawn from what this page knows at once, then again from the database, unless something is open by then
  const redraw = focus => {
    undrawn = false; draw(); myCards = null;
    const el = focus && document.getElementById(focus); if (el) el.focus();
    loadMyWork().then(fresh => {
      if (!fresh || !edit.ours() || !rows.isConnected || rows.querySelector('form') || document.querySelector('dialog[open]')) return;
      const at = rows.contains(document.activeElement) && document.activeElement.id;
      draw(); const back = at && document.getElementById(at); if (back) back.focus({ preventScroll: true });
    });
  };
  const know = (id, patch) => { const w = myWork.find(x => x.id === id); if (w) Object.assign(w, patch, 'business_id' in patch ? { biz: pageOf(patch.business_id) } : null); };

  const removeAsk = w => appDialog({ title: t('work.remove_ask'), cls: 'setdlg persondlg holddlg workgone', ok: t('work.remove'), danger: true, okLast: true, cancel: t('work.keep'),
    body: [h('p', {}, h('b', { text: w.email })), h('p', { i18n: 'work.remove_what' }), h('p', { i18n: 'work.remove_again' })],
    opened: ({ ok: yes }) => yes.previousElementSibling.focus(),   // Keep it, the safe one
    submit: async () => {
      if (!edit.ours()) return 'common.error';
      const r = await sendAs(still, s => sb.from('work_emails').delete().eq('id', w.id).abortSignal(s));
      return r.state === 'answered' ? true : dialogError(r.error);
    } }).then(yes => {
    if (!yes || !still()) return;
    track('work_email_remove');
    myWork = myWork.filter(x => x.id !== w.id); myCards = null;
    myWaiting.forEach(x => { if (x.replaces === w.id) x.replaces = null; });   // as in the database: it gets its own card now
    if (!nav.live()) return;
    if (dropOpen) dropOpen();
    flash(t('common.saved')); redraw('work-add-btn');
  });

  const isEmail = v => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v);
  // what this page knows of an address that now waits; answers where the focus goes
  const waits = (r, row) => {
    if (r.status === 'limit') noEmail.add(r.id); else noEmail.delete(r.id);
    const old = myWaiting.find(w => w.id === r.id);
    if (old) Object.assign(old, row); else myWaiting = [...myWaiting, { id: r.id, ...row }];
    undrawn = true;
    return `work-${r.id}-wait`;
  };
  const rowOf = w => {
    const key = 'work-' + w.id;
    let focus = null, half = null;   // half: as in addSection
    const row = edit.section({ id: key, title: top(w, key), saved: () => redraw(focus || key + '-edit'),
      view: closing(key + '-edit'),
      button: h('button', { type: 'button', class: 'btn small ghost', id: key + '-edit', 'aria-labelledby': `${key}-edit ${key}-addr`, i18n: 'common.edit' }),
      read: async () => {
        const r = await withRoles(() => read(s => sb.from('work_emails').select('id,email,title,role_id,business_id,business_typed').eq('id', w.id).maybeSingle().abortSignal(s)));
        if (r.state !== 'answered' || r.data) return r;
        if (dropOpen) dropOpen();   // removed from another tab: nothing left to edit
        redraw(); return r;
      },
      form: now => {
        const b = pageOf(now.business_id) || (now.business_id && w.business_id === now.business_id ? w.biz : null);
        const biz = businessBox(() => list, { id: now.business_id, name: b ? b.name : now.business_typed });
        const role = roleBox(biz, now);
        // The address is words, as drawn. The link under it opens a box to change it: the new one waits for its link, as an
        // added one does, and this work email keeps its address, card, link and code meanwhile.
        const email = h('input', { type: 'email', name: 'work_email', maxlength: 200, autocomplete: 'off', value: now.email });
        const change = h('div', { class: 'workmove' }, h('button', { type: 'button', class: 'link', i18n: 'work.change', onclick: () => {
          const f = field('work.email', email, 'work.change_hint'), hint = f.querySelector('.hint');
          hint.removeAttribute('data-i18n'); hint.textContent = t('work.change_hint', { email: now.email });
          change.replaceChildren(f); email.focus();
        } }));
        const moved = () => { const v = email.value.trim().toLowerCase(); return email.isConnected && !sameAddress(v, now.email) ? v : null; };
        const taken = { show: () => { fieldError(email, t('work.already')); email.focus(); } };
        return { kids: [h('b', { text: now.email }), change, biz, role, role.line, h('p', { class: 'hint', i18n: 'work.card_stays' })],
          after: h('div', { class: 'workoff' }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'work.remove', onclick: () => removeAsk(now) }), h('p', { class: 'hint', i18n: 'work.remove_what' })),
          check: () => {
            fieldError(email);
            const v = moved();
            if (v === null) return true;
            if (!isEmail(v)) return { show: () => { fieldError(email, t('work.bad_email')); email.focus(); } };
            return myWork.some(x => sameAddress(x.email, v)) ? taken : true;
          },
          save: async () => {
            focus = null;
            const patch = {}, at = biz.value(), pick = role.value();
            if (at && (at.id !== (now.business_id || null) || (!at.id && at.name !== (now.business_typed || null)))) { patch.business_id = at.id; patch.business_typed = at.name; }
            const page = 'business_id' in patch ? patch.business_id : now.business_id;
            // With a page the role is the business's, and goes on its own below. Without one, or emptied, it's this row's words
            if (pick && !(page && pick.words) && pick.words !== (now.title || null)) patch.title = pick.words;
            if (Object.keys(patch).length) {
              const error = await (patch.business_id ? linkWork(still, w.id, patch, now) : saveWork(still, w.id, patch, now));
              if (error || !still()) return { error };
              const { title, ...moved } = patch;   // the role as the database has it is in both already
              Object.assign(now, moved); know(w.id, moved); undrawn = true;
            }
            if (page && pick && pick.words && (pick.id !== (now.role_id || null) || pick.words !== now.title)) {
              const error = await saveRoleAt(page, pick, still);
              if (error || !still()) return { error };
              Object.assign(now, { title: pick.words, role_id: pick.id }); undrawn = true;
            } else if (patch.business_id && !pick) await pickAgain(now, still);
            const address = moved();
            if (address === null) return true;
            const own = { business_id: now.business_id || null, title: now.title || null, position: w.position || 0 }, name = b && now.business_id === b.id ? b.name.trim() : now.business_typed || null;
            const r = await addWorkEmail({ still, email: address, business: own.business_id, title: own.title, position: own.position, name, replaces: w.id, got: half && half.address === address ? half.got : null });
            half = r.got ? { address, got: r.got } : null;
            if (!still()) return { error: r.error };
            const waiting = named => ({ email: address, ...own, business_typed: named, replaces: w.id, biz: pageOf(own.business_id) });
            if (r.waits) waits(r.waits, waiting(null));   // there, without its name
            if (r.error) { undrawn = true; return { error: r.error }; }   // it may have gone through all the same
            if (r.id) { focus = waits(r, waiting(name)); return true; }
            // Confirmed already: this work email's own new address if its link was just pressed, else another of theirs
            if (!(await loadMyWork())) return { error: new Error('work emails not loaded') };
            undrawn = true;
            return myWork.some(x => x.id === w.id && sameAddress(x.email, address)) || taken;
          } };
      } });
    row.el.classList.add('workitem');
    return row.el;
  };

  // "There’s a page called …" (Profilework_phonelink): a confirmed work email with a typed name and no page, when a listed
  // business has that very name. One page at a time, one in the member's own city first. Yes links it; No is kept, and
  // that page isn't asked about again.
  const same = (a, b) => String(a || '').trim().toLowerCase() === String(b || '').trim().toLowerCase();
  const askOf = w => {
    if (w.business_id || !w.business_typed || !list) return null;
    const no = w.said_no_to || [], near = b => (me.city && same(b.city, me.city) ? 0 : 1);
    const b = list.filter(x => same(x.name, w.business_typed) && !no.includes(x.id)).sort((x, y) => near(x) - near(y))[0];
    if (!b) return null;
    const key = 'work-' + w.id, line = said(), yes = edit.opener(h('button', { type: 'button', class: 'btn small ghost', i18n: 'work.same_yes' })), nope = edit.opener(h('button', { type: 'button', class: 'btn small ghost', i18n: 'work.same_no' }));
    const answer = save => async () => {
      if (!edit.ours()) return fail(new Error('another member is signed in'));
      yes.disabled = nope.disabled = true; line.hidden = true;
      const error = await save();
      if (!still()) return;
      if (!nav.live()) return error && fail(error);
      yes.disabled = nope.disabled = false;
      if (error) return say(line, error);
      flash(t('common.saved')); if (!rows.querySelector('form')) redraw(key + '-edit');
    };
    yes.onclick = answer(async () => {
      const patch = { business_id: b.id, business_typed: b.name.trim() }, error = await linkWork(still, w.id, patch);
      if (!error) { know(w.id, patch); track('work_email_link'); await pickAgain(myWork.find(x => x.id === w.id), still); }
      return error;
    });
    nope.onclick = answer(async () => {   // read again first, so a no said in another tab stays; 50 are kept
      const r = await read(s => sb.from('work_emails').select('said_no_to').eq('id', w.id).maybeSingle().abortSignal(s));
      if (r.state !== 'answered') return r.error;
      const patch = { said_no_to: [...((r.data || {}).said_no_to || []).filter(x => x !== b.id), b.id].slice(-50) }, error = await saveWork(still, w.id, patch);
      if (!error) know(w.id, patch);
      return error;
    });
    return h('div', { class: 'workbox workask', role: 'group', 'aria-labelledby': key + '-ask' }, h('b', { id: key + '-ask', text: t('work.same_name', { name: b.name }) }),
      h('p', { class: 'hint', text: b.city ? t('work.same_at', { place: b.city }) : t('work.same_where') }), line, h('div', { class: 'btns' }, yes, nope));
  };

  // An address waiting for its link: what it will do, and nothing to edit until it's confirmed. It says a link was sent only
  // when the database answered so since the app was opened. One that takes another's place shows that one's business and
  // role, which it keeps.
  const waitOf = w => {
    const key = 'work-' + w.id, line = said(), note = h('p', { class: 'hint', role: 'status', text: noEmail.has(w.id) ? t('work.limit') : '' });
    const old = w.replaces && myWork.find(x => x.id === w.replaces), about = h('div', { class: 'waitsays' });
    const tell = () => {
      const sent = linkSent.has(w.id), told = { email: w.email, old: old && old.email };
      about.replaceChildren(...[sent ? h('b', { i18n: 'work.inbox' }) : null, h('p', { text: t(sent ? (old ? 'work.inbox_change' : 'work.inbox_sent') : old ? 'work.waits_change' : 'work.waits', told) })].filter(Boolean));
    };
    tell();
    const press = (label, run) => { const b = edit.opener(h('button', { type: 'button', class: 'btn small ghost', i18n: label, onclick: async () => {
      if (!edit.ours()) return fail(new Error('another member is signed in'));
      b.disabled = true; line.hidden = true; note.textContent = '';
      const error = await run();
      if (!still()) return;
      b.disabled = !!rows.querySelector('form');
      if (error) { if (nav.live()) say(line, error); else fail(error); }
    } })); return b; };
    const again = press('work.send_again', async () => {   // sent again without an answer could be two emails: pressed again instead
      const { data, error } = await sb.rpc('work_email_send', { p_request: w.id });
      if (error || !still()) return error;
      track('work_email_resend');
      if (data && data.status === 'gone') { redraw(); return; }   // confirmed or undone from somewhere else
      if (data && data.status === 'limit') { noEmail.add(w.id); note.textContent = t('work.limit'); }
      else { noEmail.delete(w.id); linkSent.add(w.id); tell(); note.textContent = t('work.sent_again'); }
    });
    const undo = press('block.undo', async () => {
      const r = await sendAs(still, s => sb.rpc('work_email_withdraw', { p_request: w.id }).abortSignal(s));
      if (r.state !== 'answered' || !still()) return r.error;
      myWaiting = myWaiting.filter(x => x.id !== w.id);
      if (nav.live() && !rows.querySelector('form')) redraw('work-add-btn');
    });
    return [h('div', { class: 'workitem' }, top(old ? { ...old, email: w.email } : w, key, h('span', { class: 'pill waittag', i18n: 'profile.work_waiting' }))),
      h('div', { class: 'workbox workwait', id: key + '-wait', tabindex: '-1', role: 'group', 'aria-labelledby': key + '-addr' }, about, line, h('div', { class: 'btns' }, again, undo), note)];
  };

  const addSection = () => {
    let after = null, half = null;   // half: the address went, but the business's name didn't, so only that is sent again
    return edit.section({ id: 'work-add', title: null, saved: () => { if (after.said) flash(t('common.saved')); redraw(after.focus); }, view: closing('work-add-btn'),
      button: h('button', { type: 'button', class: 'btn small ghost workadd', id: 'work-add-btn' }, h('span', { 'aria-hidden': 'true', text: '+ ' }), h('span', { i18n: 'work.add' })),
      read: () => withRoles(),
      form: () => {
        const email = h('input', { type: 'email', name: 'work_email', maxlength: 200, autocomplete: 'off' }), biz = businessBox(() => list), role = roleBox(biz, {}, true);
        const taken = { show: () => { fieldError(email, t('work.already')); email.focus(); } };
        return { ok: 'work.add_it', quiet: true, kids: [h('b', { id: 'work-add-h', i18n: 'work.add' }), field('work.email', email), biz, role],
          check: () => {
            fieldError(email);
            if (!isEmail(email.value.trim())) return { show: () => { fieldError(email, t('work.bad_email')); email.focus(); } };
            return myWork.some(w => sameAddress(w.email, email.value)) ? taken : true;
          },
          save: async () => {
            const at = biz.value() || { id: null, name: null }, title = (role.value() || {}).words || null, address = email.value.trim().toLowerCase();
            const what = JSON.stringify([address, at.id, title]);
            // No role changes until the address is confirmed: the words go with it, and a role they've set there by then wins over them
            const r = await addWorkEmail({ still, email: address, business: at.id, name: at.name, title, position: 1 + Math.max(-1, ...[...myWork, ...myWaiting].map(w => w.position || 0)), got: half && half.what === what ? half.got : null });
            half = r.got ? { what, got: r.got } : null;
            if (!still()) return { error: r.error };
            const waiting = named => ({ email: address, title, business_id: at.id, business_typed: named, biz: pageOf(at.id) });
            if (r.waits) waits(r.waits, waiting(null));   // there, without its name: shown as soon as this closes
            if (r.error) { undrawn = true; return { error: r.error }; }   // it may have gone through all the same
            if (r.status === 'already') { undrawn = true; return taken; }   // confirmed since this page was drawn
            after = r.status === 'confirmed' ? { said: true, focus: r.id ? `work-${r.id}-edit` : 'work-add-btn' } : { focus: waits(r, waiting(at.name)) };
            return true;
          } };
      } });
  };
  let add;
  const draw = () => {
    edit = editInPlace(nav); add = addSection();
    rows.replaceChildren(...myWork.flatMap(w => [rowOf(w), askOf(w)]), ...myWaiting.flatMap(waitOf), add.el);
  };
  draw();
  if (!myWork.length && !myWaiting.length) add.open();   // nothing here yet: the box to add the first is open
}

// ---------- a profile picture that was replaced or removed ----------
// Its file goes once the profile no longer names it. Files that couldn't be removed are kept here, by whose picture they
// were, so the screen can say so and offer to try again: { path, seen }, seen when the file was found still at its address,
// not when its address didn't answer. Only while the app is open, and only for the member who tried.
let picturesLeft = { by: null, of: {} };
const leftOf = id => (session && picturesLeft.by === session.user.id && picturesLeft.of[id]) || [];
const seenLeft = id => leftOf(id).some(f => f.seen);   // one is known to be there still
// The picture a profile names now: its path, null for none, undefined when that couldn't be read. `own`: db.js read()
async function picturePath(id, own) {
  const r = await read(s => sb.from('profiles').select('avatar_path').eq('id', id).maybeSingle().abortSignal(s), own);
  return r.state === 'answered' && r.data ? r.data.avatar_path || null : undefined;
}
const QUICK = { tries: 1, limitMs: 2000 };   // a read that must not hold up a save
// Removes these files, and the ones left from before; one the profile names is never touched. Answers what is so afterwards:
// { state: 'gone' | 'left' (still at its address) | 'unsure' (its address didn't answer) | 'in_use' (nothing to remove: the profile names it), now: the profile's picture }.
// It can take half a minute when storage stalls, so nothing on a screen waits for it: the place for photo notes, where
// there is one, is drawn again when it's done, and nothing else is.
async function clearPictures(id, paths) {
  const uid = session.user.id, old = [...new Set([...leftOf(id).map(f => f.path), ...paths])].filter(Boolean);
  if (!old.length) return { state: 'gone' };
  const now = await picturePath(id), go = old.filter(p => p !== now);
  let ok = now !== undefined && (!go.length || await removePictures(go));
  const still = ok ? [] : await picturesStanding(go);   // a try whose answer was lost may have taken it after all
  if (!still.length) ok = true;
  const done = { state: !ok ? (still.some(f => f.seen) ? 'left' : 'unsure') : go.length ? 'gone' : 'in_use', now };
  if (!session || session.user.id !== uid) return done;
  if (picturesLeft.by !== uid) picturesLeft = { by: uid, of: {} };
  picturesLeft.of[id] = [...leftOf(id).filter(f => !old.includes(f.path)), ...still];   // another removal may have ended meanwhile
  const spot = photoSpotOf(id); if (spot) spot.draw();
  return done;
}
// Files left in a member's own folder from before (a removal that failed, an upload whose save did): each time they open
// their Edit profile, those their profile doesn't name are removed (Tim, 30 Dec). Nothing waits for it and it says nothing,
// whether it works or not: what's left goes the next time. When in doubt a file stays: no answer from the list or the
// profile, no profile row, a name or a time that can't be read, or less than an hour old, which may be an upload another tab
// is saving. Only ever the signed-in member's own folder. One list is 100 files, oldest first; the rest go next time.
const HOUR = 36e5;
// When the server made this sign-in (its token's own time): never later than now, whatever this device's clock says
function signInMade() {
  try { return JSON.parse(atob(session.access_token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).iat * 1000 || 0; } catch (e) { return 0; }
}
async function tidyOldPhotos(uid) {
  try {
    const mine = () => !!session && session.user.id === uid, made = signInMade();
    const got = await read(s => sb.storage.from('media').list('u/' + uid, { limit: 100, sortBy: { column: 'created_at', order: 'asc' } }, { signal: s }));
    if (got.state !== 'answered' || !mine()) return;
    const old = (got.data || []).filter(f => f && f.id && /^[A-Za-z0-9_-]+\.[A-Za-z0-9]+$/.test(f.name || '')
      && Date.parse(f.created_at) < made - HOUR && (!f.updated_at || Date.parse(f.updated_at) < made - HOUR)).map(f => 'u/' + uid + '/' + f.name);
    if (!old.length) return;
    let go = old;
    for (let i = 0; i < 2; i++) {   // the picture the profile names, read after the list, and again right before the removal
      const now = await picturePath(uid);
      if (now === undefined || !mine()) return;
      go = go.filter(p => p !== now);
      if (!go.length) return;
    }
    await sb.storage.from('media').remove(go);
  } catch (e) { console.error(e); }
}
// The place on a screen for notes about this person's photo. draw() answers what is in it now.
const photoSpotOf = id => [...document.querySelectorAll('.photospot')].find(el => el.dataset.of === id);
function photoSpot(id, draw) {
  const el = h('div', { class: 'photospot', 'data-of': id });
  el.draw = said => { const had = el.contains(document.activeElement); el.replaceChildren(...draw(said).filter(Boolean)); const b = had && el.querySelector('button'); if (b) b.focus(); };
  el.draw();
  return el;
}
// The member's own (Profile_phoneoldphoto). `said` is what Try again came to, until the profile is drawn again.
const oldPhotoSpot = () => photoSpot(me.id, said => !me ? [] : leftOf(me.id).length ? [
  h('div', { class: 'saybox oldphoto', role: 'alert' }, h('strong', { i18n: !seenLeft(me.id) ? 'profile.old_photo_unsure' : said === 'left' ? 'profile.old_photo_failed' : 'profile.old_photo_left' }),
    h('p', { i18n: seenLeft(me.id) ? 'profile.old_photo_body' : 'profile.old_photo_unsure_body' }),
    h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.try_again', onclick: async e => {
      e.currentTarget.disabled = true;
      const { state } = await clearPictures(me.id, []), spot = me && photoSpotOf(me.id);
      if (state === 'in_use') return flash(t('profile.old_photo_in_use'));
      if (!spot) { if (state === 'gone') flash(t('profile.old_photo_gone'), 'ok'); return; }   // they left the profile: a note that stays is there when they're back
      spot.draw(state);
      if (state === 'gone') land(spot.querySelector('.oldphotogone'));
    } })),
    h('p', { class: 'hint' }, t('profile.old_photo_help') + sentenceGap(), h('a', { href: '#/feedback', i18n: 'nav.feedback' })))]
  : said === 'gone' ? [h('div', { class: 'saybox white oldphotogone', role: 'status', tabindex: '-1' }, h('strong', { i18n: 'profile.old_photo_gone' }))] : []);
// An admin's "Remove their photo" on a member's page. The page isn't drawn again, so nothing being typed on it is lost:
// `face` is the picture shown beside the name. What's left behind keeps a Try again, though the profile names no picture by then.
function adminPhotoSpot(p, face) {
  const show = now => { if (now === undefined) return; p.avatar_path = now; const f = avatar(p, 'lg'); face.replaceWith(f); face = f; };
  return photoSpot(p.id, said => [
    leftOf(p.id).length ? h('p', { class: 'nudge', role: 'alert', i18n: !seenLeft(p.id) ? 'admin.photo_unsure' : said === 'again' ? 'admin.photo_failed' : 'admin.photo_left' }) : null,
    p.avatar_path || leftOf(p.id).length ? h('button', { class: 'link', i18n: p.avatar_path ? 'admin.remove_photo' : 'common.try_again', onclick: async e => {
      if (p.avatar_path && !confirm(t('admin.remove_photo_confirm'))) return;
      const btn = e.currentTarget, old = [], again = !p.avatar_path; btn.disabled = true;
      if (p.avatar_path) {
        old.push(p.avatar_path, await picturePath(p.id, QUICK));   // the one this page shows, and the one there now
        const { error } = await sb.rpc('admin_clear_photo', { p_profile: p.id }); if (error) { btn.disabled = false; return fail(error); }
        show(null);
      }
      const { state, now } = await clearPictures(p.id, old);
      show(now); const spot = photoSpotOf(p.id); if (spot) spot.draw(again ? 'again' : null);
      if (state === 'gone') flash(t('admin.photo_gone'), 'ok');
      else if (state === 'in_use') flash(t('admin.photo_in_use'), 'bad');
      else if (!spot) flash(t(state === 'unsure' ? 'admin.photo_unsure' : 'admin.photo_left'), 'bad long', 6000);   // they left the page, and its note with it
    } }) : null]);
}

// ---------- the first-time form: someone with no profile yet ----------
function profileView() {
  const nav = here(), { page } = nav;
  // Remember when the card form first opened, so we can see how long setup takes
  try { if (!localStorage.getItem('fs_onboard_started')) localStorage.setItem('fs_onboard_started', new Date().toISOString()); } catch (e) {}
  const inp = (name, attrs) => h('input', Object.assign({ name }, attrs));
  const f = {
    first_name: inp('first_name', { required: true, maxlength: 80, autocomplete: 'given-name' }),
    last_name: inp('last_name', { maxlength: 80, autocomplete: 'family-name' }),
    aka: inp('aka', { maxlength: 80, autocomplete: 'nickname' }),
    handle: inp('handle', { required: true, maxlength: 31 }),   // no pattern: a handle that won't do gets our words under the box, not the browser's
    roles: inp('roles', { maxlength: 500 }),
    company: inp('company', { maxlength: 200 }),
    linkedin: inp('linkedin', { inputmode: 'url', placeholder: 'https://', maxlength: 300 })   // no type=url: an address that won't do gets our words under the box, not the browser's
  };
  const city = cityPicker({});
  const workBox = h('div');
  const workReady = workEmailsEditor().then(el => { workBox.replaceWith(el); return el; });
  const chan = Object.fromEntries(CHANNELS.map(k => [k, inp('ch_' + k, { maxlength: 60, autocomplete: 'off' })]));
  const shows = {
    email: h('input', { type: 'checkbox' }),
    work_email: h('input', { type: 'checkbox' }),
    channels: h('input', { type: 'checkbox', checked: true })
  };
  const auto = h('input', { type: 'checkbox' });
  const bMonth = h('select', { 'aria-label': t('profile.birth_month') }, h('option', { value: '', text: '—' }),
    [...Array(12)].map((_, i) => h('option', { value: String(i + 1), text: new Intl.DateTimeFormat(locale(), { month: 'long' }).format(new Date(2024, i, 1)) })));
  const bDay = h('select', { 'aria-label': t('profile.birth_day') }, h('option', { value: '', text: '—' }),
    [...Array(31)].map((_, i) => h('option', { value: String(i + 1), text: String(i + 1) })));
  const findCtl = findControl({});
  const photo = imageField({ mode: 'crop', aspect: 1, round: true, hint: 'profile.photo_hint' });
  const cardPhoto = h('input', { type: 'checkbox' });
  // First time: fill in what they already told us on the join form
  sb.rpc('my_signup').then(({ data: su }) => {
    if (!su) return;
    const fill = (el, v) => { if (v && !el.value) { el.value = String(v).slice(0, Number(el.getAttribute('maxlength')) || 1000); el.dispatchEvent(new Event('input')); } };
    fill(f.first_name, su.first_name); fill(f.last_name, su.last_name); city.set(su);
    fill(f.roles, su.roles); fill(f.company, su.company); fill(f.linkedin, su.linkedin);
    if (su.work_email) workReady.then(w => w.prefill(su.work_email));
    const suggestion = ((su.first_name || '') + (su.last_name || '')).toLowerCase().normalize('NFKD').replace(/[^a-z0-9_]/g, '').slice(0, 30);
    if (suggestion.length >= 2) fill(f.handle, suggestion);
    prefillNote.hidden = false;
  });
  const prefillNote = h('p', { class: 'hint', i18n: 'onboard.prefilled', hidden: true });
  const wrong = (box, key) => { fieldError(box, t(key)); box.focus(); };   // what's wrong shows under its own box
  const check = (labelKey, box) => h('label', { class: 'ch' }, box, h('span', { i18n: labelKey }));

  const form = h('form', { class: 'card pinned newform', 'data-guard': '', onsubmit: async e => {
    e.preventDefault(); [f.handle, f.linkedin, ...Object.values(chan)].forEach(box => fieldError(box));
    const handle = cleanHandle(f.handle.value);
    if (!/^[A-Za-z0-9_]{2,30}$/.test(handle)) { wrong(f.handle, 'profile.handle_invalid'); return; }
    const channels = {};
    for (const k of CHANNELS) {
      const v = cleanHandle(chan[k].value);
      if (!v) continue;
      if (looksLikePhone(v)) { wrong(chan[k], 'profile.phone_rejected'); return; }
      channels[k] = v;
    }
    // The box has no browser rule, so this is the only check: a card only links to a whole web address, and we never mend one
    const linkedin = f.linkedin.value.trim();
    if (/\s/.test(linkedin)) { wrong(f.linkedin, 'profile.linkedin_space'); return; }
    if (linkedin && !wholeUrl(linkedin)) { wrong(f.linkedin, 'profile.linkedin_web'); return; }
    if (!city.check()) return;
    const where = city.value();
    const row = {
      id: session.user.id, handle,
      first_name: f.first_name.value.trim(), last_name: f.last_name.value.trim(), aka: f.aka.value.trim() || null,
      city: where.city, city_id: where.city_id, roles: f.roles.value.trim() || null,
      company: f.company.value.trim() || null, linkedin: linkedin || null,
      locale: locale()
    };
    const btn = form.querySelector('button[type=submit]'), still = sameMember(); btn.disabled = true;   // still: nothing more is saved or said once the member who pressed has gone
    const ready = await privReady(); if (!still()) return;
    if (!ready) { btn.disabled = false; return fail(new Error('private details not loaded')); }   // never over details we couldn't read
    if (photo.changed()) { try { row.avatar_path = await photo.commit('u', session.user.id); } catch (x) { btn.disabled = false; return still() && fail(x); } }
    Object.assign(row, findCtl.value()); row.card_photo = cardPhoto.checked; row.auto_accept = auto.checked;   // after setup these switch in Settings, and who can find you there and on the profile
    try { row.onboard_started_at = localStorage.getItem('fs_onboard_started') || null; } catch (e) {}
    if (!still()) return;
    const { error } = await sb.from('profiles').insert(row);
    if (!still()) return;
    if (error) {
      btn.disabled = false;
      if (error.code === '23505') { wrong(f.handle, 'profile.handle_taken'); return; }
      return fail(error);
    }
    try { const w = await workReady; await w.save(still); } catch (x) { btn.disabled = false; return still() && fail(x); }
    if (!still()) return;
    // what is there now, with only these three changed: another tab may have saved others since
    const at = await read(s => sb.from('profile_private').select('card_shows').eq('id', session.user.id).maybeSingle().abortSignal(s));
    if (!still()) return;
    const kept = at.state === 'answered' ? at.data : priv;
    const cardShows = Object.assign({}, kept && kept.card_shows, { email: shows.email.checked, work_email: shows.work_email.checked, channels: shows.channels.checked });
    const bd = bDay.value && bMonth.value ? Number(bDay.value) : null, bm = bDay.value && bMonth.value ? Number(bMonth.value) : null;
    // the row is written out here, not built first, so the smoke test can read which columns the app sends
    const { error: e2 } = await sb.from('profile_private').upsert({ id: session.user.id, channels, card_shows: cardShows, birth_day: bd, birth_month: bm });
    if (!still()) return;
    if (e2) { btn.disabled = false; return fail(e2); }
    priv = Object.assign(priv || {}, { id: session.user.id, channels, card_shows: cardShows, birth_day: bd, birth_month: bm });   // the same for the private details
    form.dispatchEvent(new Event('saved'));
    btn.disabled = false;
    await loadMe();
    startTracking(); track('profile_create'); try { localStorage.removeItem('fs_onboard_started'); } catch (e) {}
    if (!toKeptCard()) nav.run(doneView);   // back to the card they opened before they had a profile, or the welcome
  } },
    h('h1', { i18n: 'onboard.heading' }),
    h('p', { class: 'typed', i18n: 'onboard.intro' }),
    h('p', { class: 'hint' }, t('legal.agree') + ' ', h('a', { href: '../terms.html', target: '_blank', i18n: 'legal.terms_lower' }), '.'),
    prefillNote,
    h('div', { class: 'photo-edit' }, h('h2', { i18n: 'profile.photo' }), photo, h('label', { class: 'ch' }, cardPhoto, h('span', { i18n: 'profile.card_photo' }))),
    h('div', { class: 'row' }, field('profile.first_name', f.first_name), field('profile.last_name', f.last_name)),
    field('profile.aka', f.aka, 'profile.aka_hint'),
    field('profile.handle', h('span', { class: 'at' }, '@', f.handle), 'profile.handle_hint'),
    h('div', { class: 'row' }, field('profile.city_optional', city, 'cities.closest'), field('profile.company', f.company)),
    field('profile.roles', f.roles, 'profile.roles_hint'),
    field('profile.linkedin', f.linkedin),
    h('div', { class: 'f' }, h('span', { i18n: 'profile.birthday' }), h('div', { class: 'row tight' }, h('label', { class: 'mini' }, h('span', { class: 'hint', i18n: 'profile.birth_day' }), bDay), h('label', { class: 'mini' }, h('span', { class: 'hint', i18n: 'profile.birth_month' }), bMonth)), (hint => (bMonth.setAttribute('aria-describedby', hint.id), hint))(hintFor(bDay, 'profile.birthday_hint', null, 'p'))),
    workBox,
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.reach' }), h('p', { class: 'hint', i18n: 'profile.reach_hint' }),
    h('div', { class: 'row' }, CHANNELS.map(k => field('channel.' + k, chan[k]))),
    h('hr', { class: 'rule' }),
    h('h2', { i18n: 'profile.card_shows' }),
      check('profile.card_email', shows.email), check('profile.card_work_email', shows.work_email), check('profile.card_channels', shows.channels),
      h('h2', { i18n: 'profile.connections' }), check('profile.auto_accept', auto),
      h('h2', { i18n: 'profile.find_heading' }), findCtl,
    h('div', { class: 'btns' }, h('button', { class: 'btn', type: 'submit', i18n: 'common.save' })));
  page(form);
}

function doneView() {
  const nav = here(), { page } = nav;
  page(h('section', { class: 'card pinned center' },
    h('h1', { i18n: 'onboard.done_heading' }),
    h('p', { class: 'typed', i18n: 'onboard.done_body' }),
    h('div', { class: 'btns center' },
      h('a', { class: 'btn', href: '#/profile', i18n: 'onboard.done_button', onclick: e => { e.preventDefault(); location.hash = '#/profile'; nav.run(profileReadView); } }))));
}

// ---------- my card: the faces, the QR, and the show view ----------
// Which face to show: personal, or one of your work emails. Remembered on this phone.
function cardFace() {
  let id = null; try { id = localStorage.getItem('fs_face'); } catch (e) {}
  return myWork.find(w => w.id === id) || null;
}
// What a work email's card is called: its business's page, else the name as typed (new-look 93), else the address
const workNameOrAddress = w => w.biz ? w.biz.name : (w.business_typed || '').trim() || w.email;
// One work email: two tabs. Two or more, whichever businesses they're at: a list, open to start with, that folds away
// once you pick (new-look 04). Two with the same name are told apart by the address.
function faceTabs(face, folded, redraw) {
  if (!myWork.length) return null;
  const now = face ? face.id : null;
  const pick = id => { try { if (id) localStorage.setItem('fs_face', id); else localStorage.removeItem('fs_face'); } catch (e) {} redraw(); };
  if (myWork.length === 1) {
    const tab = (id, name) => h('button', { type: 'button', class: 'face' + (now === id ? ' on' : ''), role: 'tab', 'aria-selected': String(now === id),
      onclick: () => { if (now !== id) pick(id); } }, h('span', { text: name }));
    return h('div', { class: 'facetabs', role: 'tablist', 'aria-label': t('card.faces') }, tab(null, t('card.face_personal')), tab(myWork[0].id, workNameOrAddress(myWork[0])));
  }
  const same = (a, b) => workNameOrAddress(a).trim().toLowerCase() === workNameOrAddress(b).trim().toLowerCase();
  const address = w => workNameOrAddress(w) !== w.email && myWork.some(o => o !== w && same(o, w)) ? w.email : null;
  const list = h('div', { class: 'facelist', id: 'facelist', hidden: !!folded });
  const chosen = h('button', { type: 'button', class: 'facepick', 'aria-expanded': String(!folded), 'aria-controls': 'facelist', onclick: () => fold(!list.hidden) },
    h('span', {}, face ? workNameOrAddress(face) : t('card.face_personal'), face && address(face) ? [' · ', h('span', { class: 'addr', text: address(face) })] : null), icon('down', 18));
  const fold = shut => { list.hidden = shut; chosen.setAttribute('aria-expanded', String(!shut)); };
  const row = (id, pic, name, sub) => h('button', { type: 'button', class: 'face' + (now === id ? ' on' : ''), 'aria-pressed': String(now === id),
    onclick: () => { if (now === id) { fold(true); chosen.focus(); } else pick(id); } },
    pic, h('span', { class: 'cardname' }, h('span', { class: 'nm', text: name }), sub ? h('span', { class: 'hint', text: sub }) : null));
  list.append(row(null, avatar(me), t('card.face_personal')),
    ...myWork.map(w => row(w.id, w.biz ? navLogo(w.biz, 'sm') : h('span', { class: 'logo sm nopage', 'aria-hidden': 'true' }, icon('mail', 18)), workNameOrAddress(w), address(w))));
  return h('div', { class: 'cardfaces', role: 'group', 'aria-label': t('card.faces') }, chosen, list);
}
// The one line under your handle: which card this is, or what you do and where, then your city
function cardLine(face) {
  const role = () => face && me && (workRole(face) || mainRole()), at = face && (face.biz || (face.business_typed || '').trim()) ? workNameOrAddress(face) : null;
  const what = r => !face ? t('card.personal') : r && at ? t('card.role_at', { role: r, business: at }) : r || at || t('settings.work_card');
  return roleSpot('p', { class: 'hint' }, () => [what(role()), me && me.city].filter(Boolean).join(' · '));
}
// A QR, drawn once the QR library has loaded (lib.js loadQR). The canvas is shown at once, blank and the QR's size;
// if the library can't load, it tries again every few seconds for as long as the canvas is on screen.
function drawQR(canvas, url) {
  return loadQR().then(QR => QR.toCanvas(canvas, url, { width: +canvas.dataset.size, margin: 1, color: { dark: '#111111', light: '#ffffff' } }));
}
// after: a promise to wait for before drawing (a share being saved; it always settles).
const blankQR = size => h('canvas', { class: 'qr', role: 'img', 'aria-label': 'QR', width: size, height: size, 'data-size': size });
function qrCanvas(url, size, after) {
  const canvas = blankQR(size);
  const draw = () => drawQR(canvas, url).catch(() => setTimeout(() => { if (canvas.isConnected) draw(); }, 4000));
  if (after) after.then(draw); else draw();
  return canvas;
}
// Keep the screen on while a card is being shown
let wake = null;
async function keepAwake(on) {
  try {
    if (on && !wake && navigator.wakeLock) { wake = await navigator.wakeLock.request('screen'); wake.addEventListener('release', () => { wake = null; }); }
    if (!on && wake) { const w = wake; wake = null; await w.release(); }
  } catch (e) {}
}
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && document.body.classList.contains('showing')) keepAwake(true); });
// The addresses that show a card: yours, a business's, a person's, an event's
const SHOWS = /^#\/(card|[bm]\/[^/]+\/card|event\/[^/]+\/card)/;

// The share tools under a shown card: copy link, send, save the QR (or an image), print
// linkFor(method), when given, makes that button's own tagged link (ownLink), a share only once it's used. The code on
// screen is never changed or repeated by them: its tag says "seen on this screen" (new-look 120), so the link written
// under it is Copy's, Save QR draws its own picture, and paper gets Print's code (however the page is printed).
// saveAs { key, fn, print } swaps Save QR for another save button (an event's Save image), and print for its own Print poster.
function shareTools(url, title, canvas, fileName, printKey, linkFor, acts, what, saveAs) {
  acts = acts || ['send', 'save_qr', 'print'];
  const make = method => linkFor ? linkFor(method) : { url, use: () => url };
  const link = method => { track('share_' + method, what); return make(method).use(); };
  let written = make('copy');
  const bare = u => u.replace(/^https?:\/\//, '');   // it's written without the https://
  // copied by hand: the same share, and always the whole link
  const shown = h('span', { class: 'url', text: bare(written.url), oncopy: e => { const u = written.use(); if (e.clipboardData) { e.clipboardData.setData('text/plain', u); e.preventDefault(); } } });
  const copy = h('button', { type: 'button', class: 'copy' }, h('span', { i18n: 'card.copy_link' }));
  copy.onclick = async () => { track('share_copy', what); if (written.used) written = make('copy'); const u = written.use(); shown.textContent = bare(u);
    try { await navigator.clipboard.writeText(u); copy.lastChild.textContent = t('card.copied'); } catch (x) { prompt('', u); } };
  const act = (ic, key, fn) => h('button', { type: 'button', class: 'btn small ghost withicon act', onclick: fn }, icon(ic, 13), h('span', { i18n: key }));
  let paper = null;
  if (linkFor && acts.includes('print')) {
    paper = linkFor('print');
    const sheet = qrCanvas(paper.url, canvas.dataset.size); sheet.classList.add('forprint'); canvas.classList.add('onscreen'); canvas.after(sheet);
    const printed = () => { if (sheet.isConnected) paper.use(); else window.removeEventListener('beforeprint', printed); };
    window.addEventListener('beforeprint', printed);
  }
  const row = h('div', { class: 'acts' },
      acts.includes('send') ? act('share', 'card.send', async () => { if (navigator.share) { const u = link('send'); try { await navigator.share({ title, url: u }); } catch (e) {} } else copy.click(); }) : null,
      acts.includes('save_qr') ? (saveAs ? act('image', saveAs.key, () => { track('share_save_image', what); saveAs.fn(); })
        : act('download', 'card.save_qr', async () => { const picture = blankQR(canvas.dataset.size);
          try { await drawQR(picture, link('save_qr')); } catch (e) { return fail(e); }
          picture.toBlob(b => { const a = h('a', { href: URL.createObjectURL(b), download: fileName }); document.body.append(a); a.click(); a.remove(); }, 'image/png'); })) : null,
      acts.includes('print') ? act('print', printKey, () => { track('share_print', what); if (saveAs && saveAs.print) return saveAs.print(); if (paper) paper.use(); window.print(); }) : null);
  // a label with no room beside its icon goes on two lines, the icon still next to it (.two)
  const fit = () => [...row.children].forEach(b => {
    b.classList.remove('two');
    const s = getComputedStyle(b), room = b.clientWidth - parseFloat(s.paddingLeft) - parseFloat(s.paddingRight);
    b.classList.toggle('two', room > 0 && b.firstChild.getBoundingClientRect().width + parseFloat(s.columnGap) + b.lastChild.getBoundingClientRect().width > room);
  });
  new ResizeObserver(fit).observe(row); document.fonts.ready.then(fit);
  return [h('div', { class: 'linkbox' }, shown, copy), row];
}
// Showing a card: yours, an event's, a business's or one passed on, all in one look (new-look 04). On a phone it's the whole
// screen. On a computer it's a pop-up over the page you're on, or over your profile when it was opened from its own address,
// and closing it (its x, Escape or Back) leaves that page as it was. closeHref: where the x goes on a phone. title: what is shown.
// Answers true when there's no page to be over, so one has to be drawn.
let showing = null, showAt = '';   // the open pop-up, and the address it's for
let pageAt = null;                 // the address of the page that's drawn (nav.page), or null when it isn't a page
const wideMq = matchMedia('(min-width:900px)'), wideShow = () => wideMq.matches;
wideMq.addEventListener('change', () => { if (!wideMq.matches && navNow.base) navNow.base.crossed = true; });
const pageUnder = () => !!pageAt && !SHOWS.test(pageAt) && !!app.querySelector('.shell');
function closeShow(focusBack) {   // focusBack: a pop-up closed as the browser does it puts the focus back where it was
  if (showing) { const d = showing; showing = null; if (focusBack) d.close(); d.remove(); }
  document.body.classList.remove('showing'); keepAwake(false);
}
function drawShow(closeHref, title, ...kids) {
  closeDrawer();
  document.body.classList.add('showing');
  keepAwake(true);
  const over = !!showing || wideShow(), bare = over && !pageUnder(), to = !over ? closeHref : bare ? '#/profile' : pageAt;
  const top = h('div', { class: 'showtop' }, h('h2', { class: 'showname', text: title }),
    h('a', { class: 'iconbtn', href: to, 'aria-label': t('common.close'), title: t('common.close') }, icon('x', 18)));
  if (!over) { pageAt = null; app.replaceChildren(h('main', { class: 'wrap showmode' }, top, ...kids)); return false; }
  const inside = h('div', { class: 'showmode' }, top, ...kids);
  showAt = location.hash;
  if (showing) {
    showing.setAttribute('aria-label', title); showing.querySelector('.showmode').replaceWith(inside);
  } else {
    const dlg = showing = h('dialog', { class: 'showdlg', 'aria-label': title, tabindex: '-1' }, inside);
    const leave = () => { if (showing === dlg) dlg.querySelector('.showtop a').click(); };
    dlg.addEventListener('cancel', e => { e.preventDefault(); leave(); });
    dlg.addEventListener('close', leave);   // a browser may close it on a second Escape whatever we say
    document.body.append(dlg);
    dlg.showModal(); dlg.focus();
  }
  return bare;
}

// folded: the list of cards is folded away, as it is once you've picked one
async function cardView(folded) {
  const nav = here();
  stopAsks();
  const face = cardFace(), title = t(myWork.length > 1 ? 'card.heading_many' : 'card.heading');
  const inShow = (...kids) => nav.show('#/profile', title, ...kids);   // a card that can't be read says so where it would be
  const card = await cardOrRetry(inShow, face, () => nav.run(() => cardView(folded))); if (!card || !nav.live()) return;
  // This tag, saved as a "show" by the card's owner, is what makes a scan count as in person (new-look 120). So it's in
  // this code and nowhere else, and the share is saved before the code is drawn; if that's slow, the code is drawn anyway
  // and the save keeps trying (recordShare).
  const tag = newTag(), saved = recordShare(card, 'show', tag); track('share_show', card.kind);
  const canvas = qrCanvas(cardUrl(me.handle, card.code, null, tag), 240, Promise.race([saved, new Promise(ok => setTimeout(ok, SHARE_WAIT))]));
  inShow(
    faceTabs(face, folded, async () => {   // the card you pick takes this one's place, and the focus stays on what you pressed
      await nav.run(() => cardView(true));
      const at = nav.live() && document.querySelector('.showmode .facepick, .showmode .facetabs .on'); if (at) at.focus({ preventScroll: true });
    }),
    h('section', { class: 'card pinned center showcard' },
      h('div', { class: 'mycard-head' }, avatar(me, 'lg'),
        h('div', { class: 'mycard-id' }, h('h1', { class: 'profname', text: fullName(me) }),
          h('p', { class: 'handle', text: '@' + me.handle }), cardLine(face))),
      canvas,
      h('p', { class: 'scanline', i18n: 'card.scan' })),
    shareTools(null, fullName(me), canvas, (me.handle || 'card') + '-card.png', 'card.print', method => ownLink(me.handle, card, method), null, card.kind));
  askOverCard(nav);
}
// While your own card is up, whoever scans its code is asked about over it (asks.js). No other card has your code on it.
function stopAsks() { const was = asking; asking = null; if (was) was.stop(); }
function askOverCard(nav) {
  stopAsks();
  const said = bad => (error, words) => { if (isGone(error) || isOnHold(error)) return fail(error); console.error(error); bad(t(words)); };
  asking = watchAsks({ live: () => nav.live() && !held && !closed,
    asks: s => sb.rpc('asks_for_me', { p_connection: null }).abortSignal(s),
    row: (id, s) => sb.from('connections').select('id,status').eq('id', id).abortSignal(s),
    emails: s => sb.rpc('contact_emails').abortSignal(s),
    accept: (a, bad) => acceptAsk(a.connection_id, a.person.id, said(bad)),
    notNow: (a, bad) => notNowAsk(a.connection_id, said(bad)),
    connect: (p, still) => askToConnect(p.id, callName(p), { box: true, still }),
    note: (p, still) => conversationsBlock({ kind: 'member', id: p.id }, true, still),
    changed: () => { if (nav.base) nav.base.old = true; } });
}

// Your cards: personal, plus one per work email. Each has its own code; making a new one only stops that card's old link.
let myCards = null;
async function loadMyCards(force) {
  if (myCards && !force) return myCards;
  for (let i = 0; i < 3; i++) {   // retry, so a slow connection never looks like a missing card
    const { data, error } = await sb.rpc('my_cards');
    if (!error && data) { myCards = data; return myCards; }
    await new Promise(r => setTimeout(r, 700 * (i + 1)));
  }
  return null;
}
const cardFor = face => (myCards || []).find(c => face ? c.work_email_id === face.id : c.kind === 'personal') || null;
async function cardOrRetry(page, face, again) {
  await loadMyCards();
  const card = cardFor(face) || (await loadMyCards(true), cardFor(face));
  if (!card) page(h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'card.load_failed' }),
    h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => again() })));
  return card;
}
// Each share gets its own tag, recorded in the background. A link works whether or not the record saves.
// Kept shares (review-fixes 21): every share goes on a list in this browser before its first try and comes off once
// the database has it, so a share made on poor signal, or with the app closed mid-try, is saved on the next open
// (flushShares) and the sharer keeps the credit. Nothing about it is ever shown. Without localStorage (private mode,
// full) sharing works as it did. The newest 200 are kept; no age limit.
const KEPT = 'fs_unsaved_shares', KEPT_MAX = 200;
// Entries that aren't a whole share (hand-edited, an older shape) are dropped as the list is read, so one can't block the rest
const wholeShare = x => !!x && typeof x === 'object' && ['card', 'method', 'tag', 'who'].every(k => typeof x[k] === 'string' && x[k]);
function keptShares() { try { const l = JSON.parse(localStorage.getItem(KEPT) || '[]'); return Array.isArray(l) ? l.filter(wholeShare) : []; } catch (e) { return []; } }
function editKept(fn) {
  try { const l = fn(keptShares()).slice(-KEPT_MAX); if (l.length) localStorage.setItem(KEPT, JSON.stringify(l)); else localStorage.removeItem(KEPT); } catch (e) {}
}
const unkeep = tag => editKept(l => l.filter(s => s.tag !== tag));
// What a save's answer means for a kept share. The tag is unique (card_shares.tag), so 23505 means it's already there:
// a try that ran out of time but landed, or another tab saving it too. Off the list: 'saved' or 'never' (the database
// refused it for good: card not found, not allowed, not your card). Kept for the next open: no answer, or a sign-in
// that has run out.
function shareAnswer(error, status) {
  if (!error || error.code === '23505') return 'saved';
  const s = typeof status === 'number' ? status : error.status;
  if (s === 401 || /^PGRST30/.test(error.code || '') || /jwt|not signed in/i.test(error.message || '')) return 'keep';
  return temporary(error, status) ? 'keep' : 'never';
}
// A kept share is sent only as the member who made it, checked before every call and before a refusal is acted on:
// after a sign-out, or another member's sign-in in this tab, the entry stays for its own member's next open
const asSharer = s => !!me && me.id === s.who;
function saveShare(s, signal) {
  const call = sb.rpc('record_share', { p_card: s.card, p_method: s.method, p_tag: s.tag });
  return signal ? call.abortSignal(signal) : call;
}
// Answers once the first try has settled, either way.
const SHARE_WAIT = 1500;
function recordShare(card, method, tag) {
  let settled; const first = new Promise(ok => { settled = ok; });
  const s = { card: card.id, method, tag, who: me && me.id, at: new Date().toISOString() };
  editKept(l => l.concat([s]));
  const go = n => { if (!asSharer(s)) return settled(); Promise.resolve().then(() => saveShare(s)).then(({ error, status }) => {
    settled();
    if (error && n) return setTimeout(() => go(n - 1), 1500);
    const v = shareAnswer(error, status);
    if (v === 'saved' || (v === 'never' && asSharer(s))) unkeep(tag);
  }, () => { settled(); if (n) setTimeout(() => go(n - 1), 1500); }); };
  go(1);
  return first;
}
// On an open with a member signed in, in the background: that member's kept shares, oldest first. Writes don't
// usually go through read(); this one may, as a retried save of the same tag is refused (23505) and never doubles.
// The first one with no answer ends the run (no connection: the rest stay for the next open). Another member's stay.
let flushing = false;
async function flushShares() {
  if (flushing || !me) return;
  flushing = true;
  try {
    for (const s of keptShares().filter(x => x.who === me.id)) {
      if (!asSharer(s)) break;
      let status, left = false;
      const r = await read(signal => {
        if (!asSharer(s)) { left = true; return { data: null, error: { message: 'signed out', status: 0 }, status: 0 }; }   // no call; counts as no answer
        return saveShare(s, signal).then(a => { status = a && a.status; return a; });
      });
      const v = r.state === 'answered' ? 'saved' : r.state === 'failed' ? 'keep' : shareAnswer(r.error, status);
      if (left || v === 'keep' || (v === 'never' && !asSharer(s))) break;
      unkeep(s.tag);
    }
  } catch (e) {} finally { flushing = false; }
}
// One share button's link, with its own tag. use() saves it as a share, once, and answers the address.
function ownLink(handle, card, method) {
  const tag = newTag(), url = cardUrl(handle, card.code, null, tag);
  return { url, used: false, use() { if (!this.used) { this.used = true; recordShare(card, method, tag); } return url; } };
}

// Line icons, drawn in the text colour
// ---------- shared bits ----------
const hostOf = u => { try { return new URL(u).hostname.replace(/^www\./, ''); } catch (e) { return u; } };
function linksList(links) {
  const ok = (links || []).filter(l => safeUrl(l.url));
  return ok.length ? h('ul', { class: 'plain links' }, ok.map(l => h('li', {}, h('a', { href: safeUrl(l.url), target: '_blank', rel: 'noopener', text: l.label || hostOf(l.url) })))) : null;
}
// Editable list of links: label + address, with "Add a link"
function linksEditor(initial) {
  const rows = h('div', { class: 'linkrows' });
  const addRow = (l) => {
    const label = h('input', { maxlength: 60, value: (l && l.label) || '', placeholder: t('links.label') });
    const url = h('input', { type: 'url', maxlength: 300, value: (l && l.url) || '', placeholder: 'https://' });
    const row = h('div', { class: 'linkrow' }, label, url, h('button', { type: 'button', class: 'link', i18n: 'common.remove', onclick: () => row.remove() }));
    rows.append(row);
  };
  (initial || []).forEach(addRow);
  if (!(initial || []).length) addRow();
  const el = h('div', { class: 'f' }, h('span', { i18n: 'links.heading' }), rows,
    h('button', { type: 'button', class: 'btn small ghost', i18n: 'links.add', onclick: () => addRow() }));
  el.value = () => [...rows.querySelectorAll('.linkrow')].map(r => {
    const [l, u] = r.querySelectorAll('input'); return { label: l.value.trim(), url: u.value.trim() };
  }).filter(x => safeUrl(x.url)).slice(0, 12);
  return el;
}
// A field name and its content, for read-only pages
function kv(labelKey, value) {
  if (value == null || value === '' || (Array.isArray(value) && !value.length)) return null;
  return h('div', { class: 'kv' }, h('span', { class: 'label', i18n: labelKey }), h('span', { class: 'value' }, value));
}

// Page title with its main actions in the top right corner
function pageHead(titleKey, ...actions) {
  return h('div', { class: 'pagehead' }, h('h1', { i18n: titleKey }), h('div', { class: 'actions' }, ...actions.filter(Boolean)));
}
// A panel that opens under the page title (forms for making something new)
function panel(...kids) { return h('div', { class: 'newpanel', hidden: true }, ...kids); }
const toggle = p => () => { p.hidden = !p.hidden; if (!p.hidden) { const i = p.querySelector('input,select,textarea'); if (i) i.focus(); } };

// Your work emails, each linked to a business page: the faces of your card. Only confirmed ones are in work_emails;
// ones waiting for the link in their inbox (ticket 51) are in work_email_requests, shown as waiting and nowhere else.
// loadMyWork answers true once both reads have answered. When one doesn't, the last answers for the same member stay.
let myWork = [], myWaiting = [], workOf = null;   // workOf: whose they are
// The role on a work email, in the member's own language. One with no page, or still waiting for its link, keeps only words
const workRole = w => ownRole(w.role_id, w.title, !w.business_id || w.role_id === undefined);
async function loadMyWork() {
  const uid = session && session.user.id, saves = roleSaves();
  const [a, b] = await Promise.all([
    read(s => sb.from('work_emails').select('id,email,title,role_id,business_id,business_typed,said_no_to,position').order('position').abortSignal(s)),
    read(s => sb.from('work_email_requests').select('id,email,title,business_id,business_typed,position,replaces').is('confirmed_at', null).is('withdrawn_at', null).order('created_at').abortSignal(s))]);
  const okA = a.state === 'answered', okB = b.state === 'answered', rows = okA ? a.data || [] : [], waiting = okB ? b.data || [] : [];
  const ids = [...new Set([...rows, ...waiting].map(r => r.business_id).filter(Boolean))];
  const { data: bizs } = ids.length ? await read(s => sb.from('businesses').select('id,name,handle,logo_path,parent_id').in('id', ids).abortSignal(s)) : { data: [] };
  if (!session || session.user.id !== uid) return false;   // someone else is signed in by now
  if (roleSaves() !== saves) return loadMyWork();   // a role saved meanwhile may not be in it
  if (workOf !== uid) { myWork = []; myWaiting = []; workOf = uid; }
  const by = Object.fromEntries((bizs || []).map(b => [b.id, b])), withBiz = r => Object.assign({}, r, { biz: by[r.business_id] || null });
  if (okA) myWork = rows.map(withBiz);
  if (okB) myWaiting = waiting.map(withBiz);
  return okA && okB;
}

async function findBusiness(handle) {
  const { data } = await sb.from('businesses').select('id,name,handle,logo_path').ilike('handle', cleanHandle(handle)).limit(1);
  return data && data[0];
}
// An exact @handle (ticket 32): the person, by name and picture, if they let an exact handle find them, else nothing
// (the same answer as for a handle that doesn't exist). Your own handle is you.
const handleMatch = (rows, want) => (rows || []).find(p => p.matched === 'handle' && (p.handle || '').toLowerCase() === want) || null;
async function profileByHandle(handle) {
  const want = cleanHandle(handle).toLowerCase();
  if (!want) return null;
  if (me && (me.handle || '').toLowerCase() === want) return me;
  const { data } = await sb.rpc('find_member', { q: '@' + want });
  return handleMatch(data, want);
}
// Names for people whose profile row you can't read (ticket 32: they aren't listed and you aren't connected), where
// they chose to appear: name and picture only, no handle. { id: { id, first_name, last_name, avatar_path, named: true } }
async function namesFor(ids) {
  ids = [...new Set(ids.filter(Boolean))];
  const out = {};
  for (let i = 0; i < ids.length; i += 200) {
    const { data, error } = await sb.rpc('member_names', { p_ids: ids.slice(i, i + 200) });
    if (error) { console.error(error); continue; }
    for (const p of data || []) out[p.id] = Object.assign({}, p, { named: true });
  }
  return out;
}
// A member's page: by handle when it's known, else by id (someone shown by name only has no handle here)
const memberHref = p => '#/m/' + encodeURIComponent(p.handle || p.id);
// With { former: true } (lines of history only, never lists of people), anyone not readable who is a former member
// comes back as { id, former: true }, so the line can say "a former member". Someone hidden for 30 days stays missing.
async function profilesById(ids, { former = false } = {}) {
  ids = [...new Set(ids.filter(Boolean))];
  if (!ids.length) return {};
  const { data } = await sb.from('profiles').select('id,handle,first_name,last_name,aka,roles,city,avatar_path').in('id', ids);
  const out = Object.fromEntries((data || []).map(p => [p.id, p]));
  let missing = ids.filter(id => !out[id]);
  if (missing.length) { Object.assign(out, await namesFor(missing)); missing = missing.filter(id => !out[id]); }
  if (former && missing.length) {
    const { data: gone, error } = await sb.rpc('former_members', { p_ids: missing });
    if (!error) for (const id of gone || []) out[id] = { id, former: true, first_name: '', last_name: '' };
  }
  return out;
}
const dayOf = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(d));

// One work email: business (with logo, linked; plain words when it has no page), role and the email itself
function workLine(w) {
  const b = w.biz || (w.business ? { name: w.business, handle: w.handle, logo_path: w.logo_path } : null);
  return h('div', { class: 'kv work' },
    h('span', { class: 'label' }, b ? h('span', { class: 'withpic' }, logoBox(b.logo_path, b.name), h('a', { href: '#/b/' + b.handle, text: b.name })) : w.name || t('work.no_business')),
    h('span', { class: 'value' }, w.title ? h('span', { class: 'hint', text: w.title + (w.email ? ' · ' : '') }) : null, w.email ? h('a', { href: 'mailto:' + w.email, text: w.email }) : null));
}

// The first-time form's work emails: an address, its business and the role there, as many as they like. Nothing is confirmed
// here: each waits for the link sent to it, as on #/profile/work. No business can be read before there's a profile, so the
// name typed is kept as it is.
async function workEmailsEditor() {
  const { data } = await allBusinesses(), wrap = h('div', { class: 'workrows' });
  const addRow = first => {
    const email = h('input', { type: 'email', maxlength: 200, value: first || '', placeholder: 'you@company.com' });
    const biz = businessBox(() => data || []), title = h('input', { maxlength: 120, placeholder: t('work.title_ph') });
    const row = h('div', { class: 'workrow' }, field('work.email', email), h('div', { class: 'row' }, biz, field('work.title', title)),
      h('button', { type: 'button', class: 'link', i18n: 'common.remove', onclick: () => { row.remove(); wrap.dispatchEvent(new Event('change', { bubbles: true })); } }));
    row.read = () => ({ email: email.value.trim(), title: title.value.trim() || null, ...(biz.value() || { id: null, name: null }) });
    wrap.append(row);
  };
  const el = h('div', { class: 'workedit' }, h('h2', { i18n: 'work.heading' }), h('p', { class: 'hint', i18n: 'work.hint' }), wrap,
    h('button', { type: 'button', class: 'btn small ghost', i18n: 'work.add', onclick: () => addRow() }));
  el.prefill = email => { if (!wrap.children.length) addRow(email); };
  el.save = async still => {
    for (const [position, w] of [...wrap.children].map(r => r.read()).filter(x => x.email).entries()) {
      const { error } = await addWorkEmail({ still, email: w.email, business: w.id, name: w.name, title: w.title, position });
      if (error) throw error;
    }
  };
  return el;
}

// Pick who you met: a member from your contacts, someone already in your records, or someone new
async function metPicker(onPick) {
  const uid = me.id;
  const [{ data: conns }, { data: offs }] = await Promise.all([
    sb.from('connections').select('requester,addressee,status').eq('status', 'accepted'),
    sb.from('offline_contacts').select('id,name,company').order('name')]);
  const people = await profilesById((conns || []).map(c => c.requester === uid ? c.addressee : c.requester));
  const sel = h('select', { 'aria-label': t('met.add') },
    h('option', { value: '', i18n: 'met.choose' }),
    h('optgroup', { label: t('met.members') }, Object.values(people).sort((a, b) => fullName(a).localeCompare(fullName(b))).map(p => h('option', { value: 'm:' + p.id, text: fullName(p) }))),
    h('optgroup', { label: t('met.not_members') }, (offs || []).map(o => h('option', { value: 'o:' + o.id, text: o.name + (o.company ? ' · ' + o.company : '') }))),
    h('option', { value: 'new', i18n: 'met.someone_new' }));
  const newName = h('input', { maxlength: 160, placeholder: t('offline.name') });
  const newCo = h('input', { maxlength: 200, placeholder: t('person.company') });
  const newBox = h('div', { class: 'row', hidden: true }, newName, newCo);
  sel.addEventListener('change', () => { newBox.hidden = sel.value !== 'new'; });
  return h('form', { class: 'met', onsubmit: async e => {
    e.preventDefault();
    let v = sel.value;
    if (!v) return;
    if (v === 'new') {
      if (!newName.value.trim()) return newName.focus();
      const { data, error } = await sb.from('offline_contacts').insert({ name: newName.value.trim(), company: newCo.value.trim() || null }).select('id').single();
      if (error) return fail(error); track('contact_add');
      v = 'o:' + data.id;
    }
    const [kind, id] = v.split(':');
    await onPick(kind === 'm' ? { member_id: id } : { offline_id: id });
  } }, h('div', { class: 'inline-add' }, sel, h('button', { class: 'btn small', i18n: 'met.add_button' })), newBox);
}

// The people you met at one event (yours only). Adding or removing someone draws this box again, in place, so the
// page keeps its place (review-fixes 23).
async function metList(where) {
  const box = h('div', { class: 'metbox' });
  const again = async () => box.replaceWith(await metList(where));
  const q = sb.from('met_at').select('id,member_id,offline_id,source');
  const { data } = await (where.event_id ? q.eq('event_id', where.event_id) : q.eq('log_event_id', where.log_event_id));
  const people = await profilesById((data || []).map(m => m.member_id), { former: true });
  const offIds = (data || []).map(m => m.offline_id).filter(Boolean);
  const { data: offs } = offIds.length ? await sb.from('offline_contacts').select('id,name,company').in('id', offIds) : { data: [] };
  const offBy = Object.fromEntries((offs || []).map(o => [o.id, o]));
  const items = (data || []).map(m => {
    const p = m.member_id ? people[m.member_id] : offBy[m.offline_id];
    if (!p) return null;
    return h('li', { class: 'person' }, m.member_id ? avatar(p) : avatar({ name: p.name }),
      m.member_id ? (isFormer(p) ? h('span', { text: fullName(p) }) : h('a', { href: memberHref(p), text: fullName(p) })) : h('a', { href: '#/person/' + p.id, text: p.name }),
      m.member_id ? null : h('span', { class: 'chip', i18n: 'offline.not_member' }),
      m.source === 'scan' ? h('span', { class: 'hint', i18n: 'met.scanned' }) : null,
      h('button', { class: 'link', i18n: 'common.remove', onclick: async () => { await sb.from('met_at').delete().eq('id', m.id); again(); } }));
  });
  const picker = await metPicker(async who => {
    const { error } = await sb.from('met_at').insert(Object.assign({ owner: me.id }, where, who));
    if (error && error.code !== '23505') return fail(error);
    again();
  });
  box.append(h('h2', { i18n: 'met.heading' }), items.filter(Boolean).length ? h('ul', { class: 'plain' }, items) : null, picker);
  return box;
}

// ---------- "We talked about" ----------
const isUuid = s => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s || '');
const isoDay = d => { const x = new Date(d); return new Date(x.getTime() - x.getTimezoneOffset() * 60000).toISOString().slice(0, 10); };

// When a conversation happened: at an event you went to, at something you logged, or another day
async function whenPicker(c, self) {
  const [{ data: mine }, { data: logs }] = await Promise.all([
    sb.from('rsvps').select('event_id').eq('profile_id', me.id).eq('status', 'going'),
    sb.from('my_log_events').select('id,name,happened_on').order('happened_on', { ascending: false })]);
  const ids = (mine || []).map(r => r.event_id);
  const { data: evs } = ids.length ? await sb.from('events').select('id,title,starts_at').in('id', ids).lt('starts_at', new Date().toISOString()).order('starts_at', { ascending: false }) : { data: [] };
  const opts = new Map();
  if (self.kind === 'event' && self.ev) opts.set('e:' + self.id, { label: self.ev.title, date: isoDay(self.ev.starts_at) });
  for (const e of evs || []) opts.set('e:' + e.id, { label: e.title, date: isoDay(e.starts_at) });
  for (const l of logs || []) opts.set('l:' + l.id, { label: l.name, date: l.happened_on });
  if (c && c.event_id && !opts.has('e:' + c.event_id)) opts.set('e:' + c.event_id, { label: t('notes.an_event'), date: c.happened_on });
  const cur = c ? (c.event_id ? 'e:' + c.event_id : c.log_event_id ? 'l:' + c.log_event_id : '')
    : (self.kind === 'event' ? 'e:' + self.id : self.kind === 'log' ? 'l:' + self.id : '');
  const sel = h('select', {}, h('option', { value: '', i18n: 'notes.another_time' }),
    [...opts].map(([v, o]) => h('option', { value: v, selected: v === cur, text: dayOf(o.date) + ' · ' + o.label })));
  const date = h('input', { type: 'date', value: c ? c.happened_on : isoDay(new Date()) });
  const dateField = field('notes.date', date);
  dateField.hidden = !!cur;
  sel.addEventListener('change', () => { dateField.hidden = !!sel.value; });
  const el = h('div', { class: 'row' }, field('notes.where', sel), dateField);
  el.value = () => {
    const v = sel.value;
    if (!v) return { happened_on: date.value || isoDay(new Date()), event_id: null, log_event_id: null };
    const [k, id] = v.split(':');
    return { happened_on: opts.get(v).date, event_id: k === 'e' ? id : null, log_event_id: k === 'l' ? id : null };
  };
  return el;
}

// Your notes about a person, business or event. Private to you.
// open: with its form already open (Add a note, on the screen after a scan)
// still: false once the box's own place has gone (a sheet that closed), and then its late answers say nothing
async function conversationsBlock(self, open, still = () => true) {
  const oops = e => still() ? fail(e) : console.error(e);
  const box = h('div', { class: 'convs' });
  const { data: links } = await sb.from('conversation_links').select('conversation_id,pinned_at').eq('kind', self.kind).eq('target', self.id);
  const ids = [...new Set((links || []).map(l => l.conversation_id))];
  const pinnedId = ((links || []).find(l => l.pinned_at) || {}).conversation_id || null;
  let { data: convs } = ids.length ? await sb.from('conversations').select('*').in('id', ids) : { data: [] };
  convs = convs || [];
  if (self.kind === 'event' || self.kind === 'log') {
    const { data: more } = await sb.from('conversations').select('*').eq(self.kind === 'event' ? 'event_id' : 'log_event_id', self.id);
    convs = convs.concat((more || []).filter(c => !ids.includes(c.id)));
  }
  // Newest first, with the pinned main note at the top.
  convs.sort((a, b) => (b.id === pinnedId) - (a.id === pinnedId) || String(b.happened_on).localeCompare(String(a.happened_on)) || String(b.created_at).localeCompare(String(a.created_at)));
  const evIds = [...new Set(convs.map(c => c.event_id).filter(Boolean))], logIds = [...new Set(convs.map(c => c.log_event_id).filter(Boolean))];
  const [{ data: evs }, { data: logs }] = await Promise.all([
    evIds.length ? sb.from('events').select('id,title').in('id', evIds) : { data: [] },
    logIds.length ? sb.from('my_log_events').select('id,name').in('id', logIds) : { data: [] }]);
  const evBy = Object.fromEntries((evs || []).map(e => [e.id, e])), logBy = Object.fromEntries((logs || []).map(l => [l.id, l]));
  const refresh = async () => box.replaceWith(await conversationsBlock(self, false, still));

  const convForm = async c => {
    const ed = noteEditor(c ? c.body : '');
    const when = await whenPicker(c, self);
    const err = h('p', { class: 'error' });
    const form = h('form', { class: 'convform', onsubmit: async e => {
      e.preventDefault(); err.textContent = '';
      const body = ed.value();
      if (!body) { err.textContent = t('notes.empty'); return; }
      const row = Object.assign({ body }, when.value());
      let cid = c && c.id;
      if (c) {
        const { error } = await sb.from('conversations').update(Object.assign(row, { updated_at: new Date().toISOString() })).eq('id', c.id);
        if (error) return oops(error);
        // mentions you took out stop pointing here
        const now = new Set(noteLinks(body).map(l => l.kind + l.target));
        for (const l of noteLinks(c.body)) if (!now.has(l.kind + l.target) && !(l.kind === self.kind && l.target === self.id))
          await sb.from('conversation_links').delete().eq('conversation_id', c.id).eq('kind', l.kind).eq('target', l.target);
      } else {
        const { data, error } = await sb.from('conversations').insert(Object.assign(row, { owner: me.id })).select('id').single();
        if (error) return oops(error); track('conversation_add');
        cid = data.id;
      }
      const want = [...noteLinks(body), { kind: self.kind, target: self.id }];
      if (row.event_id) want.push({ kind: 'event', target: row.event_id });
      if (row.log_event_id) want.push({ kind: 'log', target: row.log_event_id });
      const seen = new Set();
      const rows = want.filter(l => { const k = l.kind + l.target; if (seen.has(k)) return false; seen.add(k); return true; })
        .map(l => ({ conversation_id: cid, owner: me.id, kind: l.kind, target: l.target }));
      const { error: lerr } = await sb.from('conversation_links').upsert(rows, { onConflict: 'conversation_id,kind,target', ignoreDuplicates: true });
      if (lerr) return oops(lerr);
      if (still()) { flash(t('common.saved')); refresh(); }
    } }, ed, when, err,
      h('div', { class: 'btns' }, h('button', { class: 'btn small', i18n: 'common.save' }),
        h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.cancel', onclick: refresh }),
        c ? h('button', { type: 'button', class: 'link', i18n: 'common.delete', onclick: async () => {
          if (!confirm(t('notes.delete_confirm'))) return;
          const { error } = await sb.from('conversations').delete().eq('id', c.id); if (error) return oops(error); refresh(); } }) : null));
    setTimeout(() => land(ed), 0);
    return form;
  };

  const entry = c => {
    const where = c.event_id && evBy[c.event_id] ? h('a', { href: '#/event/' + c.event_id, text: evBy[c.event_id].title })
      : c.log_event_id && logBy[c.log_event_id] ? h('a', { href: '#/log/' + c.log_event_id, text: logBy[c.log_event_id].name }) : null;
    const pinned = c.id === pinnedId;
    // Pinning only applies to notes tied to this person, business or event (not ones that just mention it on an event page)
    const pinnable = ids.includes(c.id);
    const pin = async on => {
      const { error } = await sb.rpc('note_pin', { p_conversation: c.id, p_kind: self.kind, p_target: self.id, p_on: on });
      if (error) return oops(error); track(on ? 'note_pin' : 'note_unpin'); refresh(); };
    const el = h('article', { class: 'conv' + (pinned ? ' pinnednote' : '') },
      h('div', { class: 'convhead' },
        h('p', {}, pinned ? h('span', { class: 'pinlabel' }, icon('pin', 14), h('span', { i18n: 'notes.main' })) : null,
          h('strong', { text: dayOf(c.happened_on) }), where ? [' · ', where] : null),
        moreMenu([
          { label: t('common.edit'), icon: 'pen', onclick: async () => el.replaceWith(await convForm(c)) },
          pinnable ? { label: t(pinned ? 'notes.unpin' : 'notes.pin'), icon: 'pin', onclick: () => pin(!pinned) } : null,
          { label: t('common.delete'), danger: true, onclick: async () => {
            if (!confirm(t('notes.delete_confirm'))) return;
            const { error } = await sb.from('conversations').delete().eq('id', c.id); if (error) return oops(error); refresh(); } }], t('notes.more'))),
      h('div', { class: 'note' }, renderNote(c.body)));
    return el;
  };
  const add = h('button', { class: 'btn small ghost withicon', onclick: async e => e.currentTarget.replaceWith(await convForm(null)) }, icon('plus', 16), h('span', { i18n: 'notes.add' }));
  box.append(h('h2', { i18n: 'notes.heading' }), h('p', { class: 'hint', i18n: 'notes.private' }), ...convs.map(entry), open ? await convForm(null) : add);
  return box;
}

// ---------- disconnect, and the menu on a person's page (new-look 58) ----------
// who: { member: id }, plus name (what the lines call them) and title (their whole name).
const callName = p => p.first_name || fullName(p);
// Where you stand with a member: saved, and the connection or request between you. null when it couldn't be read.
async function standing(id) {
  const got = await Promise.all([
    read(s => sb.from('saved_contacts').select('member').eq('owner', me.id).eq('member', id).is('removed_at', null).abortSignal(s)),
    read(s => sb.from('connections').select('*').in('requester', [me.id, id]).in('addressee', [me.id, id]).abortSignal(s))]);
  if (got.some(r => r.state === 'failed')) return null;
  const between = await askBetween((got[1].data || [])[0]);
  return between && { saved: (got[0].data || []).length > 0, ...between };
}
// The connection or the live request between you and a member, from their `connections` row: { conn }, with `mine` (you
// asked: when, and the day you could ask again) or `theirs` (they asked you, as asks_for_me gives it). The row alone
// can't say: it stays when you pressed Not now, or when a request has run out, and then this answers {}, so they're
// someone you can press Connect for (after a Not now that connects you). null when it couldn't be read.
async function askBetween(conn) {
  if (!conn || conn.status === 'accepted') return { conn };
  if (conn.requester === me.id) {
    const r = await read(s => sb.rpc('my_requests').abortSignal(s));
    if (r.state === 'failed') return null;
    if (r.state === 'refused') return { conn, mine: { sent_at: conn.created_at } };
    const mine = ((r.data || {}).sent || []).find(x => x.connection_id === conn.id);
    return mine ? { conn, mine } : {};
  }
  const r = await read(s => sb.rpc('asks_for_me', { p_connection: conn.id }).abortSignal(s));
  if (r.state === 'failed') return null;
  const theirs = (r.data || [])[0];
  return theirs ? { conn, theirs } : {};
}
const personPop = ({ cls = '', ...o }) => settingsDialog({ okLast: true, xSize: 18, returnTo: () => document.querySelector('main .sheetmenu > summary'), ...o, cls: 'persondlg ' + cls });

// Asks first, in the app's own pop-up; it stays open if the disconnect didn't go through.
async function disconnectFrom(who, connection, nav, redraw) {
  const name = who.name, mine = sameMember(); let ended = false;   // mine: nothing more is sent or said once the member who opened this has gone
  const yes = await personPop({ cls: 'ask', title: t('member.disconnect_title', { name }), ok: t('member.disconnect'),
    body: h('ul', { class: 'say' }, ['member.not_told_line', 'member.disconnect_details', 'member.disconnect_stay', 'member.disconnect_again'].map(k => h('li', { text: t(k, { name }) }))),
    submit: async () => {
      const r = await sendSame(s => sb.rpc('connection_remove', { p_connection: connection }).abortSignal(s));
      if (!mine()) return false;
      if (r.state !== 'answered') return dialogError(r.error);
      ended = (r.data || {}).state === 'removed';
      track('connect_remove'); return true;
    } });
  if (!yes || !nav.live()) return;
  // 'none': that connection had already ended, by an earlier try or by the other person. If you two are connected again
  // since, the page just loads again as it is now.
  if (!ended) { const at = await standing(who.member); if (!mine() || !nav.live()) return; if (!at || (at.conn && at.conn.status === 'accepted')) return redraw(); }
  // by id: someone who isn't listed can stop being found by their handle once you aren't connected
  nav.address('#/m/' + encodeURIComponent(who.member));
  redraw(who.member);
  const done = await personPop({ title: t('member.disconnected_title'), ok: t('common.done'), cancel: false, body: h('p', { text: t('member.disconnected_body', { name }) }) });
  if (done) nav.go('#/contacts');
}
// ---------- blocking a person (new-look 58 part 2) ----------
ICONS.block = 'M4 12a8 8 0 1 0 16 0a8 8 0 1 0-16 0M6.5 6.5l11 11';
// Whom you've blocked, as a Map of id to row; null when it couldn't be read.
async function blocksNow() {
  const r = await myBlocks();
  return r.state === 'answered' ? new Map((r.data || []).map(b => [b.id, b])) : null;
}
// The same for a list, which doesn't wait long for it: null after a second and a half too. The list is drawn once with what's
// known, and never changes after: a button that turns into another gets pressed by mistake.
const blocksSoon = () => Promise.race([blocksNow(), new Promise(done => setTimeout(done, 1500, null))]);
// Asks first, then says what follows. who: as disconnectFrom's, plus `connected` and `works` (the names of the businesses they work at).
// The boards and teams you're both on, and the businesses they work with, are read as it opens and go in when they come:
// the question never waits for them, and until then it names the businesses their page does.
async function blockPerson(who, nav, redraw) {
  let pressed = null;
  const name = who.name, mine = sameMember(), stops = h('li', { text: t('block.stops', { name }) }), works = h('li', {});
  const worksWith = list => { works.textContent = worksLine(name, list); works.hidden = !list.length; };
  worksWith(who.works || []);
  read(s => sb.rpc('block_question', { p_member: who.member }).abortSignal(s)).then(r => {
    const places = ((r.data || {}).shared || []).filter(s => s.kind === 'board' || s.kind === 'team');
    stops.after(...places.map(s => h('li', {}, withNode('block.both_' + s.kind, 'place', h('strong', { text: s.name })))));
    if (r.data && r.data.businesses) worksWith(r.data.businesses.map(b => b.name));
  });
  const yes = await personPop({ cls: 'ask', title: t('block.title', { name }), ok: t('block.menu', { name }),
    body: h('ul', { class: 'say' }, h('li', { text: t(who.connected ? 'block.disconnected' : 'member.not_told_line', { name }) }), stops,
      works),
    leave: true, submit: () => pressed = (async () => {
      const r = await setBlocked(who.member, true);
      if (!mine()) return false;
      if (r.state !== 'done') { if (isGone(r.refused)) fail(r.refused); return { text: notDone(r, 'block.not_blocked', name) }; }
      track('member_block'); return true;
    })() });
  if (!pressed) return;
  const blocked = yes || await pressed === true;   // left while it was on its way: it may have gone through all the same
  if (!mine() || !nav.live()) return;
  if (!blocked) return redraw(who.member);          // no answer, or a no: the page as it now stands
  nav.address('#/m/' + encodeURIComponent(who.member));   // by id, as after a disconnect
  redraw(who.member);
  if (!yes) return;
  let report = false;
  const done = await personPop({ title: t('block.you_blocked', { name }), ok: t('common.done'), cancel: false,
    body: h('p', {}, withNode('block.change_mind', 'where', h('a', { href: '#/contacts/blocked/' + who.member, i18n: 'block.where', onclick: e => e.currentTarget.closest('dialog').close() }))),
    buttons: shut => [h('button', { type: 'button', class: 'btn small ghost', text: t('report.too', { name }), onclick: e => { report = true; shut(e); } })] });
  if (report) return reportPerson(who, nav, redraw, true);
  if (done) nav.go('#/contacts');
}
// ---------- reporting a person (new-look 58 part 3) ----------
// The form, then the thanks. It goes to the app owner only, and changes nothing between the two. who: as blockPerson's.
// blocked: you've blocked them already, so blocking isn't offered after. Nothing about it is tracked: Stats would show it.
const REPORT_REASONS = ['unwanted', 'unsafe', 'pretending', 'other'], REPORT_MAX = 2000;
async function reportPerson(who, nav, redraw, blocked) {
  const name = who.name, mine = sameMember();
  let last = {};   // what was last sent, and its id: the same again is the same report, and changed words are a new one
  let busy = false, running = null, block = false;
  const picks = REPORT_REASONS.map((r, i) => h('input', { type: 'radio', name: 'reason', value: r, checked: i === 0,
    onkeydown: e => { if (e.key === 'Enter') e.preventDefault(); } }));   // Enter there would send it
  const note = h('textarea', { rows: 3, maxlength: REPORT_MAX, placeholder: t('report.what_hint') });
  const fields = h('div', { class: 'reportform' }, h('div', { class: 'reasons', role: 'radiogroup', 'aria-label': t('report.why') },
    picks.map(x => h('label', { class: 'radiorow' }, x, h('span', { i18n: 'report.' + x.value })))),
    h('label', { class: 'what' }, h('span', { class: 'label', i18n: 'report.what' }), note), h('p', { class: 'hint', i18n: 'report.danger' }));
  const send = async () => {
    const words = note.value.trim(), reason = picks.find(x => x.checked).value;
    if (last.reason !== reason || last.words !== words) last = { id: crypto.randomUUID(), reason, words };
    const r = await sendSame(s => sb.rpc('member_report', { p_id: last.id, p_member: who.member, p_reason: reason, p_note: words }).abortSignal(s));
    if (!mine()) return false;   // the member who wrote it has gone: nothing is said
    if (r.state === 'answered') return true;
    console.error(r.error);
    if (isGone(r.error)) fail(r.error);
    return r.state === 'refused' ? { text: t('report.not_sent'), left: t('report.left_not_sent', { name }) } : { text: t('block.unsure'), left: t('report.left_unsure', { name }) };
  };
  const yes = await personPop({ title: t('report.menu', { name }), ok: t('report.send'), leave: true, body: [h('p', { class: 'lead', text: t('report.goes_to', { name }) }), fields],
    submit: () => { busy = fields.inert = true; return running = send().finally(() => { busy = fields.inert = false; }); } });
  if (!yes || !nav.live()) {   // left while it was on its way: what became of it, in passing
    const r = yes || (busy && await running);
    if (r) flash(r === true ? t('report.left_sent') : r.left, r === true ? 'ok long' : 'bad long', 6000);
    return;
  }
  await personPop({ title: t('report.thanks'), ok: t('common.done'), cancel: false,
    body: [h('p', { i18n: 'report.thanks_body' }), blocked ? null : h('p', { class: 'more', text: t('report.block_too', { name }) })],
    buttons: shut => blocked ? [] : [h('button', { type: 'button', class: 'btn small ghost', text: t('block.menu', { name }), onclick: e => { block = true; shut(e); } })] });
  if (block && nav.live()) await blockPerson(who, nav, redraw);
}
const reportItem = (who, block, nav, redraw) => ({ label: t('report.menu', { name: who.name }), hint: t('report.menu_hint'), icon: 'flag', onclick: () => reportPerson(who, nav, redraw, !!block) });
// What blocking them leaves alone: the businesses they work at, by name up to two
const worksLine = (name, works) => !works.length ? '' : works.length > 2 ? t('block.business_many', { name })
  : t(works[1] ? 'block.business_two' : 'block.business', { name, business: works[0], other: works[1] });
// Someone you've blocked, found by typing a name: "Blocked" where how you're linked shows, and Open in place of Connect.
// Their page has Unblock.
const blockedPill = () => h('span', { class: 'pill small dirstate', i18n: 'block.blocked' });
const openPerson = p => h('a', { class: 'btn small ghost', href: memberHref(p), i18n: 'block.open' });
// What's said when a block, an unblock or an undo isn't done: how things still stand, or that it isn't known
const notDone = (r, key, name) => t(r.state === 'unsure' ? 'block.unsure' : key, { name });
// Unblock, or Undo (blocks again, without asking). Answers true once it's done; else it has said how things stand, in `at`:
// the box or row the button is in. In passing only when that has gone from the screen.
async function setBlock(id, name, on, at) {
  const old = at && at.querySelector('.notdone'); if (old) old.remove();
  const mine = sameMember(), r = await setBlocked(id, on);
  if (!mine()) return false;
  if (r.state === 'done') { track(on ? 'member_block' : 'member_unblock'); return true; }
  const words = notDone(r, on ? 'block.not_undone' : 'block.not_unblocked', name);
  if (isGone(r.refused)) fail(r.refused);
  else if (!at || !at.isConnected) flash(words, 'bad long', 6000);
  else { const said = h('p', { class: 'cardsay red notdone', role: 'alert', text: words }); at.append(said); said.scrollIntoView({ block: 'nearest' }); }
  return false;
}
const boxOf = b => b.closest('.saybox');
const unblockHere = (who, redraw) => once(async b => { if (await setBlock(who.member, who.name, false, boxOf(b))) await redraw(who.member, 'unblocked', b); });
// The menu's line: Block, or Unblock in its place
const blockItem = (who, block, nav, redraw) => block
  ? { label: t('block.unblock_name', { name: who.name }), hint: t('member.not_told', { name: who.name }), icon: 'block', onclick: async () => { if (await setBlock(who.member, who.name, false, document.querySelector('main .blockbox'))) redraw(who.member, 'unblocked'); else land(document.querySelector('main .sheetmenu > summary')); } }
  : { label: t('block.menu', { name: who.name }), hint: t('block.menu_hint', { name: who.name }), icon: 'block', onclick: () => blockPerson(who, nav, redraw) };
// What a person's page says about a block, only to the one who blocked: that you have, or that you've just unblocked them.
// say 'unavailable': they couldn't be asked when you pressed Connect. null: nothing to say, and Connect is there.
function blockBox(p, block, say, redraw) {
  const name = callName(p), who = { member: p.id, name };
  const small = (key, onclick, cls) => h('button', { type: 'button', class: 'btn small ' + cls, i18n: key, onclick });
  if (block) return sayBox(t('block.you_blocked', { name }), t('block.since', { name, date: dayMonth(block.blocked_at) }), { live: true, cls: 'askbox blockbox',
    kids: h('div', { class: 'btns' }, small('block.unblock', unblockHere(who, redraw), 'ghost')) });
  if (say === 'unblocked') return sayBox(t('block.unblocked'), t('block.unblocked_body', { name }), { live: true, cls: 'askbox blockbox',
    kids: h('div', { class: 'btns' }, small('ask.ask', pressConnect(p, redraw), 'pink'),
      small('block.undo', once(async b => { if (await setBlock(p.id, name, true, boxOf(b))) await redraw(p.id, undefined, b); }), 'ghost')) });
  return say === 'unavailable' ? unavailableBox(name, 'askbox') : null;
}
// Connect was pressed and you can't ask them again yet: said where the button was. say: askToConnect's answer. A block, a
// connection or a request read since then says how you stand, and this doesn't.
const waitHere = (p, at, box, say) => box || at.conn || !say || !say.until ? null : waitBox(callName(p), say, 'askbox');
// What you wrote about someone, to read: how you met, your tags, where you met. null when it couldn't be read.
async function yourWords(id) {
  const first = await Promise.all([
    read(s => sb.from('contact_notes').select('how_met').eq('owner', me.id).eq('contact', id).abortSignal(s)),
    read(s => sb.from('contact_tags').select('tag').eq('owner', me.id).eq('contact', id).abortSignal(s)),
    read(s => sb.from('met_at').select('event_id,log_event_id').eq('owner', me.id).eq('member_id', id).abortSignal(s))]);
  if (first.some(r => r.state === 'failed')) return null;
  const [{ data: notes }, { data: tags }, { data: mets }] = first;
  const evIds = (mets || []).map(m => m.event_id).filter(Boolean), logIds = (mets || []).map(m => m.log_event_id).filter(Boolean);
  const second = await Promise.all([
    evIds.length ? read(s => sb.from('events').select('id,title').in('id', evIds).abortSignal(s)) : { data: [] },
    logIds.length ? read(s => sb.from('my_log_events').select('id,name').in('id', logIds).abortSignal(s)) : { data: [] }]);
  if (second.some(r => r.state === 'failed')) return null;
  const met = [...(second[0].data || []).map(e => h('a', { href: '#/event/' + e.id, text: e.title })), ...(second[1].data || []).map(l => h('a', { href: '#/log/' + l.id, text: l.name }))];
  return [kv('contacts.how_met', ((notes || [])[0] || {}).how_met), tagsLine(tags),
    met.length ? kv('contacts.met_at', met.flatMap((n, i) => i ? [', ', n] : [n])) : null];
}
const tagsLine = tags => (tags || []).length ? kv('ctags.heading', h('span', { class: 'pills' }, tags.map(x => h('span', { class: 'pill', text: x.tag })))) : null;
const unsaveItem = (id, redraw) => ({ label: t('member.unsave'), icon: 'x', onclick: async () => {
  const { error } = await sb.rpc('contact_unsave', { p_member: id });
  if (error) return fail(error); track('contact_unsave', 'member_page'); redraw(); } });
// ---------- asking to connect, and answering (new-look 120) ----------
// A press that's answered by drawing the page or the list again takes its own button away. Once drawn, the focus goes to
// what `find` answers: what took the button's place, or the next thing (land(): never away from where the person is now).
async function focusAfter(nav, drawn, find) { await drawn; if (nav.live()) land(find()); }
// The same when the whole page was drawn again, which takes the focus from wherever it was. `pressed` had it, or nothing:
// it goes to what answers the press. Else the person had moved: it's put back in the same place, caret and words too
// (the note they're writing, the menu's search, the same button on the new page), or left alone.
function settle(pressed, find) {
  const { el: was, node, offset } = leftAt || {}; leftAt = null;
  if (!was || was === document.body || was === pressed || document.activeElement !== document.body) return land(find());
  const twin = was.isConnected ? was : was.matches('#side input') ? document.querySelector('#side input[type=search]')
    : was.matches('a,button,summary') ? [...app.querySelectorAll(was.tagName)].find(x => x.textContent === was.textContent && x.getAttribute('aria-label') === was.getAttribute('aria-label')) : null;
  if (!twin) return was.matches('a,button,summary') ? land(find()) : undefined;   // that button went too
  if (twin !== was && was.matches('input')) twin.value = was.value;
  twin.focus({ preventScroll: true });
  if (twin.matches('input[type=search]')) twin.setSelectionRange(was.selectionStart, was.selectionEnd);
  else if (node && twin.contains(node) && twin.isContentEditable) getSelection().collapse(node, offset);
}
// A press already on its way does nothing the second time
const once = run => async e => {
  const b = e.currentTarget;
  if (b.hasAttribute('aria-busy')) return;
  b.setAttribute('aria-busy', 'true');
  try { await run(b); } finally { b.removeAttribute('aria-busy'); }
};
const firstIn = box => [...box.querySelectorAll('a[href],button')].find(el => el.getClientRects().length);
// on a person's page: the box about your request, else "Connected", else the first button (Connect)
const personLands = () => document.querySelector('main .askbox') || document.querySelector('main .status.linked') || document.querySelector('main .actions .btn') || document.querySelector('main [role=alert] .btn');
// The words that take a Connect or Save button's place where it stood
function saidInstead(btn, cls, got, name) {
  const key = { connected: 'member.connected', saved: 'member.saved', unavailable: 'block.unavailable', not_saved: 'block.save_unavailable' }[got] || 'contacts.requested';
  const said = h('span', { class: cls + ' asksaid', role: 'status', tabindex: '-1', text: t(key, { name }) });
  btn.replaceWith(said); land(said);
}
// Every plain Connect button. Answers 'sent' or 'connected'; 'unavailable' when they can't be asked, which the caller
// says where the button stood; null when nothing was sent, and then it has said why. box and look: as unblockDialog's.
// With box, a wait is answered too, for waitBox: { until, … }.
const passing = (words, bad) => flash(words, bad ? 'bad long' : 'ok', bad ? 6000 : undefined);
async function askToConnect(id, name, { box, look, still = () => true } = {}) {
  const { data, error } = await sb.rpc('connect_request', { p_member: id, p_message: null, p_source: 'app' }), st = data && data.state;
  if (!still()) {   // where it was pressed has gone: it stands, and nothing is said
    if (!error && !['wait', 'unavailable', 'blocked'].includes(st)) track('connect_request');
    return null;
  }
  if (error) { connectFailed(error, name); return null; }
  if (st === 'wait') { if (box) return data; waitDialog(name, data); return null; }
  if (st === 'unavailable') return st;
  const got = st === 'blocked' ? await unblockDialog(id, name, 'app', null, { box, look, say: passing }) : st === 'connected' ? st : 'sent';
  if (got === 'sent' || got === 'connected') track('connect_request');
  return got;
}
// Connect on a person's page, which is drawn again with the answer
const pressConnect = (p, redraw) => once(async b => {
  const got = await askToConnect(p.id, callName(p), { box: true, look: () => redraw(undefined, undefined, b) });
  // by id: their handle may find nobody now, and the page still says whose it is
  if (got) await redraw(got === 'unavailable' ? p.id : undefined, got === 'unavailable' || got.until ? got : undefined, b); });
// Accept, given the request's id (null when it wasn't among the ones waiting) and who asked. Answers 'connected';
// 'already' when that request has gone because you two are connected by now, from another tab or device; 'gone' when they
// took it back, or it ran out; 'away' when it can't be answered for now, though it may be there again; or null when it couldn't be sent or read (it has said so). A try with no answer may have
// landed, so the connection is read before saying it didn't.
async function acceptAsk(connection, who, bad = fail) {   // bad(error, words): what to say when it wasn't done
  const mine = sameMember();
  const r = connection ? await sendSame(s => sb.rpc('connection_accept', { p_connection: connection }).abortSignal(s)) : null;
  if (!mine()) return null;   // whoever pressed has gone: nothing more is sent or said
  if (r && r.state === 'refused' && r.error.code === 'P0002' && r.error.details === 'away') return 'away';
  if (!r || (r.state === 'refused' && r.error.code === 'P0002')) {   // how you two stand now
    const at = await standing(who);
    if (!mine()) return null;
    if (!at) { bad(new Error('how you stand could not be read'), 'scan.again_unsure'); return null; }
    if (at.conn && at.conn.status === 'accepted') return 'already';
    return at.theirs && at.conn.id !== connection ? acceptAsk(at.conn.id, who, bad) : 'gone';   // they've asked again since
  }
  if (r.state !== 'answered') {
    const now = await read(s => sb.from('connections').select('status').eq('id', connection).abortSignal(s));
    if (!mine()) return null;
    if (((now.data || [])[0] || {}).status !== 'accepted') { bad(r.error, r.state === 'refused' ? 'common.error' : now.state === 'answered' ? 'scan.again_failed' : 'scan.again_unsure'); return null; }
  }
  track('connect_accept');
  return 'connected';
}
// Not now. Answers 'done' (gone already: nothing left to say no to), or null when it wasn't done, and then it has said so
async function notNowAsk(connection, bad = fail) {
  const mine = sameMember(), r = await sendSame(s => sb.rpc('connection_decline', { p_connection: connection }).abortSignal(s));
  if (!mine()) return null;
  if (r.state !== 'answered') {   // no answer: it may have landed all the same
    const now = await read(s => sb.rpc('asks_for_me', { p_connection: connection }).abortSignal(s));
    if (!mine()) return null;
    if (now.state !== 'answered' || (now.data || []).length) { bad(r.error, r.state === 'refused' ? 'common.error' : now.state === 'answered' ? 'scan.again_failed' : 'scan.again_unsure'); return null; }
  }
  track('connect_not_now'); return 'done';
}
const sayConnected = name => flash(t('dir.connected_now', { name }), 'ok');
// The request you pressed Accept on isn't there any more: says so, and offers to ask them instead. With box, answers a wait
async function goneDialog(id, name, box) {
  const yes = await appDialog({ title: t('ask.gone'), body: h('p', { class: 'typed', text: t('ask.gone_body', { name }) }), ok: t('ask.ask') });
  const got = yes && await askToConnect(id, name, { box });
  if (got === 'sent') flash(t('dir.request_sent', { name }), 'ok');
  if (got === 'unavailable') flash(t('block.unavailable', { name }));
  if (got === 'connected') sayConnected(name);
  return got && got.until ? got : undefined;
}
// Connect, or Accept when they asked you; nothing once you're connected or have asked. at: standing()
const connectButton = (p, at, redraw) => at.mine || (at.conn && at.conn.status === 'accepted') ? null
  : at.theirs ? h('button', { class: 'btn small', i18n: 'contacts.accept', onclick: once(async b => {
      const got = await acceptAsk(at.conn.id, p.id);
      const wait = got === 'gone' ? await goneDialog(p.id, callName(p), true) : undefined;
      if (got === 'away') flash(t('ask.away'));
      if (got) await redraw(undefined, wait, b); }) })
  : h('button', { class: 'btn small', i18n: 'contacts.connect', onclick: pressConnect(p, redraw) });
// While your request is out: when you asked, and Cancel request, which asks first and says until when you couldn't ask
// again. redraw(id, 'late') then says so if they'd already said yes.
const sentBox = (p, at, redraw) => sayBox(t('scan.sent'), t('ask.on', { date: dayMonth(at.mine.sent_at) }), { big: true, live: true, cls: 'askbox',
  kids: at.mine.ask_again_from ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'ask.cancel', onclick: () => cancelAsk(p, at, redraw) }) : null });
async function cancelAsk(p, at, redraw) {
  const name = callName(p), id = at.conn.id, mine = sameMember();
  const yes = await appDialog({ cls: 'setdlg persondlg cancelask', title: t('ask.cancel_title'), ok: t('ask.cancel'), okLast: true, cancel: false,
    body: [h('p', { text: t('ask.cancel_until', { name, date: longDay(at.mine.ask_again_from) }) }), h('p', { text: t('ask.cancel_scan', { name }) })],
    buttons: [h('button', { type: 'button', class: 'btn ghost', i18n: 'ask.keep', onclick: e => { const d = e.currentTarget.closest('dialog'); if (!d.querySelector('[aria-busy]')) d.close(); } })],
    submit: async () => {
      const r = await sendSame(s => sb.rpc('connection_take_back', { p_connection: id }).abortSignal(s));
      if (!mine()) return false;
      if (r.state === 'answered') return true;
      const now = await askBetween(at.conn);   // no answer: it may have landed all the same
      if (now && !now.mine) return true;
      return dialogError(r.error);
    } });
  if (yes && mine()) redraw(undefined, 'late');   // the page says so if they turn out to be connected
}
// Their yes landed before your Cancel request did
function lateBox(who, connection, nav, redraw) {
  const box = sayBox(t('ask.late', { name: who.name }), t('ask.late_body', { name: who.name }), { big: true, live: true, cls: 'askbox',
    kids: h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'ask.stay', onclick: () => { box.remove(); land(personLands()); } }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'member.disconnect', onclick: () => disconnectFrom(who, connection, nav, redraw) })) });
  return box;
}

// What a member sees of someone who isn't available for now, asked only where the page would be "not found" or a bare name.
// { state }: 'details' (connected or saved), 'request' (they asked you), 'asked' (you asked them), each with id, first_name
// and last_name; or 'card'. null is no, and so is no answer, or a database without it: the page is what it would have been.
async function awayNow({ id = null, handle = null }) {
  const r = await read(s => sb.rpc('member_away', { p_member: id, p_handle: handle }).abortSignal(s), { tries: 1, limitMs: 3000 });
  return r.state === 'answered' && r.data || null;
}
const awayCard = () => cardOnHold('#/contacts', t('nav.back_to', { name: t('contacts.heading') }));
// Someone whose profile you can't read (not listed, and not connected to you), who is in your contacts or has a request
// between you, or whom you've blocked: their name and picture, where you stand, what you wrote, and nothing else of
// theirs. With none of those, their name and picture and the menu. Answers 'failed' when that couldn't be read.
// away: awayNow()'s answer, when it's been read
async function savedContactView(p, redraw, block, say, away) {
  const nav = here(), { page } = nav;
  const [at, off] = await Promise.all([standing(p.id), away || awayNow({ id: p.id })]); if (!at) return 'failed';
  const box = blockBox(p, block, say, redraw), wait = waitHere(p, at, box, say), known = at.saved || at.conn || box || wait;
  const state = !block && off && off.state;
  if (state === 'details') return nav.run(() => awayView(p, at, redraw));
  if (state === 'request' && !box && !wait) return page(backLink('#/contacts', t('contacts.heading')), h('section', { class: 'card pinned awayask' }, h('p', { class: 'typed', i18n: 'ask.away' }))) || true;
  if (state === 'card' && !box && !wait) return page(awayCard()) || true;
  const words = known && await yourWords(p.id); if (known && !words) return 'failed';
  const who = { member: p.id, name: callName(p), connected: !!at.conn && at.conn.status === 'accepted' };
  page(backLink('#/contacts', t('contacts.heading')),
    h('section', { class: 'card pinned nameonly' },
      h('div', { class: 'who' }, badged(avatar(p, 'lg'), at.mine || box ? 'asked' : null), h('div', {}, h('h1', { text: fullName(p) }))),
      at.saved && !block ? h('p', { class: 'status' }, icon('check', 16), h('span', { text: t('member.saved') })) : null,
      theirWords(at),
      h('div', { class: 'btns actions' }, known && !box && !wait ? connectButton(p, at, redraw) : null,
        moreMenu([at.saved && !block ? unsaveItem(p.id, redraw) : null, blockItem(who, block, nav, redraw), reportItem(who, block, nav, redraw)], null, fullName(p))),
      box || wait || (at.mine ? sentBox(p, at, redraw) : null),
      box ? h('p', { class: 'hint blocklater', i18n: 'block.later' }) : null,
      at.saved || block ? h('div', {}, h('h2', { i18n: 'member.just_for_you' }), words, await conversationsBlock({ kind: 'member', id: p.id }), h('p', { class: 'hint', i18n: 'member.just_for_you_hint' })) : null));
  return true;
}
// Someone you're connected to, or saved, whose details aren't available for now: their name and initials, and what you wrote.
// The same page for either; the menu can take them out of your contacts, block or report them. Never why.
async function awayView(p, at, redraw) {
  const nav = here(), { page } = nav, connected = !!at.conn && at.conn.status === 'accepted';
  const [words, notes] = await Promise.all([yourWords(p.id), conversationsBlock({ kind: 'member', id: p.id })]);
  if (!words) return 'failed';
  const some = words.some(Boolean) || !!notes.querySelector('.conv');
  const who = { member: p.id, name: callName(p), title: fullName(p), connected };
  page(backLink('#/contacts', t('contacts.heading')),
    h('section', { class: 'card pinned nameonly awayperson' },
      h('div', { class: 'who' }, badged(avatar({ ...p, avatar_path: null }, 'lg'), at.mine ? 'asked' : null), h('div', {}, h('h1', { text: fullName(p) }))),
      h('p', { text: t('away.details', { name: who.name }) }), some ? h('p', { i18n: 'away.notes' }) : null,
      h('div', { class: 'btns actions' }, moreMenu([
        connected ? { label: t('member.disconnect'), hint: t('member.not_told', { name: who.name }), icon: 'unlink', onclick: () => disconnectFrom(who, at.conn.id, nav, redraw) } : at.saved ? unsaveItem(p.id, redraw) : null,
        blockItem(who, null, nav, redraw), reportItem(who, null, nav, redraw)], null, who.title)),
      at.mine ? sentBox(p, at, redraw) : null,
      some ? h('div', {}, h('h2', { i18n: 'member.just_for_you' }), words, notes, h('p', { class: 'hint', i18n: 'member.just_for_you_hint' })) : null));
  return true;
}
// The message that came with their request (ticket 16), as text
const theirWords = at => at.theirs && typeof at.theirs.message === 'string' && at.theirs.message.trim() ? h('p', { class: 'reqmsg memberreq', text: '“' + at.theirs.message + '”' }) : null;

// ---------- a contact who deleted their account (ticket 29) ----------
// Their profile can't be read any more. If they were someone's contact, what that person wrote stays theirs: the name
// they knew them by, marked "No longer on the app", how they met, their tags, where they met and their notes. Nothing
// from the deleted profile, and nothing that sends anything (no connect, introduce, invite or card). Answers false when
// id isn't a former member, so the page says "not found" as before, and 'failed' when that couldn't be checked.
async function keptContactView(id) {
  const nav = here(), { page } = nav;
  const fm = await read(s => sb.rpc('former_members', { p_ids: [id] }).abortSignal(s));
  if (fm.state === 'failed') return 'failed';
  if (fm.state !== 'answered' || !(fm.data || []).some(x => (typeof x === 'string' ? x : x && (x.former_members || x.id)) === id)) return false;
  const [names, words] = await Promise.all([
    read(s => sb.from('former_contacts').select('name').eq('owner', me.id).eq('member', id).abortSignal(s)), yourWords(id)]);
  if (names.state === 'failed' || !words) return 'failed';
  const name = ((names.data || [])[0] || {}).name || t('net.former_member');
  page(backLink('#/contacts', t('contacts.heading')),
    h('section', { class: 'card pinned keptcontact' },
      h('div', { class: 'who' }, avatar({ name }, 'lg'), h('div', {}, h('h1', { text: name }),
        h('p', {}, h('span', { class: 'pill small quiet nolonger', i18n: 'ct.kind_no_longer' })))),
      words,
      h('div', {}, h('h2', { i18n: 'member.just_for_you' }), await conversationsBlock({ kind: 'member', id }), h('p', { class: 'hint', i18n: 'member.just_for_you_hint' }))));
  return true;
}

// ---------- a member's page ----------
// Its reads go through db.js (ticket 09): tried again, with a time limit. One that fails shows "Couldn't connect" with
// Try again; only an answer with no such member says the member doesn't exist.
// say: 'late' when they'd said yes before your Cancel request landed
// typing: the notes block as it stood, with a note being typed, to put back in the page, by Try again too if it fails
async function memberView(x, say, typing) {
  const nav = here(), { page } = nav;
  // Drawn again after a press here: a note being typed is put back as it was, and the focus goes to what answers the press
  // pressed: the button, given by a press whose answer can take a while; without it, the button the focus is on
  const redraw = async (to = x, what, pressed = document.activeElement.closest('a,button,summary')) => {
    const notes = document.querySelector('main .convs');
    leftAt = null;
    try { await nav.run(() => memberView(to, what, notes && notes.querySelector('form') ? notes : null), 'again'); } catch (e) { return; }   // said by nav.run
    if (nav.live()) settle(pressed, personLands);
  };
  const putBack = () => { const now = typing && nav.live() && document.querySelector('main .convs'); if (now && now !== typing) now.replaceWith(typing); };
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const failed = () => page(h('section', { class: 'card pinned', role: 'alert' }, h('h1', { i18n: 'app.load_failed' }),
    h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => memberView(x, say, typing)) }))));
  const [got, blocks] = await Promise.all([read(s => { const q = sb.from('profiles').select('id,handle,first_name,last_name,aka,city,roles,company,linkedin,avatar_path');
    return (isUuid(x) ? q.eq('id', x) : q.ilike('handle', x)).limit(1).abortSignal(s); }), blocksNow()]);
  if (got.state !== 'answered' || !blocks) return failed();
  const p = (got.data || [])[0];
  if (!p && isUuid(x)) { const kept = await nav.run(() => keptContactView(x)); if (kept === 'failed') return failed(); if (kept) return putBack(); }
  if (!p) {   // not listed and not connected (ticket 32): their name and picture where they chose to appear, nothing more
    const want = cleanHandle(x).toLowerCase();
    const r = isUuid(x) ? await read(s => sb.rpc('member_names', { p_ids: [x] }).abortSignal(s))
      : await read(s => sb.rpc('find_member', { q: '@' + want }).abortSignal(s));
    if (r.state !== 'answered') return failed();
    const named = (isUuid(x) ? (r.data || []).find(n => n.id === x) : handleMatch(r.data, want)) || blocks.get(x);
    if (named) return await nav.run(() => savedContactView(named, redraw, blocks.get(named.id), say)) === 'failed' ? failed() : putBack();
    const away = await awayNow(isUuid(x) ? { id: x } : { handle: want });
    if (away && away.id) return await nav.run(() => savedContactView(away, redraw, undefined, say, away)) === 'failed' ? failed() : putBack();
    if (away) return page(awayCard());
    return page(h('section', { class: 'card pinned' }, h('p', { i18n: 'member.not_found' })));
  }
  if (p.id === me.id) { nav.go('#/profile'); return; }
  const uid = me.id;
  // a refusal reads as nothing, as before; a failure is the failure page, never a page that looks complete
  const first = await Promise.all([
    read(s => sb.from('connections').select('*').in('requester', [uid, p.id]).in('addressee', [uid, p.id]).abortSignal(s)),
    read(s => sb.from('saved_contacts').select('member').eq('owner', uid).eq('member', p.id).is('removed_at', null).abortSignal(s)),
    read(s => sb.rpc('contact_emails').abortSignal(s)),
    read(s => sb.from('contact_notes').select('*').eq('contact', p.id).abortSignal(s)),
    read(s => sb.from('met_at').select('event_id,log_event_id').eq('member_id', p.id).abortSignal(s)),
    read(s => sb.rpc('events_together', { p_other: p.id }).abortSignal(s)),
    read(s => sb.from('business_members').select('business_id,title').eq('profile_id', p.id).abortSignal(s)),
    read(s => sb.rpc('member_work', { p_profile: p.id }).abortSignal(s))]);
  if (first.some(r => r.state === 'failed')) return failed();
  const [{ data: conns }, { data: savedRow }, { data: emails }, { data: notes }, { data: mets }, { data: together }, { data: work }, { data: theirWork }] = first;
  const at = await askBetween((conns || [])[0]); if (!at) return failed();
  const conn = at.conn, connected = conn && conn.status === 'accepted', mine = at.mine;
  const saved = (savedRow || []).length > 0;   // in your contacts without a connection (7c: members are contacts, not followed)
  const bizIds = (work || []).map(w => w.business_id);
  const evIds = (mets || []).map(m => m.event_id).filter(Boolean), logIds = (mets || []).map(m => m.log_event_id).filter(Boolean);
  const second = await Promise.all([
    bizIds.length ? read(s => sb.from('businesses').select('id,name,handle').in('id', bizIds).abortSignal(s)) : { data: [] },
    evIds.length ? read(s => sb.from('events').select('id,title').in('id', evIds).abortSignal(s)) : { data: [] },
    logIds.length ? read(s => sb.from('my_log_events').select('id,name').in('id', logIds).abortSignal(s)) : { data: [] },
    connected ? { data: [] } : read(s => sb.from('contact_tags').select('tag').eq('contact', p.id).abortSignal(s))]);
  if (second.some(r => r.state === 'failed')) return failed();
  const [{ data: bizs }, { data: evs }, { data: logs }, { data: oldTags }] = second;
  const bizBy = Object.fromEntries((bizs || []).map(b => [b.id, b]));
  const join = nodes => nodes.flatMap((n, i) => i ? [', ', n] : [n]);

  const { data: allIntros } = await sb.from('introductions').select('*');
  const introsHere = (allIntros || []).filter(i => [i.introducer, i.person_a, i.person_b].includes(p.id));
  const introPeople = await profilesById(introsHere.flatMap(i => [i.introducer, i.person_a, i.person_b]), { former: true });
  const nameOf = id => id === uid ? t('net.you') : introPeople[id] ? fullName(introPeople[id]) : '—';
  const introNodes = introsHere.map(i => {
    if (i.introducer !== uid && i.introducer !== p.id) return h('span', { text: t('net.introduced_by_x', { name: nameOf(i.introducer) }) });
    if (i.introducer === uid) return h('span', { text: t('net.you_introduced_to', { name: nameOf(i.person_a === p.id ? i.person_b : i.person_a) }) });
    return h('span', { text: t('net.they_introduced_you', { name: nameOf([i.person_a, i.person_b].find(z => z !== uid)) }) });
  });
  const introPanel = connected ? await introducePanel(p.id, () => redraw()) : null;
  const [{ data: common }, { data: pass }] = connected
    ? await Promise.all([sb.rpc('common_connections', { p_other: p.id, p_lim: 5 }), sb.rpc('pass_on_card', { p_other: p.id })]) : [{}, {}];
  const mHref = '#/m/' + encodeURIComponent(p.handle);
  const commonRow = common && common.count ? h('a', { class: 'common', href: mHref + '/common' },
    h('span', { class: 'faces' }, (common.people || []).map(c => avatar(c, 'sm'))),
    h('span', { text: t(common.count === 1 ? 'member.common_one' : 'member.common', { count: common.count }) })) : null;
  const showCard = pass ? h('a', { class: 'btn small ghost withicon', href: mHref + '/card' }, icon('share', 16), h('span', { i18n: 'member.pass_on' })) : null;
  const doSave = once(async b => {
    const { data, error } = await sb.rpc('contact_save', { p_member: p.id, p_source: 'member_page', p_event: null });
    if (error) return fail(error);
    if (data === false) return flash(t('block.save_unavailable', { name: callName(p) }));
    track('contact_save', 'member_page');
    flash(t('member.saved_now'), 'ok'); await redraw(undefined, undefined, b); });
  // Status as words with a tick; the one main action is Connect when you aren't yet
  const statusLine = connected || (saved && !blocks.has(p.id)) ? h('p', { class: 'status' + (connected ? ' linked' : ''), tabindex: connected ? '-1' : null }, icon('check', 16), h('span', { text: t(connected ? 'member.connected' : 'member.saved') })) : null;
  const m = (emails || []).find(e => e.id === p.id) || {};
  const block = blocks.get(p.id), box = blockBox(p, block, say, redraw), wait = waitHere(p, at, box, say);
  const works = [...new Map([...(theirWork || []).filter(w => w.business_id && w.name).map(w => [w.business_id, w.name]),
    ...(work || []).filter(w => bizBy[w.business_id]).map(w => [w.business_id, bizBy[w.business_id].name])]).values()];
  const who = { member: p.id, name: callName(p), title: fullName(p), connected, works };
  const more = moreMenu([
    connected ? { label: t('member.disconnect'), hint: t('member.not_told', { name: who.name }), icon: 'unlink', onclick: () => disconnectFrom(who, conn.id, nav, redraw) } : null,
    saved && !connected && !block ? unsaveItem(p.id, () => redraw()) : null,
    blockItem(who, block, nav, redraw), reportItem(who, block, nav, redraw)], null, who.title);

  let details = null, justYou = null;
  if (connected) {
    const n = (notes || [])[0] || {};
    const saveNote = async (patch) => {
      const row = Object.assign({ owner: uid, contact: p.id, how_met: n.how_met || null }, patch);
      const { error } = await sb.from('contact_notes').upsert(row);
      if (error) { fail(error); return false; }
      Object.assign(n, patch); track('note_save'); flash(t('common.saved')); return true; };
    // How you met: text, with Edit to change it
    const howWrap = h('div', { class: 'kv' });
    const drawHow = () => howWrap.replaceChildren(h('span', { class: 'label', i18n: 'contacts.how_met' }),
      h('span', { class: 'value' }, n.how_met ? h('span', { text: n.how_met + ' ' }) : h('span', { class: 'muted', i18n: 'contacts.how_met_empty' }), ' ',
        h('button', { type: 'button', class: 'link', i18n: n.how_met ? 'common.edit' : 'contacts.how_met_add', onclick: () => {
          const inp = h('input', { value: n.how_met || '', maxlength: 300, 'aria-label': t('contacts.how_met') });
          howWrap.replaceChildren(h('span', { class: 'label', i18n: 'contacts.how_met' }), h('div', { class: 'inlineedit' }, inp,
            h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.save', onclick: async () => { if (await saveNote({ how_met: inp.value.trim() || null })) drawHow(); } }),
            h('button', { type: 'button', class: 'link', i18n: 'common.cancel', onclick: drawHow })));
          inp.focus(); } })));
    drawHow();
    const chans = Object.entries(m.channels || {}).map(([k, v]) => {
      const link = channelLink(k, v);
      return h('span', { class: 'pill' }, t('channel.' + k) + ': ', link ? h('a', { href: link, target: '_blank', rel: 'noopener', text: v }) : v);
    });
    details = h('div', {},
      m.email ? h('p', {}, h('a', { href: 'mailto:' + m.email, text: m.email })) : null,
      chans.length ? h('div', { class: 'pills' }, chans) : null,
      howWrap);
    justYou = h('div', {},
      h('h2', { i18n: 'member.just_for_you' }),
      await contactTagsBlock(p, true),
      await conversationsBlock({ kind: 'member', id: p.id }),
      h('p', { class: 'hint', i18n: 'member.just_for_you_hint' }));
  }
  // Where they work: their work emails (emails only once you're connected), then any team they're on
  const emailOf = Object.fromEntries(((((emails || []).find(e => e.id === p.id)) || {}).work_emails || []).map(w => [w.id, w.email]));
  const workRows = (theirWork || []).map(w => ({ id: w.id, title: w.title, email: emailOf[w.id] || null,
    name: w.name,
    biz: w.business_id ? { name: w.name, handle: w.handle, logo_path: w.logo_path } : null })).filter(w => w.biz || w.name || w.email);
  const linked = new Set((theirWork || []).map(w => w.business_id).filter(Boolean));
  const teamOnly = (work || []).filter(w => bizBy[w.business_id] && !linked.has(w.business_id));
  let sharedFace = null;
  if (connected && conn.face_id) {   // nothing is shared until you've both said yes
    const ours = conn.face_owner === uid;
    const f = ours ? myWork.find(w => w.id === conn.face_id) : (theirWork || []).find(w => w.id === conn.face_id);
    if (f) sharedFace = { mine: ours, name: ours ? workName(f) || f.email : (f.name || t('work.no_business')) };
  }
  // How it started, while your request is out and once you're connected, when that was a scan: the card was the other
  // person's if you asked, yours if they did. A work card is named by its business.
  const iAsked = !!conn && conn.requester === uid, scannedFace = conn && conn.face_id && (conn.face_owner === uid) !== iAsked
    ? (iAsked ? (theirWork || []).find(w => w.id === conn.face_id) || {} : { name: workName(myWork.find(w => w.id === conn.face_id) || {}) }).name : null;
  const started = mine || connected ? startedBy({ source: (mine && mine.source) || conn.source, you_asked: iAsked, card: scannedFace ? { kind: 'work', business: scannedFace } : null,
    name: who.name, on: mine ? mine.sent_at : conn.created_at }) : null;
  const metNodes = [...(evs || []).map(e => h('a', { href: '#/event/' + e.id, text: e.title })), ...(logs || []).map(l => h('a', { href: '#/log/' + l.id, text: l.name }))];
  const face = avatar(p, 'lg');
  page(backLink('#/contacts', t('contacts.heading')),
    h('section', { class: 'card pinned' },
    h('div', { class: 'who' }, badged(face, mine || box ? 'asked' : connected ? 'link' : null), h('div', {}, h('h1', { text: fullName(p) }), p.aka ? h('p', { class: 'aka', text: t('profile.aka_line', { name: p.aka }) }) : null,
      h('p', { class: 'hint', text: ['@' + p.handle, [roleOf(p), p.company].filter(Boolean).join(', '), p.city].filter(Boolean).join(' · ') }))),
    isAdmin ? adminPhotoSpot(p, face) : null,
    connected && say === 'late' ? lateBox(who, conn.id, nav, redraw) : null,
    statusLine,
    commonRow,
    theirWords(at),
    h('div', { class: 'btns actions' }, box || wait ? null : connectButton(p, at, redraw),
      introPanel ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'net.introduce', onclick: toggle(introPanel) }) : null,
      connected ? h('button', { type: 'button', class: 'btn small ghost savephone', i18n: 'contacts.save_phone', onclick: () => downloadVcard(Object.assign({}, p, { email: m.email, work_email: m.work_email, channels: m.channels })) }) : null,
      showCard,
      saved || connected || box ? null : h('button', { class: 'btn small ghost withicon savecontact', onclick: doSave }, icon('plus', 16), h('span', { i18n: 'member.save' })),
      more),
    introPanel,
    box || wait || (mine ? sentBox(p, at, redraw) : null),
    details ? [h('h2', { i18n: 'sec.contact' }), details] : null,
    p.roles || p.company || p.city || teamOnly.length || workRows.length || safeUrl(p.linkedin) ? h('h2', { i18n: 'sec.work' }) : null,
    workRows.map(workLine),
    kv('person.role', roleOf(p)), kv('person.company', p.company), kv('profile.city', p.city),
    teamOnly.length ? kv('member.works_at', join(teamOnly.map(w => h('a', { href: '#/b/' + bizBy[w.business_id].handle, text: bizBy[w.business_id].name + (w.title ? ' (' + w.title + ')' : '') })))) : null,
    safeUrl(p.linkedin) ? kv('profile.linkedin', h('a', { href: safeUrl(p.linkedin), target: '_blank', rel: 'noopener', text: 'LinkedIn' })) : null,
    started || metNodes.length || (together || []).length || introNodes.length || sharedFace ? h('h2', { i18n: mine || box ? 'ask.might' : 'sec.how_known' }) : null,
    started ? (mine ? kv('ask.how_started', started) : h('div', { class: 'kv' },
      h('span', { class: 'label', text: t('ask.connected_since', { date: dayMonth(conn.accepted_at || conn.created_at) }) }), h('span', { class: 'value', text: started }))) : null,
    sharedFace ? kv(sharedFace.mine ? 'member.you_shared' : 'member.they_shared', sharedFace.name) : null,
    introNodes.length ? kv('net.introductions', join(introNodes)) : null,
    metNodes.length ? kv('contacts.met_at', join(metNodes)) : null,
    (together || []).length ? kv('contacts.together', join(together.map(e => h('a', { href: '#/event/' + e.id, text: e.title })))) : null,
    mine || box ? h('p', { class: 'hint' + (box ? ' blocklater' : ''), i18n: box ? 'block.later' : 'ask.later' }) : null,
    justYou || h('div', {}, h('h2', { i18n: 'member.just_for_you' }), kv('contacts.how_met', ((notes || [])[0] || {}).how_met), tagsLine(oldTags), await conversationsBlock({ kind: 'member', id: p.id }), h('p', { class: 'hint', i18n: 'member.just_for_you_hint' }))));
  putBack();
}

// ---------- inviting to events (roadmap step 2) ----------
// A business's lists are shared with its admins and team. Personal lists are yours alone.
// Nobody found through general search can go in a list: the database only offers people linked to you or the business.
const INVITE_MSG = () => t('lists.invite_default');

// Events you can invite people to: upcoming, that you host or organize, or run by a business you admin.
// null if it couldn't be checked (never the same as "no events").
async function invitableEvents(bizId) {
  const from = new Date().toISOString();
  const COLS = 'id,title,translations,starts_at,timezone,business_id,host_id,cancelled';
  const [r1, r2] = await Promise.all([
    sb.from('event_organizers').select('event_id').eq('profile_id', me.id),
    sb.from('business_members').select('business_id,role').eq('profile_id', me.id)]);
  if (r1.error || r2.error) { console.error(r1.error || r2.error); return null; }
  const orgIds = (r1.data || []).map(o => o.event_id);
  const adminBiz = (r2.data || []).filter(x => x.role === 'admin').map(x => x.business_id);
  const got = await Promise.all([
    sb.from('events').select(COLS).gte('starts_at', from).eq('host_id', me.id).order('starts_at'),
    orgIds.length ? sb.from('events').select(COLS).gte('starts_at', from).in('id', orgIds).order('starts_at') : { data: [] },
    adminBiz.length ? sb.from('events').select(COLS).gte('starts_at', from).in('business_id', adminBiz).order('starts_at') : { data: [] }]);
  if (got.some(r => r.error)) { console.error(got.find(r => r.error).error); return null; }
  const [{ data: a }, { data: b }, { data: c }] = got;
  const seen = new Set();
  return [...(a || []), ...(b || []), ...(c || [])].filter(e => !e.cancelled && e.starts_at >= from && !seen.has(e.id) && seen.add(e.id))
    .filter(e => bizId === undefined || (bizId ? e.business_id === bizId : true))
    .sort((x, y) => x.starts_at.localeCompare(y.starts_at));
}

// Whose event it is, for the line about people who stopped a business's emails (tickets 17 and 19): the business's
// name, "this business" if it couldn't be read, or null for a personal event. `events`: the list already loaded, if any.
const bizNames = {};
async function eventBusinessName(evId, events) {
  let bid = ((events || []).find(e => e.id === evId) || {}).business_id;
  if (bid === undefined) {
    const r = await readTwice(() => sb.from('events').select('business_id').eq('id', evId).maybeSingle());
    if (r.error || !r.data) return null;
    bid = r.data.business_id;
  }
  if (!bid) return null;
  if (!bizNames[bid]) {
    const r = await readTwice(() => sb.from('businesses').select('name').eq('id', bid).maybeSingle());
    if (r.error || !r.data || !r.data.name) return t('skip.this_business');
    bizNames[bid] = r.data.name;
  }
  return bizNames[bid];
}

// The invite box: pick an event (or it's fixed), write the message, send. Looks personal to every guest.
function invitePanel({ eventId, events, listId, ids, label, onSent }) {
  const msg = h('textarea', { rows: 3, maxlength: 1000, 'aria-label': t('lists.invite_message') });
  msg.value = INVITE_MSG();
  const pick = eventId ? null : h('select', { 'aria-label': t('lists.invite_which') },
    h('option', { value: '', i18n: 'lists.invite_pick' }),
    (events || []).map(e => h('option', { value: e.id, text: titleOf(e) + ' · ' + formatDate(e.starts_at, e.timezone) })));
  const note = h('p', { class: 'error', role: 'alert' });
  const send = h('button', { type: 'button', class: 'btn small', i18n: 'lists.invite_send', onclick: async () => {
    note.textContent = '';
    const ev = eventId || (pick && pick.value);
    if (!ev) { note.textContent = t('lists.invite_pick_first'); return; }
    send.disabled = true;
    const people = typeof ids === 'function' ? await ids() : ids;
    const { data, error } = await inviteToEvent({ p_event: ev, p_list: listId || null, p_ids: listId ? null : people, p_message: msg.value });
    send.disabled = false;
    if (error) return fail(error);
    track('invite_sent', ev);
    flashInvited(data, { business: await eventBusinessName(ev, events) });
    if (onSent) onSent(ev, data.invited);
  } });
  return h('div', { class: 'newpanel invitebox' },
    h('h2', { text: label || t('lists.invite_heading') }),
    pick ? (events.length ? field('lists.invite_which', pick) : h('p', { class: 'hint', i18n: 'lists.invite_no_events' })) : null,
    field('lists.invite_message', msg, 'lists.invite_message_hint'),
    note, h('div', { class: 'btns' }, send));
}

// Invites waiting for you: who invited you, their message, the event. Never shows a list.
async function invitesBlock() {
  const { data } = await sb.rpc('my_invites');
  if (!(data || []).length) return null;
  return h('div', { class: 'invites' }, h('h2', { i18n: 'invites.heading' }),
    h('ul', { class: 'plain' }, data.map(i => h('li', { class: 'contact' + (i.seen ? '' : ' fresh') },
      h('p', {}, h('strong', { text: t('invites.from', { name: i.from_name || '—' }) }), i.business_name ? h('span', { class: 'hint', text: ' · ' + i.business_name }) : null),
      i.message ? h('p', { class: 'typed pre', text: i.message }) : null,
      h('p', {}, h('a', { href: '#/event/' + i.event_id, onclick: () => { sb.rpc('invite_opened_in_app', { p_event: i.event_id }); },
        text: ((i.translations && i.translations[locale()] && i.translations[locale()].title) || i.title) + ' · ' + formatDate(i.starts_at, i.timezone) }))))));
}

// For hosts on an event: who's been invited and what happened, per person (Tim, 5 Dec), and the invite box.
async function hostInvitesBlock(id, ev, biz, redraw) {
  const [{ data: stats }, { data: people }, { data: lists }] = await Promise.all([
    sb.rpc('event_invite_stats', { p_event: id }), sb.rpc('event_invite_people', { p_event: id }),
    sb.rpc('my_lists', { p_business: ev.business_id || null })]);
  if (!stats) return null;
  const box = h('div');
  const pick = h('select', { 'aria-label': t('lists.invite_a_list') }, h('option', { value: '', i18n: 'lists.invite_pick_list' }),
    (lists || []).map(g => h('option', { value: g.id, text: g.name + ' (' + g.count + ')' })));
  pick.onchange = () => box.replaceChildren(pick.value ? invitePanel({ eventId: id, listId: pick.value,
    label: t('lists.invite_list', { name: (lists.find(g => g.id === pick.value) || {}).name }), onSent: redraw }) : '');
  // As drawn (design chat, "Host: invite numbers and each person"): numbers, filter chips, each person's steps.
  const n = k => stats[k] || 0;
  const tile = (num, key, sub) => h('div', { class: 'stat' }, h('strong', { text: num }), h('span', { i18n: key }), sub ? h('span', { class: 'hint', text: sub }) : null);
  const list = people || [];
  const filters = {
    all: () => true,
    no_reply: p => !p.rsvp,
    going: p => p.rsvp === 'going',
    not_opened: p => !p.open_count && !p.clicked_at && !p.app_opened_at,
    bounced: p => p.bounced };
  let f = 'all';
  const rows = h('ul', { class: 'plain invitepeople' });
  const chips = h('div', { class: 'fchips', role: 'tablist' });
  const step = (on, key) => h('span', { class: 'step' + (on ? ' on' : ''), i18n: key });
  const drawRows = () => {
    chips.replaceChildren(...Object.keys(filters).filter(k => k === 'all' || k === 'no_reply' || k === 'going' || list.some(filters[k])).map(k =>
      h('button', { type: 'button', role: 'tab', 'aria-selected': String(k === f), class: 'fchip' + (k === f ? ' on' : ''),
        text: t('invites.f_' + k, { count: list.filter(filters[k]).length }), onclick: () => { f = k; drawRows(); } })));
    const shown = list.filter(filters[f]);
    // a guest (someone not on the app, invited by email from the host's contacts) has no page to link to and no app step;
    // only the contact's owner ever sees their address, so it isn't here
    rows.replaceChildren(...(shown.length ? shown.map(p => h('li', { class: 'inviteperson' + (p.guest ? ' guest' : '') },
      avatar(p.guest ? { name: p.name } : { avatar_path: p.avatar_path, first_name: p.name }),
      h('div', { class: 'who' }, p.guest ? h('span', {}, h('span', { text: p.name }), ' ', h('span', { class: 'pill small', i18n: 'ct.kind_not_on_app' }))
          : h('a', { href: '#/m/' + encodeURIComponent(p.handle || p.profile_id), text: p.name }),
        p.bounced ? h('div', { class: 'error', i18n: 'invites.bounced_check' })
          : h('div', { class: 'steps' }, step(p.emailed_at, 'invites.s_emailed'), step(p.open_count, 'invites.s_opened'), step(p.clicked_at, 'invites.s_clicked'),
              p.guest ? null : step(p.app_opened_at, 'invites.s_app'))),
      h('span', { class: 'pill' + (p.rsvp === 'going' ? ' on' : ''), text: p.rsvp ? t('rsvp.' + p.rsvp) : t('invites.no_reply') })))
      : [h('li', { class: 'hint', i18n: 'invites.none_here' })]));
  };
  drawRows();
  return h('div', { class: 'hostinvites' }, h('h2', { i18n: 'invites.host_heading' }),
    list.length ? [
      h('div', { class: 'stats' },
        tile(n('invited'), 'invites.t_invited'), tile(n('emailed'), 'invites.t_emailed'),
        tile((n('opened') ? '~' : '') + n('opened'), 'invites.t_opened', t('invites.t_opened_sub')),
        tile(n('clicked'), 'invites.t_clicked'), tile(n('opened_in_app'), 'invites.t_app'),
        tile(n('going'), 'invites.t_going', t('invites.t_going_sub', { maybe: n('maybe'), no: n('not_going') }))),
      h('p', { class: 'hint', i18n: 'invites.opens_rough' }),
      chips, rows] : h('p', { class: 'hint', i18n: 'invites.none_yet' }),
    h('h3', { class: 'label', i18n: 'invites.more' }),
    (lists || []).length ? h('div', { class: 'f' }, h('span', { i18n: 'lists.invite_a_list' }), pick) :
      h('p', { class: 'hint' }, t('lists.no_lists_yet') + ' ', h('a', { href: '#/contacts/lists', i18n: 'lists.make_one' })),
    box);
}

// Private tags you give a contact: only you see them; they work as filters on the Lists page.
async function contactTagsBlock(p, bare) {
  const { data } = await sb.from('contact_tags').select('tag').eq('contact', p.id);
  const tags = (data || []).map(x => x.tag);
  const wrap = h('div', { class: 'ctags' });
  const input = h('input', { type: 'text', maxlength: 40, placeholder: t('ctags.add_ph'), 'aria-label': t('ctags.add_ph') });
  const draw = () => wrap.replaceChildren(
    bare ? null : h('h2', { i18n: 'ctags.heading' }), bare ? null : h('p', { class: 'hint', i18n: 'ctags.hint' }),
    h('div', { class: 'pills' }, ...tags.map(x => h('span', { class: 'pill' }, x, ' ', h('button', { type: 'button', class: 'link', 'aria-label': t('ctags.remove', { tag: x }), text: '×',
      onclick: async () => { const { error } = await sb.rpc('contact_tag_set', { p_contacts: [p.id], p_tag: x, p_on: false });
        if (error) return fail(error); tags.splice(tags.indexOf(x), 1); draw(); } })))),
    h('form', { class: 'search', onsubmit: async e => { e.preventDefault(); const v = input.value.trim(); if (!v) return;
      const { error } = await sb.rpc('contact_tag_set', { p_contacts: [p.id], p_tag: v, p_on: true });
      if (error) return fail(error); track('contact_tag'); if (!tags.some(x => x.toLowerCase() === v.toLowerCase())) tags.push(v); input.value = ''; draw(); } },
      h('div', { class: 'f grow' }, input), h('button', { class: 'btn small ghost', i18n: bare ? 'ctags.add_short' : 'common.add' })));
  draw();
  return wrap;
}

// The sender sheet's holiday: pick a length (2 weeks, 1 month or 3 months, ticket 19) or a date.
// Returns { el, value() } where value() is a Date or null. Snoozing every email has its own pop-up (snoozeAllDialog).
function snoozePicker(onPick, lengths) {
  let chosen = null;
  const dateIn = h('input', { type: 'date', hidden: true, min: isoDay(new Date(Date.now() + 864e5)), 'aria-label': t('hear.pick_date'),
    onchange: () => { if (dateIn.value) { chosen = new Date(dateIn.value + 'T09:00:00'); onPick(chosen); } } });
  const btns = lengths.map(len => h('button', { type: 'button', class: 'segbtn', text: holidayLabel(len),
    onclick: e => { mark(e.target); dateIn.hidden = true; chosen = holidayEnd(len); onPick(chosen); } }));
  const other = h('button', { type: 'button', class: 'segbtn', i18n: 'hear.pick_date', onclick: e => { mark(e.target); dateIn.hidden = false; dateIn.focus(); } });
  const mark = b => [...btns, other].forEach(x => x.classList.toggle('on', x === b));
  return { el: h('div', { class: 'snoozepick' }, h('div', { class: 'seg segwrap' }, ...btns, other), dateIn), value: () => chosen };
}

const senderHow = s => s.how === 'follow' ? t('hear.how_follow') : s.how === 'contact' ? t('hear.how_contact')
  : s.how === 'event' ? t('hear.how_event') : s.how === 'team' ? t('hear.how_team') : s.how === 'person_follow' ? t('hear.how_person_follow') : '';
const senderKinds = s => s.news == null ? t(s.invites ? 'hear.sum_invites' : 'hear.sum_invites_off')
  : s.invites && s.news ? t('hear.sum_both') : s.invites ? t('hear.sum_invites_only') : s.news ? t('hear.sum_news_only') : t('hear.sum_nothing');
const senderPic = s => s.sender_kind === 'business' ? logoBox(s.picture, s.name) : avatar({ avatar_path: s.picture, first_name: s.name });
// News wire (W4): what a sender's promos do for you, in a few words
const promoSum = s => { const w = s.wire || {};
  if (w.muted) return t('hear.promos_off');
  if (s.sender_kind === 'business') return w.mode === 'filters' ? t('hear.promos_filters') : t('hear.promos_on');
  const only = w.only_from && (w.businesses || []).find(b => b.id === w.only_from);
  return only ? t('hear.promos_only', { name: only.name }) : t('hear.promos_on'); };

// Joins the email list (my_email_prefs) with the wire's (my_wire_following): one row per sender, with s.wire.
function mergeSenders(emailSenders, wf) {
  const key = (k, id) => k + ':' + id;
  const out = new Map(emailSenders.map(s => [key(s.sender_kind, s.sender_id), { ...s, wire: { mode: s.follows ? 'everything' : null, muted: false } }]));
  for (const b of (wf && wf.businesses) || []) {
    const s = out.get(key('business', b.id));
    if (s) s.wire = { mode: b.mode, muted: b.muted };
    else out.set(key('business', b.id), { sender_kind: 'business', sender_id: b.id, name: b.name, handle: b.handle, picture: b.picture,
      follows: b.follows, invites: true, news: null, how: b.follows ? 'follow' : null, wire: { mode: b.mode, muted: b.muted } });
  }
  for (const p of (wf && wf.people) || []) {
    const w = { follows: p.follows, only_from: p.only_from, muted: p.muted, businesses: p.businesses || [] };
    const s = out.get(key('person', p.id));
    if (s) { s.wire = w; if (!s.how && p.follows) s.how = 'person_follow'; }
    else out.set(key('person', p.id), { sender_kind: 'person', sender_id: p.id, name: p.name, handle: p.handle, picture: p.picture,
      invites: true, news: null, how: p.follows ? 'person_follow' : null, wire: w });
  }
  return [...out.values()].sort((a, b) => (a.name || '').localeCompare(b.name || '', locale()));
}
let wireFollowing = null;   // the last my_wire_following(), for the sheets' lists of people and businesses

// One sender: switches by kind, promos on the News wire, snooze, stop following. Nothing changes until Save
// (muting one of a person's businesses saves straight away, as it's its own sender).
async function openSenderSheet(s, done) {
  if (s.sender_kind === 'business' && s.follows && s.jobs === undefined) {
    const { data } = await sb.from('business_follows').select('jobs,creative').eq('business_id', s.sender_id).eq('profile_id', me.id).maybeSingle();
    s = { ...s, jobs: !!(data && data.jobs), creative: !!(data && data.creative) };
  }
  if (!s.wire) {
    const { data } = await sb.rpc('my_wire_following');
    wireFollowing = data || wireFollowing;
    s = mergeSenders([s], data).find(x => x.sender_kind === s.sender_kind && x.sender_id === s.sender_id) || s;
  }
  senderSheet(s, done);
}
function promoChoices(s) {
  const w = s.wire || {};
  const opts = s.sender_kind === 'business'
    ? [s.follows ? ['everything', t('hear.promos_everything')] : ['everything', t('hear.promos_on_label')], s.follows ? ['filters', t('hear.promos_through_filters')] : null, ['off', t('hear.promos_off_label')]]
    : [['everywhere', t('hear.promos_everywhere')], ...(w.follows ? (w.businesses || []).map(b => ['only:' + b.id, t('hear.promos_only_from', { name: b.name })]) : []), ['off', t('hear.promos_off_label')]];
  const now = w.muted ? 'off' : s.sender_kind === 'business' ? (w.mode === 'filters' ? 'filters' : 'everything') : w.only_from ? 'only:' + w.only_from : 'everywhere';
  const name = 'promos-' + s.sender_id;
  const el = h('div', { class: 'radios', role: 'radiogroup', 'aria-labelledby': 'promos-h' }, opts.filter(Boolean).map(([v, label]) =>
    h('label', { class: 'radiorow' }, h('input', { type: 'radio', name, value: v, checked: v === now }), h('span', { text: label }))));
  return { el, now, value: () => (el.querySelector('input:checked') || {}).value || now };
}
function senderSheet(s, done) {
  const close = () => { dlg.remove(); document.body.classList.remove('modal-open'); };
  const isBiz = s.sender_kind === 'business';
  const sw = (key, on) => switchParts(t(key), on);
  const [inv, invRow] = sw('hear.invites', s.invites);
  const [news, newsRow] = s.news == null ? [null, null] : sw('hear.news', s.news);
  // a business you follow also has job and creative switches (they go with the follow, not emails yet)
  const extra = isBiz && s.follows ? [sw('biz.opt_jobs', s.jobs), sw('biz.opt_creative', s.creative)] : [];
  const promos = promoChoices(s);
  const w = s.wire || {};
  // a business: the people you follow or muted who send from it. A person: the businesses they send from.
  const people = isBiz ? ((wireFollowing && wireFollowing.people) || []).filter(p => (p.businesses || []).some(b => b.id === s.sender_id)) : [];
  const bizList = h('ul', { class: 'plain senders' });
  const drawBiz = () => bizList.replaceChildren(...(w.businesses || []).map(b => {
    const fb = ((wireFollowing && wireFollowing.businesses) || []).find(x => x.id === b.id);
    return h('li', { class: 'senderrow static' }, logoBox(b.picture, b.name),
      h('span', { class: 'sendertext' }, h('strong', { text: b.name }), ' ', b.muted ? h('span', { class: 'pill', i18n: 'hear.muted' }) : null,
        h('span', { class: 'hint', text: b.follows ? t('hear.you_follow') + ' · ' + (fb && fb.mode === 'filters' ? t('hear.promos_filters') : t('hear.promos_on')) : b.muted ? t('hear.promos_off') : t('hear.promos_on') })),
      h('button', { type: 'button', class: 'btn small ghost', text: t(b.muted ? 'hear.unmute' : 'hear.mute'), 'aria-label': t(b.muted ? 'hear.unmute_name' : 'hear.mute_name', { name: b.name }), onclick: async e => {
        e.target.disabled = true;
        const { error } = await sb.rpc('wire_follow_set', { p_sender_kind: 'business', p_sender_id: b.id, p_setting: b.muted ? (fb && fb.mode) || 'everything' : 'off', p_business: null, p_source: 'sheet' });
        e.target.disabled = false;
        if (error) return fail(error);
        b.muted = !b.muted; if (fb) fb.muted = b.muted; track('wire_mute', b.muted ? 'on' : 'off'); flash(t('common.saved')); drawBiz();
      } }));
  }));
  drawBiz();
  const backOn = h('p', { class: 'hint', role: 'status' });
  let endSnooze = false;
  const pick = snoozePicker(d => { endSnooze = false; backOn.textContent = t(s.follows ? 'hear.back_on_follow' : 'hear.back_on', { date: dayOf(d) }); }, HOLIDAY_LENGTHS);
  const note = h('p', { class: 'error', role: 'alert' });
  const save = h('button', { type: 'button', class: 'btn', i18n: 'common.save', onclick: async () => {
    save.disabled = true;
    const calls = [];
    if (inv.checked !== !!s.invites) calls.push(sb.rpc('set_sender_email', { p_sender_kind: s.sender_kind, p_sender_id: s.sender_id, p_kind: 'invites', p_on: inv.checked }));
    if (news && news.checked !== !!s.news) calls.push(sb.rpc('set_sender_email', { p_sender_kind: s.sender_kind, p_sender_id: s.sender_id, p_kind: 'news', p_on: news.checked }));
    if (extra.length && (extra[0][0].checked !== !!s.jobs || extra[1][0].checked !== !!s.creative))
      calls.push(sb.from('business_follows').update({ jobs: extra[0][0].checked, creative: extra[1][0].checked }).eq('business_id', s.sender_id).eq('profile_id', me.id));
    const pv = promos.value();
    if (pv !== promos.now) {
      const only = pv.startsWith('only:') ? pv.slice(5) : null;
      calls.push(sb.rpc('wire_follow_set', { p_sender_kind: s.sender_kind, p_sender_id: s.sender_id, p_setting: only ? 'only' : pv, p_business: only, p_source: 'sheet' }));
      track('wire_promos_' + s.sender_kind, only ? 'only' : pv);
    }
    if (pick.value()) calls.push(sb.rpc('set_hear_from', { p_sender_kind: s.sender_kind, p_sender_id: s.sender_id, p_kind: 'all', p_state: 'snoozed', p_until: pick.value().toISOString() }));
    else if (endSnooze) calls.push(sb.rpc('set_hear_from', { p_sender_kind: s.sender_kind, p_sender_id: s.sender_id, p_kind: 'all', p_state: null }));
    const res = await Promise.all(calls);
    save.disabled = false;
    if (res.some(r => r.error)) { note.textContent = t('common.error'); return; }
    track('hear_from_sender'); flash(t('common.saved')); close(); done();
  } });
  const unfollow = isBiz && s.follows ? h('button', { type: 'button', class: 'link danger', i18n: 'hear.stop_following', onclick: async () => {
    if (!confirm(t('hear.stop_following_confirm', { name: s.name }))) return;
    const { error } = await sb.from('business_follows').delete().eq('business_id', s.sender_id).eq('profile_id', me.id);
    if (error) return fail(error);
    track('unfollow_business', s.handle); close(); done();
  } }) : null;
  const dlg = h('div', { class: 'modal', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': 'sheet-title', onclick: e => { if (e.target === dlg) close(); } },
    h('div', { class: 'modal-box sheet' },
      h('div', { class: 'sheethead' }, senderPic(s), h('div', {}, h('h2', { id: 'sheet-title', class: 'first', text: s.name }),
        h('p', { class: 'hint', text: [s.follows ? t('hear.you_follow') : senderHow(s), s.since ? t('hear.linked_since', { date: monthYear(s.since) }) : ''].filter(Boolean).join(' · ') })),
        h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('common.close'), onclick: close }, icon('x', 18))),
      // a holiday from them first (the per-sender snooze, ticket 19), then the switches that stop kinds of email
      h('h3', { class: 'label', text: t('bizlinks.holiday_title', { name: s.name }) }),
      s.snoozed_until ? h('p', { class: 'hint' }, t('bizlinks.on_holiday', { date: dayOf(s.snoozed_until) }) + ' ',
        h('button', { type: 'button', class: 'link', i18n: 'bizlinks.end_holiday', onclick: e => { endSnooze = true; e.target.disabled = true; backOn.textContent = t('bizlinks.holiday_ends'); } })) : null,
      pick.el, backOn,
      invRow, newsRow, extra.map(x => x[1]),
      h('h3', { class: 'label', id: 'promos-h', text: isBiz ? t('hear.promos') : t('hear.promos_from', { name: s.name }) }),
      h('p', { class: 'hint', i18n: 'hear.promos_in_issue' }),
      promos.el,
      h('p', { class: 'hint', i18n: 'hear.promos_off_hint' }),
      people.length ? [h('h3', { class: 'label', i18n: 'hear.people_here' }), h('ul', { class: 'plain senders' }, people.map(p => h('li', { class: 'senderrow static' },
        avatar({ avatar_path: p.picture, first_name: p.name }), h('span', { class: 'sendertext' }, h('strong', { text: p.name }), ' ',
          p.muted ? h('span', { class: 'pill', i18n: 'hear.muted' }) : p.follows ? h('span', { class: 'hint', i18n: 'hear.following' }) : null))))] : null,
      !isBiz && (w.businesses || []).length ? [h('h3', { class: 'label', i18n: 'hear.their_businesses' }), bizList,
        h('p', { class: 'hint', text: t('hear.separate', { name: s.name }) })] : null,
      note,
      h('div', { class: 'btns spread' }, unfollow, save)));
  document.body.append(dlg); document.body.classList.add('modal-open');
  inv.focus();
}
const monthYear = d => new Intl.DateTimeFormat(locale(), { month: 'short', year: 'numeric' }).format(new Date(d));

// News wire filters (W4): sender types, genres, territories. Each change saves at once.
function wireFiltersBlock(prefs) {
  const box = h('div', { class: 'wirefilters' });
  const cur = { types: [...(prefs.types || [])], genres: [...(prefs.genres || [])], territories: [...(prefs.territories || [])] };
  const saveList = async (group, list) => {
    const args = { p_issue_on: null, p_types: null, p_genres: null, p_territories: null, p_source: 'settings' };
    args['p_' + group] = list;
    const { error } = await sb.rpc('wire_prefs_set', args);
    if (error) return notKept(error);
    cur[group] = list; track('wire_filters', group); flash(t('common.saved')); return true;
  };
  const typeLabel = v => t('wirebiz.type_' + v);
  const groupEl = (group, choices, label) => {
    const el = h('div', { class: 'chips', role: 'group', 'aria-label': t('hear.f_' + group) });
    const note = notSavedNote(el);
    const change = async (box, list) => { note.clear(); const ok = await saveList(group, list); if (ok) draw(); else if (ok !== null) note.show(box); };
    const draw = () => {
      if (group === 'types') {
        el.replaceChildren(...choices.map(v => h('button', { type: 'button', class: 'chip' + (cur.types.includes(v) ? ' on' : ''), 'aria-pressed': String(cur.types.includes(v)), text: label(v),
          onclick: e => change(e.currentTarget, cur.types.includes(v) ? cur.types.filter(x => x !== v) : [...cur.types, v]) })));
        return;
      }
      const left = choices.filter(v => !cur[group].includes(v));
      const add = h('select', { class: 'chip add', 'aria-label': t('hear.f_add', { group: t('hear.f_' + group) }), onchange: async () => {
        const v = add.value; if (!v) return;
        await change(add, [...cur[group], v]); add.value = ''; } },
        h('option', { value: '', text: t('hear.f_add_short') }), left.map(v => h('option', { value: v, text: label(v) })));
      el.replaceChildren(...cur[group].map(v => h('span', { class: 'chip on' }, label(v),
        h('button', { type: 'button', class: 'x', 'aria-label': t('ctags.remove', { tag: label(v) }), text: '×',
          onclick: e => change(e.currentTarget, cur[group].filter(x => x !== v)) }))), left.length ? add : null);
    };
    draw();
    return [h('p', { class: 'flabel', i18n: 'hear.f_' + group }), el];
  };
  const ch = prefs.choices || {};
  box.replaceChildren(
    h('h3', { class: 'label', i18n: 'hear.filters' }),
    h('p', { class: 'hint', i18n: 'hear.filters_hint' }),
    groupEl('types', ch.types || [], typeLabel),
    groupEl('genres', ch.genres || [], v => v),
    groupEl('territories', ch.territories || [], v => v));
  return box;
}

// A pop-up over Settings (new-look 05): an appDialog with a close button in its corner; on a phone it sits along the
// bottom. `buttons` is handed shut(), which closes it unless a save is running. `after` goes under its buttons.
function settingsDialog({ cls, body, buttons, opened, after, xSize = 14, ...rest }) {
  let isBusy = () => false;
  const shut = e => { if (!isBusy()) e.currentTarget.closest('dialog').close(); };
  return appDialog({ ...rest, cls: 'setdlg ' + cls, buttons: buttons && buttons(shut),
    body: [h('button', { type: 'button', class: 'iconbtn dlgx', 'aria-label': t('common.close'), onclick: shut }, icon('x', xSize)), body],
    opened: o => { isBusy = o.busy; if (after) o.ok.closest('form').append(after); if (opened) opened(o); } });
}
// What a pop-up says when its save fails: it stays open. An account deleted on another device signs out, as fail() does.
const dialogError = error => { if (isGone(error)) fail(error); else console.error(error); return 'common.error'; };

// Snooze everything: a length or a date, and nothing is saved until Snooze. Answers true once it's saved.
const SNOOZE_LENGTHS = [['weeks', 1], ['weeks', 2], ['months', 1]];
function snoozeAllDialog() {
  let len = SNOOZE_LENGTHS[1];
  const until = h('input', { type: 'date', min: isoDay(new Date(Date.now() + 864e5)), oninput: () => mark() });
  const btns = SNOOZE_LENGTHS.map(l => h('button', { type: 'button', class: 'segbtn', text: holidayLabel(l), onclick: () => { len = l; until.value = ''; mark(); } }));
  const mark = () => btns.forEach((b, i) => { const on = !until.value && SNOOZE_LENGTHS[i] === len; b.classList.toggle('on', on); b.setAttribute('aria-pressed', String(on)); });
  mark();
  return settingsDialog({ title: t('hear.snooze_all'), cls: 'snoozealldlg', ok: t('hear.snooze_ok'),
    body: [h('p', { i18n: 'hear.snooze_body' }), h('div', { class: 'seg', role: 'group', 'aria-label': t('hear.snooze_all') }, btns), field('hear.or_until', until)],
    after: h('p', { class: 'hint', i18n: 'hear.snooze_note' }),
    opened: () => btns[1].focus(),
    submit: async () => {
      if (!until.reportValidity()) return false;   // a date that's past, or only half typed
      const dt = until.value ? new Date(until.value + 'T09:00:00') : holidayEnd(len);
      const { error } = await sb.rpc('set_email_snooze', { p_until: dt.toISOString() });
      if (error) return dialogError(error);
      track('email_snooze'); return true;
    } });
}

// Settings, Emails: the kinds, snooze everything and all emails; under them, until the News wire and Businesses have
// pages of their own for these, the News wire filters and each sender (which opens the sender sheet).
async function hearFromBlock(email) {
  const box = h('div', { class: 'hearfrom' });
  const draw = async () => {
    const [{ data: d, error }, { data: wf }, { data: wp }] = await Promise.all([sb.rpc('my_email_prefs'), sb.rpc('my_wire_following'), sb.rpc('wire_prefs_get')]);
    if (error || !d) { box.replaceChildren(h('p', { class: 'hint', i18n: 'common.error' })); return; }
    wireFollowing = wf || null;
    const kindRow = (key, scope, on, sub) => switchRow(t(key), on, async v => {
      const { error } = await sb.rpc('set_email_kind', { p_scope: scope, p_on: v });
      if (error) return notKept(error); track('email_kind_' + scope, v ? 'on' : 'off'); return true; }, sub);
    // snooze everything
    const snoozed = d.snoozed_until && new Date(d.snoozed_until) > new Date();
    const snoozeRow = h('div', { class: 'switchrow static' }, h('span', { class: 'swlabel' }, t('hear.snooze_all'),
        snoozed ? h('span', { class: 'hint', text: t('hear.snoozed_till', { date: dayOf(d.snoozed_until) }) }) : null),
      snoozed ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'hear.end_snooze', onclick: async () => {
          const { error } = await sb.rpc('set_email_snooze', { p_until: null }); if (error) return fail(error); flash(t('common.saved')); draw(); } })
        : h('button', { type: 'button', class: 'btn small ghost', i18n: 'hear.snooze_button', onclick: async () => {
          if (!await snoozeAllDialog()) return;
          flash(t('common.saved')); await draw(); const end = box.querySelector('.switchrow.static .btn'); if (end) end.focus(); } }));
    // senders: the email list and the wire's, together
    const senders = mergeSenders(d.senders || [], wf);
    const list = h('ul', { class: 'plain senders' });
    const drawList = f => list.replaceChildren(...senders.filter(s => !f || (s.name || '').toLowerCase().includes(f.toLowerCase())).map(s => {
      const snz = s.snoozed_until ? t('bizlinks.on_holiday', { date: dayOf(s.snoozed_until) }) : null;
      const allOff = !s.invites && (s.news == null || !s.news);
      return h('li', {}, h('button', { type: 'button', class: 'senderrow', onclick: () => openSenderSheet(s, draw) },
        senderPic(s),
        h('span', { class: 'sendertext' }, h('strong', { text: s.name }), ' ',
          snz ? h('span', { class: 'pill', text: snz }) : allOff || (s.wire && s.wire.muted) ? h('span', { class: 'pill', i18n: 'hear.muted' }) : null,
          h('span', { class: 'hint', text: [senderKinds(s), promoSum(s), senderHow(s)].filter(Boolean).join(' · ') })),
        h('span', { class: 'chev', 'aria-hidden': 'true', text: '›' })));
    }));
    drawList('');
    box.replaceChildren(...[
      email ? h('p', { class: 'hint', text: t('hear.sent_to', { email }) }) : null,
      kindRow('hear.invites', 'invites', d.invites, t('hear.invites_from')),
      kindRow('hear.news', 'news', d.news),   // no line under it until an announcement email is sent (new-look 87)
      // event reminders (ticket 35): on unless turned off (an older answer without the key counts as on)
      kindRow('hear.reminders', 'reminders', d.reminders !== false),
      snoozeRow,
      kindRow('hear.all_emails', 'all', d.all, t('hear.all_emails_hint')),   // the drawn line's other half is true once new-look 118 part 3 is live
      wp ? wireFiltersBlock(wp) : null,
      h('h3', { class: 'label', i18n: 'hear.by_sender' }),
      senders.length > 6 ? searchField(t('hear.find_sender'), v => drawList(v)) : null,
      senders.length ? list : h('p', { class: 'hint', i18n: 'hear.no_senders' })].filter(Boolean));
  };
  await draw();
  return box;
}

// Settings: businesses that have you as a contact (ticket 18), and how. Never a list's name. Each row can take a
// holiday from the business or stop its emails (the holiday offered first, ticket 19), end either, "Remove me" where
// someone else added you, or let it add you again after you took yourself out. The switch governs new additions.
const HOLIDAY_LENGTHS = [['weeks', 2], ['months', 1], ['months', 3]];
const holidayEnd = ([unit, n]) => { const d = new Date(); if (unit === 'weeks') d.setDate(d.getDate() + 7 * n); else d.setMonth(d.getMonth() + n); return d; };
const holidayLabel = ([unit, n]) => t(unit === 'weeks' ? 'bizlinks.weeks' : n === 1 ? 'hear.months_one' : 'hear.months', { count: n });
function bizLinkLines(b) {
  return (b.links || []).map(l => l.type === 'follower' ? t('bizlinks.follower')
    : l.type === 'guest' ? t('bizlinks.guest', { count: l.events || 0 })
    : l.type === 'added' ? (l.by_name ? t('bizlinks.added_by', { name: l.by_name, date: dayOf(l.at) }) : t('bizlinks.added_by_left'))
    : null).filter(Boolean);
}
// Holiday first, then a full stop: lengths to pick (2 weeks picked), Start holiday; below, Stop emails
// Stop (or start again) every email from a business: its invites and its announcements, the two kinds
// set_sender_email knows (for a follower they're the follow's switches; otherwise a mute on each kind). Returns an error.
async function bizEmails(id, on) {
  for (const kind of ['invites', 'news']) {
    const { error } = await sb.rpc('set_sender_email', { p_sender_kind: 'business', p_sender_id: id, p_kind: kind, p_on: on });
    if (error) return error;
  }
  return null;
}
// `instead` (a stopped business, ticket 19): only the lengths; Start holiday switches its emails back on, then sets the
// holiday, so a stop can become a break. If only the first step worked, the dialog says so and Start holiday tries the
// holiday again; the row is drawn again from the database whenever the dialog closes.
async function holidayOrStop(b, redraw, instead) {
  const name = 'hol-' + b.business_id;
  const radios = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': t('bizlinks.how_long') }, HOLIDAY_LENGTHS.map((len, i) =>
    h('label', { class: 'radiorow' }, h('input', { type: 'radio', name, value: String(i), checked: i === 0 }), h('span', { text: holidayLabel(len) }))));
  let stopped = false;
  const stopNote = h('p', { class: 'hint warn', role: 'alert', hidden: true });
  const stop = h('button', { type: 'button', class: 'btn small ghost danger stopemails', text: t('bizlinks.stop', { name: b.name }), onclick: async e => {
    const dlg = e.target.closest('dialog');
    stop.disabled = true; stopNote.hidden = true;
    const error = await bizEmails(b.business_id, false);
    stop.disabled = false;
    if (error) { console.error(error); stopNote.textContent = t('common.error'); stopNote.hidden = false; return; }
    stopped = true; track('business_stop'); dlg.close();
  } });
  let backOn = false;   // instead: their emails are switched back on already
  const ok = await appDialog({ title: t('bizlinks.holiday_title', { name: b.name }), cls: 'holidaydlg' + (instead ? ' holidayinstead' : ''), ok: t('bizlinks.holiday_start'),
    body: h('div', {}, h('p', { class: 'hint', i18n: instead ? 'bizlinks.instead_body' : 'bizlinks.holiday_body' }), radios,
      instead ? null : [h('hr', { class: 'rule' }), h('p', { class: 'hint', i18n: 'bizlinks.stop_body' }), h('div', { class: 'btns' }, stop), stopNote]),
    submit: async () => {
      const i = Number((radios.querySelector('input:checked') || {}).value || 0);
      if (instead && !backOn) {
        const err = await bizEmails(b.business_id, true);
        if (err) { console.error(err); return 'common.error'; }
        backOn = true; track('business_hear_again', 'holiday');
      }
      const { error } = await sb.rpc('set_hear_from', { p_sender_kind: 'business', p_sender_id: b.business_id, p_kind: 'all', p_state: 'snoozed', p_until: holidayEnd(HOLIDAY_LENGTHS[i]).toISOString() });
      if (error) { console.error(error); return instead ? 'bizlinks.instead_half' : 'common.error'; }
      track('holiday_set', HOLIDAY_LENGTHS[i].join('_'));
      return true;
    } });
  if (ok || stopped) flash(t('common.saved'));
  if (ok || stopped || backOn) await redraw(b.business_id, ok ? 'endholiday' : stopped ? 'hearagain' : 'holidaybtn');
}
function bizLinkRow(b, draw) {
  const id = b.business_id;
  const act = (cls, label, run) => h('button', { type: 'button', class: 'btn small ghost ' + cls, text: label, onclick: async e => {
    const btn = e.currentTarget; btn.disabled = true;
    const ok = await run();
    if (btn.isConnected) btn.disabled = false;
    if (ok) flash(t('common.saved'));
  } });
  const onHoliday = !b.stopped && b.holiday_until && new Date(b.holiday_until) > new Date();
  const status = [b.left ? h('span', { class: 'pill', i18n: 'bizlinks.left' }) : null,
    b.stopped ? h('span', { class: 'pill', i18n: 'bizlinks.stopped' }) : onHoliday ? h('span', { class: 'pill', text: t('bizlinks.on_holiday', { date: dayOf(b.holiday_until) }) }) : null];
  const acts = [];
  if (b.stopped) acts.push(act('hearagain', t('bizlinks.hear_again'), async () => {
    const error = await bizEmails(id, true);
    if (error) { fail(error); return false; } track('business_hear_again'); await draw(id, 'holidaybtn'); return true; }),
    // a break instead of the stop: back on, then a holiday (what the stop page's "Only wanted a break?" points to)
    h('button', { type: 'button', class: 'btn small ghost holidayinsteadbtn', i18n: 'bizlinks.holiday_instead', onclick: () => holidayOrStop(b, draw, true) }));
  else if (onHoliday) acts.push(act('endholiday', t('bizlinks.end_holiday'), async () => {
    // a holiday is a snooze on everything from them (the sender sheet's) or on their invites: end both
    const res = await Promise.all(['all', 'invites'].map(k => sb.rpc('set_hear_from', { p_sender_kind: 'business', p_sender_id: id, p_kind: k, p_state: null })));
    const bad = res.find(r => r.error); if (bad) { fail(bad.error); return false; }
    track('holiday_end'); await draw(id, 'holidaybtn'); return true; }));
  // took yourself out: its invites already skip you, so no holiday or stop to offer
  else if (!b.left) acts.push(h('button', { type: 'button', class: 'btn small ghost holidaybtn', i18n: 'bizlinks.holiday_or_stop', onclick: () => holidayOrStop(b, draw) }));
  if (b.can_remove) acts.push(h('button', { type: 'button', class: 'btn small ghost danger removeme', i18n: 'bizlinks.remove_me', onclick: async () => {
    const ok = await appDialog({ title: t('bizlinks.remove_title', { name: b.name }), body: h('p', { i18n: 'bizlinks.remove_body' }),
      ok: t('bizlinks.remove_me'), danger: true, cls: 'removemedlg',
      submit: async () => {
        const { error } = await sb.rpc('leave_business_lists', { p_business: id });
        if (error) { console.error(error); return 'common.error'; }
        return true;
      } });
    if (!ok) return;
    track('business_remove_me'); flash(t('common.saved'));
    await draw(id, 'letback');
  } }));
  if (b.left) acts.push(act('letback', t('settings.let_back'), async () => {
    const { error } = await sb.rpc('allow_business_lists', { p_business: id });
    if (error) { fail(error); return false; } track('business_let_back'); await draw(id, 'holidaybtn'); return true; }));
  const lines = bizLinkLines(b);
  return h('li', { class: 'senderrow static bizlink', 'data-biz': id }, logoBox(b.logo_path, b.name),
    h('span', { class: 'sendertext' }, b.handle ? h('a', { href: '#/b/' + b.handle }, h('strong', { text: b.name })) : h('strong', { text: b.name }), ' ', status,
      lines.length ? h('span', { class: 'hint howlinked', text: lines.join(' · ') }) : null,
      h('span', { class: 'bl-acts' }, acts)));
}
// A database from before batch 3 has no my_business_links: the same rows from what it does have (the businesses
// with you in a list, as batch 2's Take me out listed them, and the ones you took yourself out of). Its snooze and
// email switches already exist, so holiday and stop work there too; it just can't say which are on.
async function oldBusinessLinks() {
  const [g, o] = await Promise.all([sb.rpc('businesses_listing_me'), sb.from('list_optouts').select('business_id').eq('profile_id', me.id)]);
  if (g.error || o.error) return { error: g.error || o.error };
  const outIds = (o.data || []).map(x => x.business_id);
  const { data: outBiz, error } = outIds.length ? await sb.from('businesses').select('id,name,handle').in('id', outIds) : { data: [] };
  if (error) return { error };
  const row = (b, left) => ({ business_id: b.id, name: b.name, handle: b.handle, logo_path: null, links: b.follows ? [{ type: 'follower' }] : [],
    can_remove: !left, left, stopped: false, holiday_until: null });
  return { data: [...(g.data || []).map(b => row(b, false)), ...(outBiz || []).map(b => row(b, true))].sort((a, b) => (a.name || '').localeCompare(b.name || '', locale())) };
}
async function listSettingsBlock() {
  const { data: on } = await sb.rpc('business_lists_setting');   // true unless you turned it off
  const list = h('div', { class: 'bizlinks' });
  // draws the list; afterwards focus goes to the named control on that business's row, if it's there
  const draw = async (focusBiz, focusCls) => {
    let { data, error } = await sb.rpc('my_business_links');
    if (noSuchFn(error)) ({ data, error } = await oldBusinessLinks());
    if (error || !Array.isArray(data)) { list.replaceChildren(h('p', { class: 'hint', i18n: 'common.error' })); return; }
    list.replaceChildren(data.length ? h('ul', { class: 'plain senders' }, data.map(b => bizLinkRow(b, draw))) : h('p', { class: 'hint', i18n: 'bizlinks.none' }));
    const el = focusBiz && list.querySelector(`li[data-biz="${focusBiz}"] .${focusCls}`);
    if (el) el.focus();
  };
  await draw();
  const box = h('input', { type: 'checkbox', checked: on !== false }), row = h('label', { class: 'ch' }, box, h('span', { i18n: 'settings.business_lists' }));
  const changed = savesItself(row, [box], () => { box.checked = !box.checked; });
  box.onchange = () => changed(box, async () => {
    const { error } = await sb.rpc('business_lists_set', { p_on: box.checked });
    if (error) return notKept(error);
    track('setting_business_lists_' + (box.checked ? 'on' : 'off')); return true;
  });
  return h('div', { class: 'listsettings' },
    h('p', { class: 'hint', i18n: 'bizlinks.intro' }),
    row,
    h('p', { class: 'hint', i18n: 'settings.business_lists_hint' }),
    list);
}

// ---------- search ----------
// One search for everything (new-look 111, `Searchres`): the box, a chip for each kind with its number, one filter sheet for
// all of them, and what was found under a heading for each kind, or under one with Show more once a kind is picked. The address
// holds the words, the kind and the filters, so Back and a shared link still work. An old filter this page no longer has is dropped.
const SEARCH_KINDS = ['people', 'notes', 'businesses', 'events', 'wires', 'boards', 'help'];   // in the drawn order
const SEARCH_PICKS = { when: ['month', 'past'], linked: ['contact', 'offline'] }, SEARCH_SORTS = ['latest', 'name'];   // and any city
const SEARCH_PAUSE = 900;   // a whole email address is looked up once nobody has typed for this long, on top of the box's own 250
const SEARCH_FIRST = 5, SEARCH_MORE = 20;   // one kind picked: the rows drawn first, and each Show more
const searchFold = s => [...String(s || '')].map(c => c.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase());   // no accents, capitals or full-width letters, as the database compares

function searchView(raw, kindArg, fArg) {
  const nav = here(), { page } = nav, uid = session.user.id, mine = sameMember();
  const dec = v => { try { return decodeURIComponent(v || ''); } catch (e) { return v || ''; } };
  const st = { q: dec(raw).trim(), kind: SEARCH_KINDS.includes(kindArg) ? kindArg : 'all', f: {}, sort: '' };
  let old = null; try { old = JSON.parse(dec(fArg) || 'null'); } catch (e) {}
  const was = (old && old.f) || {};
  if (typeof was.city === 'string' && was.city.trim()) st.f.city = was.city;
  for (const k of Object.keys(SEARCH_PICKS)) if (SEARCH_PICKS[k].includes(was[k])) st.f[k] = was[k];
  if (old && SEARCH_SORTS.includes(old.s)) st.sort = old.s;
  const picked = () => [...Object.keys(st.f), ...(st.sort ? ['sort'] : [])];
  const sync = () => nav.address('#/search/' + encodeURIComponent(st.q) + (st.kind !== 'all' || picked().length
    ? '/' + st.kind + (picked().length ? '/' + encodeURIComponent(JSON.stringify({ f: st.f, s: st.sort || undefined })) : '') : ''));

  // ---- marking the words that matched ----
  const words = () => st.q.split(/\s+/).filter(Boolean).map(w => searchFold(w).join(''));
  const holds = (text, ws) => { const s = searchFold(text).join(''); return ws.some(w => s.includes(w)); };
  const mark = text => {
    const chars = [...String(text || '')], folded = searchFold(text), base = folded.join('');
    const at = []; let pos = 0; for (const f of folded) { at.push(pos); pos += f.length; } at.push(pos);
    const hit = new Array(chars.length).fill(false);
    for (const w of words()) for (let i = base.indexOf(w); w && i >= 0; i = base.indexOf(w, i + 1))
      chars.forEach((c, k) => { if (at[k] < i + w.length && at[k + 1] > i) hit[k] = true; });
    const out = []; let run = '', on = false;
    chars.forEach((c, k) => { if (hit[k] !== on) { if (run) out.push(on ? h('mark', { text: run }) : run); run = ''; on = hit[k]; } run += c; });
    if (run) out.push(on ? h('mark', { text: run }) : run);
    return out;
  };
  const snippet = body => {
    const plain = [...plainNote(body).replace(/^\s*(?:[-•*]|\d+\.)\s+/gm, '').replace(/\s*\n+\s*/g, ' ').trim()];   // no list marks in a snippet
    const at = Math.min(...words().map(w => plain.findIndex((c, i) => searchFold(plain.slice(i, i + w.length).join('')).join('').startsWith(w))).filter(i => i >= 0));
    const from = at > 60 && at < Infinity ? at - 60 : 0;
    return (from ? '…' : '') + plain.slice(from, from + 200).join('') + (plain.length > from + 200 ? '…' : '');
  };
  // The line under a name: the first of these that holds a word the name doesn't, so it shows why the row is here
  const lineFor = (title, lines) => {
    const name = searchFold(title).join(''), left = words().filter(w => !name.includes(w)), all = lines.filter(Boolean);
    return all.find(l => left.length && holds(l, left)) || all[0] || '';
  };

  // ---- one row for each kind of thing ----
  let rowId = 0;
  const text = (title, line, pills) => h('span', { class: 'hittext' }, pills && pills.length ? h('span', { class: 'pills' }, pills) : null,
    h('strong', {}, title), line && line.length ? h('span', { class: 'hint' }, line) : null);
  const withOpen = (pic, words_, href) => {
    const id = 'hit' + (++rowId); words_.querySelector('strong').id = id;
    return h('div', { class: 'hitrow' }, pic, words_, href ? h('a', { class: 'btn small ghost', href, 'aria-describedby': id, i18n: 'common.open' }) : null);
  };
  const link = (href, ...kids) => h('a', { class: 'hitrow', href }, kids);
  const order = ['member', 'offline', 'business', 'event', 'log'];
  // an event link with no name is one you can no longer see (hidden events 08): never linked to
  const noteHref = c => { const l = (c.links || []).filter(x => x.kind !== 'event' || x.name).sort((a, b) => order.indexOf(a.kind) - order.indexOf(b.kind))[0]; return l ? refHref(KIND_CODE[l.kind], l.id) : null; };
  const eventRow = e => {
    const log = e.kind === 'log', tz = log ? 'UTC' : e.timezone;   // something you logged yourself has a day and no time
    const say = z => ({ ...dayParts(e.at, z), time: log ? null : shortTime(e.at, z) });
    let d; try { d = say(tz); } catch (x) { d = say(); }
    const at = new Date(e.at), far = at.getFullYear() !== new Date().getFullYear() && (at < new Date() || at - new Date() > 330 * 864e5);
    const when = [far ? at.getFullYear() : null, d.weekday, d.time].filter(Boolean).join(' · '), title = titleOf(e);
    const place = lineFor(title, [e.venue || e.city, [e.venue, e.city].filter(Boolean).join(' · '), e.sub]);
    return link((log ? '#/log/' : '#/event/') + e.id,
      h('span', { class: 'pubdate' }, h('span', { class: 'mon', text: d.month }), h('span', { class: 'day', text: d.day })),
      text(mark(title), [when, place ? [' · ', mark(place)] : null],
        [log ? h('span', { class: 'pill', i18n: 'search.only_you' }) : null, e.hosting ? h('span', { class: 'pill', i18n: 'events.hosting' }) : e.rsvp ? h('span', { class: 'pill', i18n: 'rsvp.' + e.rsvp }) : null].filter(Boolean)));
  };
  const row = {
    people: p => { if (p.byEmail) return link(memberHref(p), avatar(p), text(p.title, '@' + p.handle));   // never which address it was
      const work = [p.roles, p.company].filter(Boolean).join(' · ');
      return withOpen(avatar(p), text(mark(p.title), mark(lineFor(p.title, [work, [work, p.city].filter(Boolean).join(' · '), p.sub, p.met && t('search.met_at', { place: p.met }), p.handle && '@' + p.handle])),
        p.blocked ? [blockedPill()] : null), p.kind === 'member' ? memberHref(p) : '#/person/' + p.id); },
    notes: c => { const names = (c.links || []).map(l => l.name).filter(Boolean).join(', '), said = snippet(c.body);
      return withOpen(null, text([mark(names), names ? ' · ' : null, dayMonth(c.happened_on + 'T12:00:00')], said ? withNode('search.quote', 'text', mark(said)) : null), noteHref(c)); },
    businesses: b => withOpen(navLogo(b, 'sm'), text(mark(b.name), mark(b.city)), '#/b/' + b.handle),
    events: eventRow,
    wires: w => link('#/wire/p/' + w.id + '/search', text(mark(w.title), [w.sender ? [mark(w.sender), ' · '] : null, dayMonth(w.published_at)])),
    boards: p => link('#/post/' + p.id, text(mark(p.title), [p.board ? [mark(p.board), ' · '] : null, t('boards.n_replies', { count: p.replies || 0 })])),
    help: a => link('#/help/' + a.slug, text(mark(a.title)))
  };

  // ---- what is known: the last answer for these words, the rows of a picked kind, and the person a whole @handle names ----
  let seq = 0, phase = 'loading', ans = null, items = [], more = '', hand = null, sheetOpen = false;
  const asked = () => { const q = st.q.normalize('NFKC'); return isHandle(q) ? q : null; };   // the words are one @handle, and nothing else
  const address = () => { const q = st.q.normalize('NFKC').toLowerCase(); return isAddress(q) ? q : null; };   // or one whole email address
  const tried = new Map();   // what each address came to: none is asked about twice while the page is open, unless it failed
  // Not already among the rows. Someone you can't see in full has no city here, and nothing says how you're linked.
  const named = () => {
    const p = hand && hand.row, rows = !p ? [] : st.kind === 'people' ? items : ((ans && ans.results) || {}).people || [];
    return p && !rows.some(x => x.id === p.id) && !st.f.linked && (!st.f.city || searchFold(p.city).join('') === searchFold(st.f.city).join('')) ? p : null;
  };
  // Before new-look 111 part 1's database there was no `found`: only a picked kind could be filtered, and its number was `total`
  const alone = k => ((ans && ans.counts) || {})[k] || 0;
  const found = k => (!ans ? 0 : ans.found ? ans.found[k] || 0 : k === st.kind ? ans.total || 0 : alone(k)) + (k === 'people' && named() ? 1 : 0);
  const foundAll = () => SEARCH_KINDS.reduce((n, k) => n + found(k), 0);
  const numberOf = (k, n) => t(k === 'all' ? 'search.count' : 'search.count_' + k, { count: n });

  // ---- the page ----
  const sf = searchField(t('search.placeholder'), v => typed(v), st.q);
  sf.input.placeholder = t('search.heading');
  const chips = h('div', { class: 'chiprow searchkinds', role: 'group', 'aria-label': t('search.kinds') });
  const count = h('span', { class: 'hint' });
  const said = h('p', { class: 'sr-only', role: 'status' });   // the outcome, read out: always on the page, or a screen reader misses the first
  const filterBtn = h('button', { type: 'button', class: 'btn small ghost withicon', 'aria-expanded': 'false', onclick: () => { sheetOpen = !sheetOpen; draw(); } }, icon('filter', 14), h('span'));
  const line = h('div', { class: 'searchline' }, count, filterBtn);
  const picks = h('div', { class: 'chiprow picks' });
  const results = h('div', { class: 'results', tabindex: '-1' });
  const pick = (k, v) => { if (k === 'sort') st.sort = v; else if (v) st.f[k] = v; else delete st.f[k]; sync(); run(); };
  const option = (v, label) => h('option', { value: v, text: label });
  const choice = (k, opts) => h('select', { name: k, onchange: e => pick(k, e.target.value) }, opts.map(([v, label]) => option(v, label)));
  const pickName = (k, v) => k === 'city' ? v : t(k === 'sort' ? 'search.sort_' + v : k === 'linked' ? 'search.linked_' + v : 'search.f_when_' + v);
  const fields = { sort: choice('sort', [['', t('search.sort_best')], ...SEARCH_SORTS.map(v => [v, pickName('sort', v)])]), city: choice('city', []),
    when: choice('when', [['', t('search.any_when')], ...SEARCH_PICKS.when.map(v => [v, pickName('when', v)])]),
    linked: choice('linked', [['', t('search.any_linked')], ...SEARCH_PICKS.linked.map(v => [v, pickName('linked', v)])]) };
  const clearPicks = () => { st.f = {}; st.sort = ''; sync(); run(); };
  const sheet = h('div', { class: 'editp filtersheet', role: 'group', 'aria-label': t('search.filter'), hidden: true },
    h('div', { class: 'pair' }, field('search.sort', fields.sort), field('search.f_city', fields.city), field('search.f_when', fields.when), field('search.f_linked', fields.linked)),
    h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn ghost', i18n: 'common.clear', onclick: clearPicks }),
      h('button', { type: 'button', class: 'btn', i18n: 'common.done', onclick: () => { sheetOpen = false; draw(); filterBtn.focus(); } })));
  let cities = null;
  const drawCities = () => {
    const from = (ans && (ans.cities || (ans.facets || {}).cities)) || [], same = c => c.toLowerCase() === (st.f.city || '').toLowerCase();
    const list = [...from, ...(st.f.city && !from.some(same) ? [st.f.city] : [])];
    if (JSON.stringify(list) !== cities) { cities = JSON.stringify(list); fields.city.replaceChildren(option('', t('search.any_city')), ...list.map(c => option(c, c))); }
    fields.city.value = st.f.city ? list.find(same) : '';
  };

  const button = (key, onclick, cls = 'btn small ghost') => h('button', { type: 'button', class: cls, i18n: key, onclick });
  const seeAll = (k, n) => h('button', { type: 'button', class: 'btn small ghost', text: t('search.see_all', { what: numberOf(k, n) }), onclick: () => {
    st.kind = k; sync(); run(); const chip = chips.querySelector(`[data-kind="${k}"]`); if (chip) chip.focus({ preventScroll: true }); window.scrollTo(0, 0); } });
  const head = (k, side) => h('div', { class: 'sechead' }, h('h2', { i18n: k === 'notes' ? 'search.h_notes' : 'search.k_' + k }), side);
  const nothing = () => {
    // the same page whatever the reason: nobody has the address, or someone who doesn't come up for it
    if (hand && hand.state === 'nobody') return h('div', { class: 'searchnone' }, h('p', { text: t('search.nobody', { q: st.q }) }), h('p', { class: 'why', i18n: 'search.nobody_body' }));
    const typedWords = words(), near = ((ans && ans.near) || []).filter(w => !typedWords.includes(searchFold(w).join('')));
    return h('div', { class: 'searchnone' }, h('p', { text: t('search.none', { q: st.q }) }),
      near.length ? [h('p', { class: 'mean', i18n: 'search.mean' }), h('div', { class: 'chiprow' }, near.map(w => h('button', { type: 'button', class: 'fchip', text: w, onclick: () => searchFor(w) })))] : null,
      h('div', { class: 'byhandle' }, h('strong', { i18n: 'search.person' }), h('p', { class: 'hint', i18n: 'search.person_hint' })));
  };
  const start = () => {
    const last = mine() ? lastSearches(uid) : [];
    return [h('p', { class: 'hint searchnote', i18n: 'search.finds' }), last.length ? [
      h('div', { class: 'sechead' }, h('h2', { i18n: 'search.last' }), button('common.clear', () => { if (mine()) dropSearches(); draw(); sf.input.focus(); })),
      h('ul', { class: 'plain' }, last.map(q => h('li', { class: 'lastrow' },
        h('a', { href: '#/search/' + encodeURIComponent(q), text: q, onclick: e => { if (e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); searchFor(q); } }),
        h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('search.take_off', { name: q }), onclick: () => { if (mine()) dropSearch(uid, q); draw(); sf.input.focus(); } }, icon('x', 12)))))] : null];
  };
  const failure = again => h('div', { class: 'searchbox', role: 'alert' }, h('strong', { i18n: 'search.failed' }), h('p', { i18n: 'search.failed_body' }), button('common.try_again', again, 'btn small'));
  // Nothing under this kind, or with these filters, though the words found something
  const lost = () => picked().length > 0 && (!foundAll() || alone(st.kind) > 0);
  const empty = () => {
    const n = foundAll();
    return h('div', { class: 'searchempty' }, lost() ? [h('p', { i18n: 'search.none_filtered' }), button('common.clear', () => { clearPicks(); sf.input.focus({ preventScroll: true }); })]
      : st.q ? seeAll('all', n) : h('p', { i18n: 'notes.none' }));
  };

  // What was pressed among the results can go as they change (Try again, Show more): the keyboard stays with them, not at the top
  function draw() {
    if (!nav.live()) return;
    const within = results.contains(document.activeElement);
    drawAll();
    if (within && !results.contains(document.activeElement)) results.focus({ preventScroll: true });
  }
  function drawAll() {
    const atStart = !st.q && st.kind === 'all', any = SEARCH_KINDS.some(k => alone(k) > 0) || !!(hand && hand.row);
    const only = !!(hand && hand.row && hand.email) && st.kind === 'all' && !picked().length && !SEARCH_KINDS.some(k => alone(k) > 0);   // drawn by itself: no chips, no number
    const waiting = phase === 'loading' || (phase === 'ready' && st.q && !any && hand && hand.state === 'asking');
    const bar = !atStart && !!ans && (!st.q || any) && !only;   // the chips and the filter: once the words have found something
    const canFilter = bar && (!!ans.found || st.kind !== 'all');
    const onChip = chips.contains(document.activeElement) && document.activeElement.dataset.kind, onPick = picks.contains(document.activeElement);
    chips.replaceChildren(...(!bar ? [] : ['all', ...SEARCH_KINDS].filter(k => k === 'all' || k === st.kind || (st.q ? alone(k) || found(k) : k in (ans.counts || {}))).map(k =>
      h('button', { type: 'button', class: 'fchip', 'data-kind': k, 'aria-pressed': String(st.kind === k), onclick: () => { if (st.kind === k) return; st.kind = k; sync(); run(); } },
        t('search.k_' + k), st.q ? ' ' + (k === 'all' ? foundAll() : found(k)) : null))));
    if (onChip) (chips.querySelector(`[data-kind="${onChip}"]`) || sf.input).focus({ preventScroll: true });
    line.hidden = !bar; filterBtn.hidden = !canFilter; sheet.hidden = !(canFilter && sheetOpen);
    const total = st.kind === 'all' ? foundAll() : found(st.kind), what = numberOf(st.kind, total);
    said.textContent = '';
    count.textContent = !bar || waiting || phase !== 'ready' ? '' : st.q ? t('search.for', { what, q: st.q }) : what;
    filterBtn.lastChild.textContent = picked().length ? t('search.filter_n', { count: picked().length }) : t('search.filter');
    filterBtn.setAttribute('aria-expanded', String(!sheet.hidden));
    picks.replaceChildren(...(!canFilter ? [] : ['city', 'when', 'linked', 'sort'].filter(k => picked().includes(k)).map(k => { const name = pickName(k, k === 'sort' ? st.sort : st.f[k]);
      return h('button', { type: 'button', class: 'fchip pick', 'aria-label': t('search.take_filter_off', { name }), onclick: () => pick(k, '') }, h('span', { text: name }), icon('x', 12)); })));
    if (onPick) filterBtn.focus({ preventScroll: true });
    drawCities(); fields.sort.value = st.sort; fields.when.value = st.f.when || ''; fields.linked.value = st.f.linked || '';

    const lookup = hand && hand.state === 'failed' ? h('div', { class: 'searchempty', role: 'alert' }, h('p', { text: t('search.handle_failed', { handle: hand.email ? st.q : hand.q }) }), button('common.try_again', () => { lookUp(true); draw(); }))
      : hand && hand.state === 'limit' ? h('p', { class: 'searchlimit', i18n: 'search.email_limit' }) : null;
    if (atStart) return results.replaceChildren(...start().filter(Boolean));
    if (waiting) return results.replaceChildren(h('p', { class: 'hint searchnote', i18n: 'common.loading' }));
    if (phase === 'failed') return results.replaceChildren(failure(() => { if (hand && hand.state === 'failed') lookUp(true); run(); }));
    if (st.q && !any) { if (!lookup) said.textContent = t(hand && hand.state === 'nobody' ? 'search.nobody' : 'search.none', { q: st.q }); else if (hand.state === 'limit') said.textContent = lookup.textContent; return results.replaceChildren(lookup || nothing()); }   // a handle that couldn't be looked up is never "nothing"
    const p = named(), kinds = st.kind === 'all' ? SEARCH_KINDS : [st.kind];
    const rows = kinds.map(k => {
      const list = [...(k === 'people' && p ? [p] : []), ...(st.kind === 'all' ? (ans.results || {})[k] || [] : items)], shown = st.kind === 'all' ? list.slice(0, 3) : list;
      return shown.length ? h('section', {}, head(k, st.kind === 'all' && found(k) > shown.length ? seeAll(k, found(k)) : null), shown.map(row[k])) : null;
    }).filter(Boolean);
    said.textContent = !rows.length && lost() ? t('search.none_filtered') : only ? t('search.for', { what: numberOf('people', 1), q: st.q }) : count.textContent;
    const left = st.kind !== 'all' && items.length < found(st.kind) - (st.kind === 'people' && p ? 1 : 0);
    results.replaceChildren(lookup, ...(rows.length ? rows : [empty()]),
      more === 'failed' ? failure(() => run('more')) : left ? h('button', { type: 'button', class: 'btn ghost block more', i18n: more ? 'common.loading' : 'common.show_more', disabled: !!more, onclick: () => run('more') }) : null);
  }

  // ---- asking ----
  // An answer belongs to the words, kind and filters it was asked with: once any of them has changed, or the member has, it's dropped
  async function run(how) {
    const my = ++seq, still = () => my === seq && mine() && nav.live();
    if (how === 'more') more = 'busy'; else { phase = 'loading'; items = []; more = ''; }
    if (!st.q && st.kind === 'all') { ans = null; phase = 'ready'; return draw(); }
    draw();
    const had = items.length;
    const r = await read(s => sb.rpc('search_v2', { q: st.q, p_kind: st.kind, p_filters: st.f, p_sort: st.sort || null, off: had, lim: had ? SEARCH_MORE : SEARCH_FIRST }).abortSignal(s), null, still);
    if (!still()) return;
    if (r.state === 'refused' && st.kind === 'wires' && /unknown kind/.test((r.error || {}).message || '')) { st.kind = 'all'; sync(); return run(); }   // the database from before wires
    const ok = r.state === 'answered' && !!r.data;
    if (r.error) console.error(r.error);
    if (how === 'more') more = ok ? '' : 'failed'; else phase = ok ? 'ready' : 'failed';
    if (ok) { ans = r.data; if (st.kind !== 'all') items = items.concat((ans.results || {})[st.kind] || []); }
    draw();
    const next = how === 'more' && ok && results.querySelectorAll('.hitrow')[had + (named() ? 1 : 0)];   // Show more has gone: on to the first new row
    if (next) land(next.matches('a') ? next : next.querySelector('a'), results);
  }
  // One person, by the whole of what was typed, asked beside the search: a whole @handle here, and only the row for that handle is
  // used; a whole email address below. Nothing else is sent. now: they pressed Enter, or opened the page with the words in its address
  async function lookUp(now) {
    if (address()) return byAddress(address(), now);
    const q = asked(), it = hand = q ? { q, state: 'asking', row: null } : null;
    if (!q) return;
    const still = () => hand === it && mine() && nav.live();
    const r = await read(s => sb.rpc('find_member', { q }).abortSignal(s), null, still);
    const p = r.state === 'answered' && still() ? handleMatch(r.data, cleanHandle(q).toLowerCase()) : null, blocks = p ? await blocksSoon() : null;
    if (!still()) return;
    if (r.error) console.error(r.error);
    it.state = r.state === 'answered' ? 'done' : 'failed';
    if (p) it.row = { ...p, kind: 'member', title: [p.first_name, p.last_name].filter(Boolean).join(' '), sub: p.aka ? 'aka ' + p.aka : null, blocked: !!blocks && blocks.has(p.id) };
    draw();
  }
  // Each new address is one of the day's tries, so one still being typed waits for a pause. A new one takes two calls: the first
  // writes the try down and says "again", the second has the answer (supabase/app.md). "again" twice is no answer
  async function byAddress(q, now) {
    const it = hand = tried.get(q) || (hand && hand.q === q && hand.state === 'asking' && !now ? hand : { q, email: true, state: 'asking', row: null });
    if (tried.has(q)) return;
    if (!now) { await new Promise(r => setTimeout(r, SEARCH_PAUSE)); if (hand !== it || tried.has(q) || !mine() || !nav.live()) return; }
    tried.set(q, it);
    const still = () => mine() && nav.live(), ask = () => read(s => sb.rpc('member_by_email', { p_email: q }).abortSignal(s), null, still);
    let r = await ask();
    if (still() && r.state === 'answered' && r.data && r.data.state === 'again') r = await ask();
    if (!still()) return;
    const d = (r.state === 'answered' && r.data) || {}, p = d.state === 'found' && d.person;
    if (r.error) console.error(r.error);
    // a database from before the call: the ordinary page
    it.state = p || (r.state === 'refused' && noSuchFn(r.error)) ? 'done' : ['nobody', 'limit'].includes(d.state) ? d.state : 'failed';
    if (p) it.row = { ...p, kind: 'member', title: p.name, byEmail: true };
    if (it.state === 'failed') tried.delete(q);
    if (hand === it) draw();
  }
  function typed(v, again) {
    if (v === st.q && !again) return;
    st.q = v; ans = null; sync(); lookUp(again); run();
  }
  // Kept once they've typed, submitted or pressed the words. Ones that only came with the address may be somebody else's: a link,
  // or the page another member's sign-in ran out on.
  let theirs = false;
  const remember = () => { if (theirs && mine()) keepSearch(uid, sf.input.value.trim()); };
  const searchFor = q => { theirs = true; Object.assign(st, { kind: 'all', f: {}, sort: '' }); sf.set(q); remember(); typed(q, true); sf.input.focus({ preventScroll: true }); };

  const form = h('form', { role: 'search', onsubmit: e => { e.preventDefault(); theirs = true; remember(); typed(sf.input.value.trim(), true); } }, sf);
  page(h('section', { class: 'card searchpage' }, h('h1', { i18n: 'search.heading' }), form, said, chips, line, picks, sheet, results));
  // Whoever was signed in has gone: their words leave the address, and what they found leaves the screen. With nobody signed in
  // now the sign-in screen follows; for another member the page starts again as theirs.
  dropOpen = () => { if (!nav.live()) return; nav.address('#/search'); if (session) nav.run(() => searchView()); };
  sf.input.focus();
  sf.input.addEventListener('input', () => { theirs = true; });
  sf.input.addEventListener('blur', remember);
  lookUp(true); run();
}

// ---------- recurring events ----------
// keep(e): a night to list on its own even when cancelled (one you RSVPed to)
const collapseSeries = (list, keep) => { const seen = new Set(); return list.filter(e => {
  if (!e.series_id || (keep && keep(e))) return true; if (e.cancelled || seen.has(e.series_id)) return false; seen.add(e.series_id); return true; }); };
function seriesLine(s, ev) {
  const tz = (ev && ev.timezone) || s.timezone;
  const at = ev ? new Date(ev.starts_at) : null;
  const day = at ? new Intl.DateTimeFormat(locale(), { weekday: 'long', timeZone: tz }).format(at) : '';
  const time = at ? new Intl.DateTimeFormat(locale(), { hour: 'numeric', minute: '2-digit', timeZone: tz }).format(at) : s.start_time.slice(0, 5);
  return t(s.every_weeks === 1 ? 'series.every' : 'series.every_n', { day, time, n: s.every_weeks });
}

async function seriesView(id) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  // maybeSingle: no row is an answer (removed, or a hidden series this member doesn't read), said in the same line anyone
  // who can't edit it sees; a connection that failed is still an error
  const { data: s, error } = await sb.from('event_series').select('*').eq('id', id).maybeSingle();
  if (error) return fail(error);
  const notYours = () => page(h('section', { class: 'card pinned' }, h('p', { i18n: 'series.not_yours' })));
  if (!s) return notYours();
  const [{ data: b }, { data: mem }, { data: count }] = await Promise.all([
    hostBusiness(s.business_id).then(data => ({ data })),
    sb.from('business_members').select('role').eq('business_id', s.business_id).eq('profile_id', me.id),
    sb.rpc('series_regular_count', { p: id })]);
  const canEdit = (mem || []).some(m => m.role === 'admin');   // a series is run by its business's admins (a host who left or was made team can't)
  if (!canEdit) return notYours();
  const st = s.start_time.slice(0, 5);
  const endMin = (Number(st.slice(0, 2)) * 60 + Number(st.slice(3, 5)) + s.duration_minutes) % 1440;
  const pad = n => String(n).padStart(2, '0');
  const f = {
    title: h('input', { required: true, maxlength: 200, value: s.title }),
    description: h('textarea', { rows: 4, maxlength: 5000, value: s.description || '' }),
    starts_on: h('input', { type: 'date', required: true, value: s.starts_on }),
    start: h('input', { type: 'time', required: true, value: st }),
    end: h('input', { type: 'time', required: true, value: pad(Math.floor(endMin / 60)) + ':' + pad(endMin % 60) }),
    every: h('select', {}, h('option', { value: '1', i18n: 'series.weekly', selected: s.every_weeks === 1 }), h('option', { value: '2', i18n: 'series.fortnightly', selected: s.every_weeks === 2 })),
    until: h('input', { type: 'date', value: s.ends_on || '' }),
    venue: h('input', { maxlength: 300, value: s.venue || '' }),
    address: h('input', { maxlength: 300, value: s.address || '' }),
    city: h('input', { maxlength: 120, value: s.city || '' })
  };
  const see = whoSees(s, true);   // the event form's two settings, and its warning when opening up
  const links = linksEditor(s.links);
  const place = placePicker({ venue: f.venue, address: f.address, city: f.city, initial: { venue_business_id: s.venue_business_id, lat: s.lat, lng: s.lng } });
  const poster = imageField({ label: 'events.poster', path: s.poster_path, mode: 'fit', max: 1800, shape: 'poster', hint: 'events.poster_hint' });
  const partners = partnersEditor(s.partners, findBusiness);
  const look = lookEditor(s.look, s.poster_line, poster, b, () => ({ title: f.title.value.trim() || '…', starts_at: new Date(f.starts_on.value + 'T' + (f.start.value || '19:00')).toISOString(), timezone: null, venue: f.venue.value.trim(), city: f.city.value.trim() }));
  const toMin = v => Number(v.slice(0, 2)) * 60 + Number(v.slice(3, 5));
  const err = h('p', { class: 'error', role: 'alert' });
  const dates = untilAfter(f.until, f.starts_on, () => f.starts_on.value, err);
  page(backLink('#/b/' + b.handle, b.name), h('section', { class: 'card pinned' }, h('h1', { i18n: 'series.edit' }),
    h('p', { class: 'hint' }, h('a', { href: '#/b/' + b.handle, text: b.name }), ' · ', seriesLine(s), ' · ', t('series.regulars', { count: count || 0 })),
    h('p', { class: 'hint', i18n: 'series.edit_note' }),
    h('form', { 'data-guard': '#/b/' + b.handle, onsubmit: async e => {
      const form = e.currentTarget;
      e.preventDefault();
      if (!dates.ok(form)) return;
      // taken once, before any wait: what the warning is about is what's saved, whatever is changed while pictures upload
      const visibility = see.visibility.value, email_guests = see.isHidden() ? !see.appOnly() : null;
      if (!await see.openUpOk(form)) return;
      let dur = toMin(f.end.value) - toMin(f.start.value); if (dur <= 0) dur += 1440;
      let res; try { res = await whileLocked(form, async () => {
        const media = { poster_path: await poster.commit('s', id), partners: await partners.commit('s', id) };
        return sb.from('event_series').update({ rev: s.rev ?? null,
        title: f.title.value.trim(), description: f.description.value.trim() || null, starts_on: f.starts_on.value,
        start_time: f.start.value, duration_minutes: Math.max(15, dur), every_weeks: Number(f.every.value), ends_on: f.until.value || null,
        venue: f.venue.value.trim() || null, address: f.address.value.trim() || null, city: f.city.value.trim() || null,
        visibility: visibility, email_guests: email_guests, links: links.value(), ...place.value(), ...look.value(), ...media }).eq('id', id).select('id');
      }); } catch (x) { return fail(x); }
      if (!savedOrSaid(form, err, res, 'series.stale', () => nav.run(() => seriesView(id)))) return; flash(t('common.saved')); location.hash = '#/b/' + b.handle;
    } }, field('events.title', f.title), field('events.description', f.description),
      h('div', { class: 'row' }, field('series.first_night', f.starts_on), field('series.repeats', f.every)),
      h('div', { class: 'row' }, field('series.start_time', f.start), field('series.end_time', f.end)),
      field('series.until', f.until, 'series.until_hint'),
      place,
      h('div', { class: 'row' }, field('events.venue', f.venue), field('events.city', f.city)),
      field('events.address', f.address), links, field('events.visibility', see.visibility), see.emailField,
      h('hr', { class: 'rule' }), poster, look, h('hr', { class: 'rule' }), partners, err,
      h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.save' }),
        h('button', { type: 'button', class: 'btn ghost', i18n: 'series.end', onclick: async e => {
          const form = e.currentTarget.form;
          // this device's day only chooses the words: the database decides the day the series ends (series_end)
          if (!confirm(t(s.starts_on > isoDay(new Date()) ? 'series.end_confirm_unstarted' : 'series.end_confirm'))) return;
          const { error } = await whileLocked(form, () => sb.rpc('series_end', { p: id }));
          if (error && error.code === '42501') { err.replaceChildren(h('span', { i18n: 'series.not_yours' })); err.scrollIntoView({ block: 'center' }); return; }
          if (error) return fail(error); flash(t('common.saved')); location.hash = '#/b/' + b.handle; } }))),
    null));
}

// ---------- calendars, maps and timelines ----------
const ymd = d => { const x = new Date(d); return x.getFullYear() + '-' + String(x.getMonth() + 1).padStart(2, '0') + '-' + String(x.getDate()).padStart(2, '0'); };
function viewSwitch(base, current, views) {
  return h('div', { class: 'seg' }, views.map(([key, label]) => h('a', { href: '#/' + base + (key ? '/' + key : ''), class: 'segbtn' + (current === key ? ' on' : ''), i18n: label })));
}
// A month of days, Monday first. byDay maps 'YYYY-MM-DD' to small nodes.
function monthGrid(year, month, byDay, onNav) {
  const first = new Date(year, month, 1), lead = (first.getDay() + 6) % 7, days = new Date(year, month + 1, 0).getDate();
  const wk = [...Array(7)].map((_, i) => new Intl.DateTimeFormat(locale(), { weekday: 'narrow' }).format(new Date(2024, 0, 1 + i)));
  const today = ymd(new Date());
  const cells = [];
  for (let i = 0; i < lead; i++) cells.push(h('div', { class: 'cal-cell empty' }));
  for (let d = 1; d <= days; d++) {
    const key = ymd(new Date(year, month, d)), items = byDay[key] || [];
    cells.push(h('div', { class: 'cal-cell' + (key === today ? ' today' : '') + (items.length ? ' has' : '') },
      h('span', { class: 'cal-num', text: String(d) }), items.length ? h('div', { class: 'cal-items' }, items) : null));
  }
  return h('div', { class: 'cal' },
    h('div', { class: 'cal-head' },
      h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t('cal.prev'), onclick: () => onNav(-1), text: '←' }),
      h('strong', { text: new Intl.DateTimeFormat(locale(), { month: 'long', year: 'numeric' }).format(first) }),
      h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t('cal.next'), onclick: () => onNav(1), text: '→' })),
    h('div', { class: 'cal-grid' }, wk.map(w => h('div', { class: 'cal-wk', text: w })), cells));
}
// Newest at the top, a "Today" line between what's coming and what's been. Yours are marked.
function timeline(items) {
  const now = Date.now(); let placed = false; const out = [];
  const todayLine = () => h('li', { class: 'tl-today' }, h('span', { i18n: 'cal.today' }));
  for (const it of items) {
    if (!placed && new Date(it.date).getTime() < now) { out.push(todayLine()); placed = true; }
    out.push(h('li', { class: 'tl-item' + (it.mine ? ' mine' : '') + (new Date(it.date).getTime() >= now ? ' future' : '') },
      h('span', { class: 'tl-dot', 'aria-hidden': 'true' }),
      h('div', { class: 'tl-body' }, h('span', { class: 'when', text: dayOf(it.date) }), ' ',
        h('a', { href: it.href }, h('strong', { text: it.title })),
        it.mine ? h('span', { class: 'chip', i18n: it.log ? 'log.yours' : 'tl.went' }) : null,
        it.sub ? h('div', { class: 'hint', text: it.sub }) : null)));
  }
  if (!placed) out.push(todayLine());
  return h('ol', { class: 'timeline' }, out);
}
let leafletReady = null;
function loadLeaflet() {
  if (window.L) return Promise.resolve(window.L);
  if (leafletReady) return leafletReady;
  leafletReady = new Promise((res, rej) => {
    document.head.append(h('link', { rel: 'stylesheet', href: new URL('./vendor/leaflet-1.9.4/leaflet.css', import.meta.url).href }));
    const s = h('script', { src: new URL('./vendor/leaflet-1.9.4/leaflet.js', import.meta.url).href });
    s.onload = () => res(window.L); s.onerror = rej; document.head.append(s);
  });
  return leafletReady;
}
function baseMap(el) {
  const L = window.L;
  const map = L.map(el, { scrollWheelZoom: false, worldCopyJump: true }).setView([-36.85, 174.76], 3);
  const key = (window.FS_CONFIG || {}).CARTO_KEY;
  L.tileLayer('https://basemaps.cartocdn.com/rastertiles/light_all/{z}/{x}/{y}.png' + (key ? '?key=' + encodeURIComponent(key) : ''), { maxZoom: 19,
    attribution: '&copy; OpenStreetMap contributors &copy; CARTO' }).addTo(map);
  return map;
}

async function eventsCalendarView(monthArg) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const base = /^\d{4}-\d{2}$/.test(monthArg || '') ? new Date(+monthArg.slice(0, 4), +monthArg.slice(5) - 1, 1) : new Date(new Date().getFullYear(), new Date().getMonth(), 1);
  const next = new Date(base.getFullYear(), base.getMonth() + 1, 1);
  const [{ data: evs, error }, { data: mine }, { data: myOrgs }, { data: myTeams }] = await Promise.all([
    sb.from('events').select('id,title,translations,starts_at,timezone,venue,city,cancelled,host_id,business_id').gte('starts_at', base.toISOString()).lt('starts_at', next.toISOString()).order('starts_at'),
    sb.from('rsvps').select('event_id,status').eq('profile_id', me.id),
    sb.from('event_organizers').select('event_id').eq('profile_id', me.id),
    sb.from('business_members').select('business_id,role').eq('profile_id', me.id)]);
  if (error) return fail(error);
  const going = new Set((mine || []).filter(r => r.status === 'going').map(r => r.event_id));
  const said = new Set((mine || []).filter(r => ['going', 'maybe'].includes(r.status)).map(r => r.event_id));
  const orgOf = new Set((myOrgs || []).map(o => o.event_id));
  const adminBiz = new Set((myTeams || []).filter(x => x.role === 'admin').map(x => x.business_id));
  // a cancelled event stays, marked, for the people who RSVPed or run it (its host may have deleted their account)
  const list = (evs || []).filter(e => !e.cancelled || said.has(e.id) || e.host_id === me.id || orgOf.has(e.id) || adminBiz.has(e.business_id));
  const label = e => e.cancelled ? titleOf(e) + ' · ' + t('series.cancelled') : titleOf(e);
  const byDay = {};
  for (const e of list) (byDay[ymd(e.starts_at)] = byDay[ymd(e.starts_at)] || []).push(h('a', { href: '#/event/' + e.id, class: 'cal-ev' + (going.has(e.id) ? ' mine' : '') + (e.cancelled ? ' cancelled' : ''), title: label(e), text: label(e) }));
  const go = n => { const d = new Date(base.getFullYear(), base.getMonth() + n, 1); location.hash = '#/events/calendar/' + d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0'); };
  page(h('section', { class: 'card pinned' }, pageHead('events.heading'),
    viewSwitch('events', 'calendar', [['', 'view.list'], ['calendar', 'view.calendar'], ['map', 'view.map']]),
    monthGrid(base.getFullYear(), base.getMonth(), byDay, go),
    list.length ? h('ol', { class: 'plain daylist' }, list.map(e => h('li', { class: going.has(e.id) ? 'mine' : '' },
      h('span', { class: 'when', text: formatDate(e.starts_at, e.timezone) }), ' ', h('a', { href: '#/event/' + e.id }, h('strong', { text: titleOf(e) })),
      e.cancelled ? [' ', h('span', { class: 'pill', i18n: 'series.cancelled' })] : null,
      h('div', { class: 'hint', text: [e.venue, e.city].filter(Boolean).join(' · ') })))) : h('p', { class: 'hint', i18n: 'cal.nothing_this_month' })));
}

async function eventsMapView() {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: evs, error } = await sb.from('events').select('id,title,translations,starts_at,timezone,venue,city,lat,lng,cancelled')
    .gte('starts_at', new Date(Date.now() - 12 * 3600e3).toISOString()).order('starts_at');
  if (error) return fail(error);
  const live = (evs || []).filter(e => !e.cancelled);
  const pinned = live.filter(e => e.lat != null && e.lng != null), unpinned = live.filter(e => e.lat == null || e.lng == null);
  const mapEl = h('div', { class: 'bigmap', role: 'region', 'aria-label': t('view.map') });
  page(h('section', { class: 'card pinned' }, pageHead('events.heading'),
    viewSwitch('events', 'map', [['', 'view.list'], ['calendar', 'view.calendar'], ['map', 'view.map']]),
    mapEl,
    unpinned.length ? [h('h2', { i18n: 'map.not_pinned' }), h('ul', { class: 'plain' }, unpinned.map(e => h('li', {},
      h('span', { class: 'when', text: formatDate(e.starts_at, e.timezone) }), ' ', h('a', { href: '#/event/' + e.id, text: titleOf(e) }), e.city ? h('span', { class: 'hint', text: ' · ' + e.city }) : null)))] : null));
  try {
    const L = await loadLeaflet(); const map = baseMap(mapEl);
    const pts = pinned.map(e => {
      const pop = h('div', {}, h('div', { text: formatDate(e.starts_at, e.timezone) }), h('a', { href: '#/event/' + e.id }, h('strong', { text: titleOf(e) })), e.venue ? h('div', { text: e.venue }) : null);
      L.circleMarker([e.lat, e.lng], { radius: 8, color: '#111', weight: 2, fillColor: '#f9a8d4', fillOpacity: 1 }).addTo(map).bindPopup(pop);
      return [e.lat, e.lng];
    });
    if (pts.length) map.fitBounds(pts, { padding: [40, 40], maxZoom: 13 });
  } catch (e) { mapEl.replaceChildren(h('p', { class: 'hint', i18n: 'map.unavailable' })); }
}

// Contacts' birthdays and the day you met or connected, as a reason to say hello
async function contactDatesView(monthArg) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data, error } = await sb.rpc('my_contact_dates'); if (error) return fail(error);
  const today = new Date(); today.setHours(0, 0, 0, 0);
  const base = /^\d{4}-\d{2}$/.test(monthArg || '') ? new Date(+monthArg.slice(0, 4), +monthArg.slice(5) - 1, 1) : new Date(today.getFullYear(), today.getMonth(), 1);
  const nextOn = (m, d) => { let x = new Date(today.getFullYear(), m - 1, d); if (x < today) x = new Date(today.getFullYear() + 1, m - 1, d); return x; };
  const moments = [];
  for (const c of data || []) {
    if (c.birth_month) moments.push({ c, kind: 'birthday', m: c.birth_month, d: c.birth_day });
    if (c.first_met_on) { const f = new Date(c.first_met_on); moments.push({ c, kind: 'met', m: f.getMonth() + 1, d: f.getDate(), year: f.getFullYear(), where: c.first_met_where }); }
    else if (c.connected_on) { const f = new Date(c.connected_on); moments.push({ c, kind: 'connected', m: f.getMonth() + 1, d: f.getDate(), year: f.getFullYear() }); }
  }
  const label = (mo, onYear) => mo.kind === 'birthday' ? t('dates.birthday')
    : t(mo.kind === 'met' ? 'dates.met_years' : 'dates.connected_years', { count: onYear - mo.year, where: mo.where || '' });
  const upcoming = moments.map(mo => ({ mo, on: nextOn(mo.m, mo.d) }))
    .filter(x => (x.on - today) / 864e5 <= 45 && (x.mo.kind === 'birthday' || x.on.getFullYear() - x.mo.year >= 1))
    .sort((a, b) => a.on - b.on);
  const row = (mo, on) => h('li', { class: 'result withpic' }, avatar(mo.c), h('div', {},
    h('span', { class: 'when', text: (ymd(on) === ymd(today) ? t('cal.today') + ' · ' : '') + new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' }).format(on) }), ' ',
    h('a', { href: memberHref(mo.c) }, h('strong', { text: fullName(mo.c) })),
    h('div', { class: 'hint', text: label(mo, on.getFullYear()) })));
  const byDay = {};
  for (const mo of moments) {
    const on = new Date(base.getFullYear(), mo.m - 1, mo.d);
    if (on.getMonth() !== base.getMonth() || (mo.kind !== 'birthday' && base.getFullYear() - mo.year < 1)) continue;
    (byDay[ymd(on)] = byDay[ymd(on)] || []).push(h('a', { href: memberHref(mo.c), class: 'cal-ev' + (mo.kind === 'birthday' ? ' bday' : ''), title: fullName(mo.c) + ' · ' + label(mo, base.getFullYear()), text: mo.c.first_name || mo.c.handle }));
  }
  const go = n => { const d = new Date(base.getFullYear(), base.getMonth() + n, 1); location.hash = '#/contacts/dates/' + d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0'); };
  page(h('section', { class: 'card pinned' },
    pageHead('contacts.heading', h('a', { class: 'btn small ghost withicon', href: '#/person/new' }, icon('plus', 16), h('span', { i18n: 'offline.add_short' }))),
    contactsBar('dates'),
    h('p', { class: 'hint', i18n: 'dates.intro' }),
    h('h2', { i18n: 'dates.coming_up' }),
    upcoming.length ? h('ul', { class: 'plain' }, upcoming.map(x => row(x.mo, x.on))) : h('p', { class: 'hint', i18n: 'dates.none_soon' }),
    h('h2', { i18n: 'view.calendar' }),
    monthGrid(base.getFullYear(), base.getMonth(), byDay, go)));
}

// ---------- network and introductions ----------
// Introduce two of your contacts. Preselect one when you start from their page.
async function introducePanel(preA, done) {
  const { data: conns } = await sb.from('connections').select('requester,addressee,status').eq('status', 'accepted');
  const people = Object.values(await profilesById((conns || []).map(c => c.requester === me.id ? c.addressee : c.requester)))
    .sort((a, b) => fullName(a).localeCompare(fullName(b)));
  const pick = (sel, leave) => h('select', { 'aria-label': t('net.person') }, h('option', { value: '', i18n: 'net.choose' }),
    people.filter(p => p.id !== leave).map(p => h('option', { value: p.id, selected: p.id === sel, text: fullName(p) + ' · @' + p.handle })));
  // From someone's page that person is fixed: shown as text, sent as p_a (dec-design 01)
  const fixed = preA ? people.find(p => p.id === preA) : null;
  const a = fixed ? { value: fixed.id } : pick(preA), b = pick(null, fixed && fixed.id), note = h('textarea', { rows: 2, maxlength: 1000, placeholder: t('net.intro_note_ph') });
  const first = fixed ? h('span', { class: 'fixedperson', text: fullName(fixed) + ' · @' + fixed.handle }) : a;
  const err = h('p', { class: 'error' });
  return panel(h('h2', { i18n: 'net.introduce' }), h('p', { class: 'hint', i18n: fixed ? 'net.introduce_hint_fixed' : 'net.introduce_hint' }),
    h('form', { onsubmit: async e => {
      e.preventDefault(); err.textContent = '';
      if (!a.value || !b.value || a.value === b.value) { err.textContent = t('net.pick_two'); return; }
      const { error } = await sb.rpc('introduce', { p_a: a.value, p_b: b.value, p_note: note.value.trim() || null });
      if (error) return fail(error); track('introduce');
      flash(t('net.introduced')); done && done();
    } }, field('net.person_a', first), field('net.person_b', b), field('net.intro_note', note), err,
      h('div', { class: 'btns' }, h('button', { class: 'btn small', i18n: 'net.introduce' }))));
}

function introLine(i, P, meId) {
  const link = id => id === meId ? h('strong', { text: t('net.you') }) : P[id] ? h('a', { href: memberHref(P[id]), text: fullName(P[id]) }) : h('span', { text: '—' });
  const text = [link(i.by), ' ', t('net.introduced_verb'), ' ', link(i.a), ' ', t('net.and'), ' ', link(i.b)];
  return h('li', { class: 'tl-item' + (i.by === meId ? ' mine' : '') }, h('span', { class: 'tl-dot', 'aria-hidden': 'true' }),
    h('div', { class: 'tl-body' }, h('span', { class: 'when', text: new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(i.on + 'T12:00')) }), ' ', ...text, i.note ? h('div', { class: 'hint', text: '“' + i.note + '”' }) : null));
}

// A business's network (admins, from its dashboard's Team tile). Only a refusal (42501) says it's for admins; any other
// failure says it couldn't be loaded, with Try again. The way back is to the dashboard.
// Hidden for now (Tim, 21 Dec; dec-design 01): no route reaches it, kept for batch C to decide its future.
async function businessNetworkView(handle) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const failed = (b, key) => page(b ? backLink('#/b/' + b.handle + '/manage', b.name) : null, h('section', { class: 'card pinned bnetfailed', role: 'alert' },
    h('p', { class: 'typed', i18n: key }), h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => businessNetworkView(handle)) })));
  const { data: rows, error: bErr } = await sb.from('businesses').select('id,name,handle,logo_path').ilike('handle', handle).limit(1);
  if (bErr) { console.error(bErr); return failed(null, 'net.biz_failed'); }
  const b = rows && rows[0]; if (!b) return nav.run(() => bizMissing(handle, hd => '#/b/' + encodeURIComponent(hd) + '/network', () => nav.run(() => businessNetworkView(handle))));
  const [{ data, error }, { data: cities, error: cErr }] = await Promise.all([sb.rpc('business_network', { b: b.id }), sb.rpc('business_follower_cities', { b: b.id })]);
  if (error && error.code === '42501') return page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned' }, h('p', { i18n: 'net.admins_only' })));
  if (error) { console.error(error); return failed(b, 'net.biz_failed'); }
  if (cErr) console.error(cErr);
  const d = data || {}; const P = Object.fromEntries((d.people || []).map(p => [p.id, p]));
  const nodes = [{ id: 'biz', label: b.name, kind: 'business', href: '#/b/' + b.handle, fixed: true }], links = [];
  for (const p of d.people || []) { nodes.push({ id: p.id, label: fullName(p), kind: p.team ? 'team' : 'person', href: memberHref(p), avatar_path: p.avatar_path }); if (p.team) links.push({ source: 'biz', target: p.id, kind: 'team', len: 90 }); }
  for (const e of d.events || []) { nodes.push({ id: 'e:' + e.id, label: e.title, kind: 'event', href: '#/event/' + e.id }); links.push({ source: 'biz', target: 'e:' + e.id, kind: 'event', len: 120 }); }
  for (const c of d.came || []) links.push({ source: 'e:' + c.event, target: c.person, kind: 'came', len: 60 });
  for (const f of d.faced || []) links.push({ source: f.member, target: f.contact, kind: 'face', len: 80 });
  for (const i of d.intros || []) links.push({ source: i.a, target: i.b, kind: 'intro', len: 90, title: t('net.intro_title', { by: fullName(P[i.by] || {}) }) });
  const heat = h('div', { class: 'bigmap small' });
  page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned' },
    h('h1', { i18n: 'net.biz_heading' }), h('p', { class: 'hint', i18n: 'net.biz_intro' }),
    nodes.length > 1 ? graph(nodes, links) : h('p', { class: 'typed', i18n: 'net.biz_empty' }),
    h('p', { class: 'legend hint' }, h('span', { class: 'lg' }, h('span', { class: 'key k-biz' }), b.name), h('span', { class: 'lg' }, h('span', { class: 'key k-team' }), t('net.key_team')),
      h('span', { class: 'lg' }, h('span', { class: 'key k-person' }), t('net.key_people')), h('span', { class: 'lg' }, h('span', { class: 'key k-event' }), t('net.key_events'))),
    h('h2', { i18n: 'net.followers_where' }), h('p', { class: 'hint', i18n: 'net.followers_hint' }),
    (cities || []).length ? [heat, h('ul', { class: 'plain citylist' }, cities.slice(0, 12).map(c => h('li', {}, h('span', { text: c.city }), h('strong', { text: String(c.n) }))))]
      : cErr ? h('p', { class: 'typed bnetcities', role: 'alert' }, h('span', { i18n: 'net.cities_failed' }), ' ',
          h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => businessNetworkView(handle)) }))
      : h('p', { class: 'hint', i18n: 'net.no_followers' })));
  if ((cities || []).length) cityHeat(heat, cities, loadLeaflet, baseMap);
}

// ---------- contacts ----------
// Contacts as a table and a web (7c PR 2; brief "Your network", sections 2 and 3). Everyone you know, in three kinds:
// connected, on the app (members you've saved, or with a connection request waiting) and not on the app (your own
// contacts). One database call, my_contacts_table(), gives the chips' counts and one page of rows; search, filters,
// sort and paging happen there. Column choices are kept on the server, so they follow you between devices.
const KINDS = ['connected', 'on_app', 'not_on_app'];
const kindDot = k => ({ connected: 'solid', on_app: 'open', not_on_app: 'dashed' })[k] || 'open';
// A contact who deleted their account (ticket 29) comes as kind 'not_on_app' with no_longer_on_app: their kind reads "No
// longer on the app", and their row opens your own page for them (#/m/<id>: memberView finds no profile and shows what's
// yours), never their profile.
const kindCell = (k, gone) => h('span', { class: 'kind' }, h('span', { class: 'kdot ' + kindDot(k), 'aria-hidden': 'true' }), h('span', { i18n: gone ? 'ct.kind_no_longer' : 'ct.kind_' + k }));
const noLonger = r => !!(r && r.no_longer_on_app);
const noLongerPill = r => noLonger(r) ? h('span', { class: 'pill small quiet nolonger', i18n: 'ct.kind_no_longer' }) : null;
const contactName = r => r.name || (noLonger(r) ? t('net.former_member') : '—');
const contactHref = r => noLonger(r) ? '#/m/' + encodeURIComponent(r.id) : r.kind === 'not_on_app' ? '#/person/' + r.id : '#/m/' + encodeURIComponent(r.handle || r.id);
async function rpcTry(fn, args) {
  let r = await sb.rpc(fn, args);
  if (r.error && !noSuchFn(r.error)) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc(fn, args); }   // no such function: asking again won't help
  return r;
}
// ---------- the directory and connection requests (tickets 15 and 16) ----------
// Each member may send 20 connection requests in any 24 hours; the database refuses the 21st with SQLSTATE FS429 and
// says in its detail when the next one frees up. A scan of the code on someone's screen is never counted.
const limitText = until => t(until ? 'dir.limit_body' : 'dir.limit_body_soon', { limit: REQUEST_LIMIT, when: until ? formatDate(until) : '' });
// "N requests left today", only once it's getting low (5 or fewer); '' otherwise. r: the "requests" object.
const requestsLeftText = r => !r || typeof r.left !== 'number' || r.left > 5 ? ''
  : r.left <= 0 ? limitText(r.resets_at) : t('dir.left', { count: r.left, limit: r.limit || REQUEST_LIMIT });
// Every Connect button: the daily limit gets a plain explanation in an app dialog, anything else the usual error
function connectFailed(error, name) {
  if (!error || error.code !== 'FS429') return fail(error);
  track('request_limit_hit'); limitDialog(name);
}
// Requests waiting for you, with their message (my_requests, which leaves out the ones you pressed Not now on). Only on
// a database without the function yet (PostgREST PGRST202, or a 404), which has no Not now either, the list without
// messages; any other failure is tried again, then answered as { error }.
// { received: [{ connection_id, id, handle, first_name, last_name, name, avatar_path, message, ... }], requests } or
// { error }.
async function myRequests() {
  let r = await sb.rpc('my_requests');
  if (r.error && !noSuchFn(r.error)) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('my_requests'); }
  return r;
}
async function requestsForMe() {
  const r = await myRequests();
  if (r.error && !noSuchFn(r.error)) return { error: r.error };
  if (!r.error) return { received: (r.data && r.data.received) || [], requests: (r.data && r.data.requests) || null };
  const { data: incoming, error } = await sb.from('connections').select('id,requester').eq('status', 'pending').eq('addressee', me.id);
  if (error) return { error };
  const by = await profilesById((incoming || []).map(c => c.requester));
  return { received: (incoming || []).filter(c => by[c.requester]).map(c => Object.assign({}, by[c.requester], { connection_id: c.id, message: null })), requests: null };
}
// Ask to connect from the directory: an app dialog with an optional message (up to 200 characters). Resolves the
// connect_request answer, or null if cancelled.
async function connectDialog(r, requests, look) {
  let got = null;
  const msg = h('textarea', { rows: 3, maxlength: 200, class: 'reqmsgin' });
  const left = requestsLeftText(requests);
  const leftLine = left ? h('p', { class: 'hint reqleft', text: left }) : null, limitLine = h('p', { class: 'typed reqlimit', role: 'alert', hidden: true });
  const name = r.first_name || r.name || '@' + r.handle, say = words => { limitLine.textContent = words; limitLine.hidden = false; if (leftLine) leftLine.hidden = true; return null; };
  const ok = await appDialog({ title: t('dir.connect_title', { name: r.name || '@' + r.handle }), ok: t('dir.send_request'), cls: 'connectdlg',
    body: [field('dir.message_label', msg, 'dir.message_hint'), leftLine, limitLine],
    submit: async () => {
      limitLine.hidden = true;
      const { data, error } = await sb.rpc('connect_request', { p_member: r.id, p_message: msg.value.trim() || null, p_source: 'directory' });
      if (error && error.code === 'FS429') { track('request_limit_hit'); return say(limitSay(name)); }
      if (error && error.code === '22023') return 'dir.message_too_long';
      if (error) { console.error(error); return 'common.error'; }
      if (data && data.state === 'unavailable') return say(t('block.unavailable', { name }));
      got = data || {}; return true;
    } });
  if (ok && got.state === 'wait') { waitDialog(name, got); return null; }   // nothing was sent
  if (ok && got.state === 'blocked') { const st = await unblockDialog(r.id, name, 'directory', msg.value.trim(), { look, say: passing }); return st && { state: st }; }   // the same message goes with it
  return ok ? got : null;
}
// Every list you can use, personal first, then each business you're on the team of, A to Z within each: id, name,
// business_id, owner ("Just me" or the business), count, and last (when it was last used to invite people: null if
// never, undefined if the database doesn't say yet). The one loader for the Lists table and Add to a list.
// { lists, failed }: failed means some couldn't be loaded, or your businesses couldn't be checked (what did load is
// still there), so it never looks like "no lists".
async function loadLists() {
  const teams = await myTeamBusinesses();
  const parts = await Promise.all([rpcTry('my_lists', { p_business: null }), ...(teams || []).map(b => rpcTry('my_lists', { p_business: b.id }))]);
  if (parts.some(r => r.error)) console.error(parts.filter(r => r.error).map(r => r.error));
  const bizName = Object.fromEntries((teams || []).map(b => [b.id, b.name]));
  const lists = parts.flatMap((r, i) => r.error ? [] : (r.data || []).map(g => {
    const biz = g.business_id || (i ? teams[i - 1].id : null);
    return { id: g.id, name: g.name || '', business_id: biz, owner: biz ? (bizName[biz] || '—') : t('lists.owner_me'), count: g.count || 0,
      last: 'last_invited' in g ? g.last_invited || null : undefined };
  }).sort((a, b) => a.name.localeCompare(b.name)));
  return { lists, teams, failed: teams === null || parts.some(r => r.error) };
}
// Add to a list (ticket 08): an app dialog listing every list you can use with its owner, and "New list", which
// goes on into the new-list dialog (name, then owner). Choosing a business list says its team will see these people.
// Resolves the chosen list { id, name, business_id, owner }, '__new', or null if cancelled.
// With `business` (Business contacts, ticket 12): only that business's lists, and no "the team will see" line, since
// everyone on its list is already shared with its team.
async function pickListDialog({ business } = {}) {
  let chosen = null, radios = [], list = [], ui = null, closed = false;
  const box = h('fieldset', { class: 'pk-list' }, h('p', { class: 'hint', i18n: 'common.loading' }));
  const team = h('p', { class: 'hint pg-team', hidden: true });
  const msg = h('div', { class: 'pg-failed', role: 'alert', hidden: true });
  const picked = () => { const r = radios.find(x => x.checked); return r ? (r.value === '__new' ? '__new' : list.find(g => g.id === r.value)) : null; };
  const onPick = () => {
    const g = picked();
    team.hidden = !!business || !(g && g !== '__new' && g.business_id);
    if (!team.hidden) team.textContent = t('ct.team_will_see', { name: g.owner });
    if (ui) ui.ok.textContent = t(g === '__new' ? 'lists.next' : 'ct.add');
  };
  const load = async () => {
    msg.hidden = true;
    box.replaceChildren(h('p', { class: 'hint', i18n: 'common.loading' }));
    const got = await loadLists(), failed = got.failed;
    if (closed) return;
    const lists = list = business ? got.lists.filter(g => g.business_id === business.id) : got.lists;
    const was = (radios.find(x => x.checked) || {}).value;
    const opt = (value, label, hint) => {
      const r = h('input', { type: 'radio', name: 'pk-list', value, onchange: onPick });
      radios.push(r);
      return h('label', { class: 'owneropt' }, r, h('span', {}, h('strong', { text: label }), hint ? h('span', { class: 'hint', text: hint }) : null));
    };
    radios = [];
    box.replaceChildren(h('legend', { class: 'sr', i18n: 'ct.pick_list' }),
      ...lists.map(g => opt(g.id, g.name, g.owner)), opt('__new', t('ct.new_list_option')));
    (radios.find(r => r.value === was) || radios[0]).checked = true;
    if (failed) {
      msg.replaceChildren(h('p', { class: 'typed', i18n: lists.length ? 'lists.some_failed' : 'lists.load_failed' }),
        h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: load }));
      msg.hidden = false;
    }
    onPick();
    radios.find(r => r.checked).focus();
  };
  const ok = await appDialog({ title: t('ct.pick_list'), body: [box, team, msg], ok: t('ct.add'), cls: 'pickone picklist',
    submit: () => { const g = picked(); if (!g) return null; chosen = g; return true; },
    opened: x => { ui = x; load(); } });
  closed = true;
  return ok ? chosen : null;
}
// Before people go into a list made on the spot for a business, the member sees who else will see them and says yes
// (one picked from those offered showed the same line in the picker). Resolves true to go on.
const teamSeesDialog = g => appDialog({ title: t('ct.add_to_named', { name: g.name }), ok: t('ct.add'), cls: 'pickone teamsees',
  body: h('p', { class: 'pg-team', text: t('ct.team_will_see', { name: g.owner }) }) });
// Add to a list, shared by People and Business contacts: anyone the row already shows in list g is left out. Answers
// the rows still to send and the "N were already in it" line ('' if none); when they're all in it already it says so
// and answers null.
function notYetInList(allRows, g) {
  const rows = allRows.filter(r => !listsOf(r).some(x => x.id === g.id)), already = allRows.length - rows.length;
  if (!rows.length) { flash(t('ct.all_already_in', { name: g.name }), 'ok'); return null; }
  return { rows, alreadyLine: already ? t('ct.already_in', { count: already }) : '' };
}
// Selected contacts into a list. The table loads again afterwards, so their Lists column shows it. Answers 'cancel'
// when nothing was added, so the selection stays.
// A business's list (ticket 13): everyone ticked is sent. Members go in the list and on the business's contacts; your
// contacts not on the app go on its list only (the database copies their name and email, nothing else) and aren't in
// the returned number. So the message says how many went in, how many not on the app are on its list, and how many
// members couldn't be added, never who or why. Anyone the row already shows in the chosen list isn't sent, and the
// message says how many were already in it.
async function addToList(allRows) {
  let g = await pickListDialog();
  if (g === '__new') {
    g = await newListDialog();   // counts the new list in the views bar itself
    if (g && g.business_id && !await teamSeesDialog(g)) { flash(t('ct.made_empty', { name: g.name })); return 'cancel'; }
  }
  if (!g) return 'cancel';
  const fresh = notYetInList(allRows, g);
  if (!fresh) return;
  const { rows, alreadyLine } = fresh, ids = rows.map(r => r.id);
  const { data: n, error } = await sb.rpc('list_add', { p_list: g.id, p_ids: ids });
  if (error) { fail(error); return 'cancel'; }
  track('contacts_add_list', g.business_id ? 'business' : 'personal');
  if (!g.business_id) { flash([t('ct.added_to_list', { count: n ?? ids.length, name: g.name }), alreadyLine].filter(Boolean).join(' '), 'ok'); return; }
  // the database records only contacts with a name or an email; someone already on its list is still on it
  const offRows = rows.filter(r => r.kind === 'not_on_app'), members = rows.length - offRows.length;
  const offline = offRows.filter(r => (r.name || '').trim() || (r.email || '').trim()).length;
  const added = typeof n === 'number' ? n : members, skipped = members - added;
  // only people not on the app sent: no "Added 0" line, just where they are
  const lines = [members ? t('ct.added_to_list', { count: added, name: g.name }) : '', alreadyLine,
    offline ? t('ct.now_biz_contacts', { count: offline, name: g.owner }) : '',
    skipped > 0 ? t('ct.couldnt_add', { count: skipped }) : '',
    // ticket 17: the database never puts someone you've only saved in a business's list (unless they're linked to it
    // themselves). list_add only gives a number, so this says the rule, not who it applied to.
    skipped > 0 && rows.some(r => r.kind === 'on_app') ? t('skip.saved_only_list', { business: g.owner || t('skip.this_business') }) : ''].filter(Boolean);
  flash(lines.length ? lines.join(' ') : t('ct.added_to_list', { count: 0, name: g.name }), 'ok');
}

// Contacts is one area (8 Dec): People, Businesses, Lists, Web and Birthdays are views across the top, on the same
// segmented switch as everywhere else. Each view is its own function (contactsView, businessesView, listsTableView,
// contactsWebView, contactDatesView), so a later step can replace one without touching the others.
// Lists carries a count of every list you can use, personal and business; it fills in once known, and if the count
// can't be had the bar works without it.
// Each: [key, label, address if not the key].
// The Web view (['web', 'view.web']) is hidden for now (Tim, 21 Dec; dec-design 01): its addresses open People.
const CONTACT_VIEWS = [['', 'view.people'], ['businesses', 'view.businesses'], ['lists', 'view.lists'], ['dates', 'view.birthdays']];
let listCount = null;
const showListCount = (...nums) => [...nums, ...document.querySelectorAll('.seg.views [data-view="lists"] .num')]
  .forEach(n => { n.textContent = listCount == null ? '' : ' ' + listCount; });
// A count only, no rows: the database only lets you see lists you can use
const refreshListCount = () => sb.from('lists').select('id', { count: 'exact', head: true })
  .then(({ count, error }) => { if (!error && typeof count === 'number') listCount = count; }, () => {});
// After making or deleting a list: change the number at once, then check it with the database
function listCountChanged(by) {
  if (listCount != null) listCount = Math.max(0, listCount + by);
  showListCount(); refreshListCount().then(() => showListCount());
}
function contactsBar(current) {
  const n = h('span', { class: 'num', text: listCount == null ? '' : ' ' + listCount });
  refreshListCount().then(() => showListCount(n));
  return h('nav', { class: 'seg views', 'aria-label': t('contacts.heading') }, CONTACT_VIEWS.map(([key, label, at = key]) =>
    h('a', { href: '#/contacts' + (at ? '/' + at : ''), class: 'segbtn' + (current === key ? ' on' : ''), 'data-view': key || 'people', 'aria-current': current === key ? 'page' : null },
      h('span', { i18n: label }), key === 'lists' ? n : null)));
}

// The head shared by People, Lists and the web: title, + Add someone, + New list, a line on who's here, and the views bar
function contactsHead(view, onList) {
  return [pageHead('contacts.heading', h('a', { class: 'btn small ghost withicon', href: '#/person/new' }, icon('plus', 16), h('span', { i18n: 'offline.add_short' })),
      newListButton(onList || (g => flash(t('lists.made', { name: g.name }), 'ok')))),
    contactsBar(view),
    h('p', { class: 'hint' }, t(view === 'lists' ? 'lists.intro' : 'ct.intro') + ' ', h('a', { href: '#/help/connecting-following-and-introductions', i18n: 'common.how_it_works' }))];
}

// ---------- lists: making one, and the Lists view ----------
// The businesses you're on the team of (admin or team), A to Z: My businesses in the menu, and the owners a new list
// can have besides you. Each: id, name, handle, logo_path, role ('admin' or 'team').
// Each lookup is tried twice; null means it couldn't be checked, which is never the same as "no businesses".
async function myTeamBusinesses() {
  const twice = async make => { let r = await make(); if (r.error) { await new Promise(ok => setTimeout(ok, 1200)); r = await make(); } return r; };
  const { data: teams, error } = await twice(() => sb.from('business_members').select('business_id,role').eq('profile_id', me.id));
  if (error || !teams) { console.error(error); return null; }
  const ids = [...new Set(teams.map(x => x.business_id))];
  if (!ids.length) return [];
  const { data, error: e2 } = await twice(() => sb.from('businesses').select('id,name,handle,logo_path').in('id', ids));
  if (e2 || !data) { console.error(e2); return null; }
  const roleOf = {}; teams.forEach(x => { if (roleOf[x.business_id] !== 'admin') roleOf[x.business_id] = x.role; });
  return data.map(b => Object.assign({}, b, { role: roleOf[b.id] || 'team' })).sort((a, b) => (a.name || '').localeCompare(b.name || ''));
}
// "+ New event" and "+ New promo" for everyone (ticket 11). Events are run by a business, and so are promos, so the
// button finds which business: one you may use goes straight to its form; several, an app dialog asks which; none,
// it says why and offers to add one, then brings you back to the form for the business you made. Only admins post
// events (a team member who is admin of none is told so, with no detour); anyone on the team may write a promo.
// If your businesses can't be checked it says so with Try again, never that you have none.
// The way back (the detour) is remembered like the return after sign-in, under its own key, so a reload part way
// through keeps it: { kind, who, at }. It lives in sessionStorage, so it belongs to this tab and goes with it: another
// tab neither clears it nor uses it. It's used once, dropped when you leave the businesses area without making one,
// and ignored if it's over an hour old or someone else's, so it never takes over a later, unrelated business.
const DETOUR = 'fs_after_biz', DETOUR_AGE = 3600e3;
const dropDetour = () => { try { sessionStorage.removeItem(DETOUR); } catch (e) {} };
function peekDetour() {
  let d = null; try { d = JSON.parse(sessionStorage.getItem(DETOUR) || 'null'); } catch (e) { d = false; }   // malformed: dropped
  if (d === null) return null;
  if (!d || typeof d !== 'object' || !me || d.who !== me.id || !['event', 'promo'].includes(d.kind) || !(Date.now() - d.at < DETOUR_AGE)) { dropDetour(); return null; }
  return d;
}
// Where a business you just made sends you: the form the detour was for, else its dashboard
async function afterNewBusiness(handle) {
  const d = peekDetour(); dropDetour();
  if (d && d.kind === 'event') { track('biz_detour_done', 'event'); location.hash = '#/b/' + handle + '/new-event'; return; }
  if (d && d.kind === 'promo') {
    track('biz_detour_done', 'promo');
    const { data: nb } = await readTwice(() => sb.from('businesses').select('id,handle').eq('handle', handle).maybeSingle());
    if (nb && nb.id && await startPromo(nb)) return;   // startPromo says so itself when the draft can't be made
    if (!(nb && nb.id)) flash(t('common.error'), 'bad');
    location.hash = '#/b/' + handle + '/promos'; return;   // New promo is there
  }
  location.hash = '#/b/' + handle + '/manage';
}
function startButton(kind) {
  let open = false;
  const label = kind === 'event' ? 'events.new' : 'wedit.new';
  return h('button', { type: 'button', class: 'btn small withicon startbiz', 'data-kind': kind, onclick: async () => {
    if (open) return; open = true;
    try { await startForBusiness(kind); } finally { open = false; }
  } }, icon('plus', 16), h('span', { i18n: label }));
}
async function startForBusiness(kind) {
  const isEvent = kind === 'event', title = t(isEvent ? 'events.new' : 'wedit.new');
  const say = key => h('p', { class: 'typed', text: key });
  let teams = await myTeamBusinesses();
  if (teams === null) {
    const ok = await appDialog({ title, body: say(t('events.biz_check_failed')), ok: t('common.try_again'), cls: 'startbiz startfailed',
      submit: async () => { teams = await myTeamBusinesses(); return teams === null ? 'events.biz_check_failed_again' : true; } });
    if (!ok) return;
  }
  const can = isEvent ? teams.filter(b => b.role === 'admin') : teams;
  const go = b => isEvent ? (location.hash = '#/b/' + b.handle + '/new-event') : startPromo(b);
  if (can.length === 1) return go(can[0]);
  if (can.length > 1) {
    let chosen = null;
    const radios = can.map((b, i) => h('input', { type: 'radio', name: 'sb-biz', value: b.id, checked: i === 0 }));
    const box = h('fieldset', { class: 'pk-list' }, h('legend', { class: 'sr', text: t(isEvent ? 'events.post_which' : 'wedit.promo_which') }),
      ...can.map((b, i) => h('label', { class: 'owneropt' }, radios[i], h('span', {}, h('strong', { text: b.name }), h('span', { class: 'hint', text: '@' + b.handle })))));
    const ok = await appDialog({ title: t(isEvent ? 'events.post_which' : 'wedit.promo_which'), body: box, ok: t('lists.next'), cls: 'pickone startbiz',
      submit: () => { const r = radios.find(x => x.checked); chosen = r && can.find(b => b.id === r.value); return chosen ? true : null; } });
    if (ok && chosen) return go(chosen);
    return;
  }
  if (teams.length) {   // events only: on a team, admin of none
    await appDialog({ title, cancel: false, ok: t('common.close'), cls: 'startbiz startadmin',
      body: say(teams.length === 1 ? t('events.admin_posts_one', { name: teams[0].name }) : t('events.admin_posts')) });
    return;
  }
  const ok = await appDialog({ title, body: say(t(isEvent ? 'events.no_biz' : 'wedit.no_biz')), ok: t('nav.add_business'), cls: 'startbiz startnone' });
  if (!ok) return;
  try { sessionStorage.setItem(DETOUR, JSON.stringify({ kind, who: me.id, at: Date.now() })); } catch (e) {}
  track('biz_detour', kind);
  location.hash = ADD_BIZ;
}

// A list's page goes by its id alone, so it works for any owner (old addresses with the owner in redirect here)
const listHref = g => '#/contacts/list/' + g.id;
// The lists a contacts row (or the facets) names
const listsOf = x => x.lists || [];

// Making a list (ticket 06): an app dialog, never a browser pop-up. Step 1 is the name. Step 2, only for someone on a
// business's team, is whose it is, with "Just me" first and chosen. The owner is fixed once the list is made, so it's
// asked here and nowhere else. The database records who made it (list_save). Resolves with the new list
// { id, name, business_id, owner } or null if cancelled, so a picker (Add to a list, ticket 08) can call it and use
// the list straight away. The Lists count in the views bar goes up at once.
// If your businesses can't be checked, nothing is saved (it might belong to a business): the dialog says so and
// checks again when you go on.
// With `business` ({ id, name }: from Business contacts, ticket 12) the owner is that business: no step 2, and step 1
// says whose it will be.
async function newListDialog({ business } = {}) {
  let teams = business ? [business] : await myTeamBusinesses();
  let made = null, owners = [], radios = [], ui = null, step = 1;
  const name = h('input', { type: 'text', maxlength: 80, autocomplete: 'off' });
  const step1 = h('div', { class: 'ng-step' }, field('lists.name_label', name),
    business ? h('p', { class: 'hint ng-ownedby', text: t('bizc.new_list_owner', { name: business.name }) }) : null);
  const step2 = h('fieldset', { class: 'ng-step ng-owners', hidden: true });
  const fillOwners = () => {
    owners = [{ id: '', label: t('lists.owner_me'), hint: t('lists.owner_me_hint') },
      ...(teams || []).map(b => ({ id: b.id, label: b.name, hint: t('lists.owner_biz_hint') }))];
    radios = owners.map((o, i) => h('input', { type: 'radio', name: 'ng-owner', value: o.id, checked: i === 0 }));
    step2.replaceChildren(h('legend', { i18n: 'lists.whose' }),
      ...owners.map((o, i) => h('label', { class: 'owneropt' }, radios[i], h('span', {}, h('strong', { text: o.label }), h('span', { class: 'hint', text: o.hint })))),
      h('p', { class: 'hint', i18n: 'lists.owner_fixed' }));
  };
  fillOwners();
  const asks = () => !business && !!(teams && teams.length);   // step 2 only for someone on a business's team
  const show = n => {
    step = n; step1.hidden = n !== 1; step2.hidden = n !== 2; back.hidden = n !== 2; ui.say(null);
    ui.ok.textContent = t(n === 2 || (teams && !asks()) ? 'lists.make' : 'lists.next');
    (n === 1 ? name : radios.find(r => r.checked)).focus();
  };
  const back = h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.back', hidden: true, onclick: () => { if (!ui.busy()) show(1); } });
  // OK runs one step at a time; while it runs, a second OK, Cancel and Escape do nothing (appDialog), so a list that
  // is being saved is always handed back
  const submit = async () => {
    const nm = name.value.trim();
    if (!nm) { show(1); return 'lists.name_needed'; }
    if (teams === null) {   // couldn't check your businesses yet: check again before going on
      teams = await myTeamBusinesses();
      if (teams === null) return 'lists.teams_failed';
      fillOwners();
    }
    if (asks() && step !== 2) { show(2); return null; }
    const biz = business ? business.id : (radios.find(r => r.checked) || {}).value || null;
    const { data: id, error } = await sb.rpc('list_save', { p_id: null, p_name: nm, p_business: biz });
    if (error || !id) { console.error(error); return 'common.error'; }
    track('list_new', biz ? 'business' : 'personal');
    made = { id, name: nm, business_id: biz, owner: biz ? owners.find(o => o.id === biz).label : t('lists.owner_me') };
    listCountChanged(1);
    return true;
  };
  const ok = await appDialog({ title: t('lists.new'), body: [step1, step2], ok: t('lists.next'), cls: 'newlist', buttons: [back], submit,
    opened: x => { ui = x; show(1); if (teams === null) ui.say('lists.teams_failed'); } });
  return ok ? made : null;
}

// The "+ New list" button: opens the dialog, then hands the new list to `then`. Focus comes back to the button
// (it isn't disabled while open, which would drop focus; a second click while open does nothing).
function newListButton(then) {
  let open = false;
  return h('button', { type: 'button', class: 'btn small ghost withicon ng-open', onclick: async e => {
    const btn = e.currentTarget; if (open) return; open = true;
    let g = null;
    try { g = await newListDialog(); } finally { open = false; }
    if (btn.isConnected) btn.focus();
    if (g && then) then(g);
  } }, icon('plus', 16), h('span', { i18n: 'lists.new' }));
}

// The Lists view (ticket 06): every list you can use, personal and business together, in the shared table, with
// Name, Owner ("Just me" or the business), People and Last invited (ticket 09: the latest invite to an event or a board
// made with the list, or a dash; blank while the database doesn't say). A name opens the list. The owner is shown,
// never offered to change.
// A failed load never looks like "no lists": what loaded is shown, with a line and Try again for the rest. The empty
// state shows only when every load worked and found nothing.
// With `owner` (a business's id, from its dashboard: #/contacts/lists/of/<id>), only that business's lists, with a
// line saying so and a link to all of them.
async function listsTableView(focusNew, owner) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const made = g => { flash(t('lists.made', { name: g.name }), 'ok'); nav.run(() => listsTableView(true, owner), 'again'); };
  const done = section => {
    if (page(section) && focusNew) { const b = document.querySelector('main .pagehead .ng-open'); if (b) b.focus(); }
  };
  const retryLine = key => h('div', { class: 'listsfailed', role: 'alert' }, h('p', { class: 'typed', i18n: key }),
    h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => listsTableView(false, owner)) }));
  const { lists: every, teams, failed } = await loadLists();
  let ownerName = null;
  if (owner) {
    const biz = (teams || []).find(x => x.id === owner);
    if (teams && !biz) { nav.swap('#/contacts/lists'); return; }   // not one of yours: all your lists
    ownerName = biz ? biz.name : null;
  }
  const all = owner ? every.filter(g => g.business_id === owner) : every;
  const ofLine = ownerName ? h('p', { class: 'hint listsof' }, t('lists.only_of', { name: ownerName }) + ' ', h('a', { href: '#/contacts/lists', i18n: 'lists.show_all' })) : null;
  if (!all.length) {
    return done(h('section', { class: 'card pinned lists' }, ...contactsHead('lists', made), ofLine,
      failed ? retryLine(every.length ? 'lists.some_failed' : 'lists.load_failed')
        : h('div', { class: 'listsempty' }, h('p', { class: 'typed', text: ownerName ? t('lists.none_of', { name: ownerName }) : t('lists.empty') }), newListButton(made))));
  }
  const by = { name: g => g.name.toLowerCase(), owner: g => g.owner.toLowerCase(), people: g => g.count, last: g => g.last || '' };
  const table = dataTable({
    id: 'lists', user: me.id, prefsId: 'groups',   // column choices on this device are kept under the table's old name
    searchLabel: t('lists.search_lists'),
    columns: [
      { key: 'name', label: t('lists.col_name'), always: true, sort: 'name', cell: g => h('a', { href: listHref(g) }, h('strong', { text: g.name })) },
      { key: 'owner', label: t('lists.col_owner'), sort: 'owner', cell: g => g.owner },
      { key: 'people', label: t('lists.col_people'), sort: 'people', dir: 'desc', cell: g => String(g.count) },
      { key: 'last', label: t('lists.col_last_invited'), sort: 'last', dir: 'desc', cell: g => g.last === undefined ? '' : g.last ? dayOf(g.last) : '—' }],
    sort: { key: 'name', dir: 'asc' },
    rowName: g => g.name,
    phone: g => h('span', { class: 'hint g-sub', text: [g.owner, t('lists.n_people', { count: g.count }), g.last ? t('lists.last_invited_on', { date: dayOf(g.last) }) : null].filter(Boolean).join(' · ') }),
    empty: () => t('lists.no_match'),
    fetch: async s => {
      const words = (s.q || '').toLowerCase().split(/\s+/).filter(Boolean);
      const key = by[s.sort] || by.name, dir = s.dir === 'desc' ? -1 : 1;
      const rows = all.filter(g => words.every(w => (g.name + ' ' + g.owner).toLowerCase().includes(w)))
        .sort((a, b) => { const x = key(a), y = key(b); return ((x < y ? -1 : x > y ? 1 : 0) * dir) || a.name.localeCompare(b.name); });
      return { total: rows.length, rows: rows.slice(s.offset, s.offset + s.limit) };
    }
  });
  done(h('section', { class: 'card pinned lists' }, ...contactsHead('lists', made), ofLine, failed ? retryLine('lists.some_failed') : null, table));
}

// ---------- a list's own page (ticket 07) ----------
// Its name, its owner and its people, in the same table as Contacts. Rename and Delete sit in the head; Take out,
// Invite to an event and Invite to a board act on the people you tick. An invite button is left out when there's
// nothing to invite to (if that couldn't be checked, it stays, and its dialog checks again).
// A business list shows everyone in it, including people a colleague added who aren't your contacts, so the people
// are read from the list itself (the database lets you read a list's members only if you can edit the list), not
// from your own contacts. A failed load never looks like an empty list: it says so, with Try again.
async function readTwice(make) {
  let r = await make();
  if (r.error) { await new Promise(ok => setTimeout(ok, 1200)); r = await make(); }
  return r;
}
const inChunks = (ids, n = 100) => { const out = []; for (let i = 0; i < ids.length; i += n) out.push(ids.slice(i, i + n)); return out; };
// Everyone in a list, as rows for the table, or null if any part couldn't be loaded
async function listPeople(gid, biz) {
  const gm = await readTwice(() => sb.from('list_members').select('profile_id,offline_id').eq('list_id', gid));
  if (gm.error || !gm.data) { console.error(gm.error); return null; }
  const pids = [...new Set(gm.data.map(x => x.profile_id).filter(Boolean))], oids = [...new Set(gm.data.map(x => x.offline_id).filter(Boolean))];
  const [profs, conns, offs] = await Promise.all([
    Promise.all(inChunks(pids).map(c => readTwice(() => sb.from('profiles').select('id,handle,first_name,last_name,roles,city,company,avatar_path').in('id', c)))),
    Promise.all(inChunks(pids).flatMap(c => [
      readTwice(() => sb.from('connections').select('requester,addressee').eq('status', 'accepted').eq('requester', me.id).in('addressee', c)),
      readTwice(() => sb.from('connections').select('requester,addressee').eq('status', 'accepted').eq('addressee', me.id).in('requester', c))])),
    Promise.all(inChunks(oids).map(c => readTwice(() => sb.from('offline_contacts').select('id,name,roles,company,email').in('id', c))))]);
  const bad = [...profs, ...conns, ...offs].find(r => r.error || !r.data);
  if (bad) { console.error(bad.error); return null; }
  const linked = new Set(conns.flatMap(r => r.data.map(c => c.requester === me.id ? c.addressee : c.requester)));
  // Someone in the list who deleted their account (ticket 29) can't be read: they stay, by the name you (or, in a
  // business's list, the business) knew them by, marked no longer on the app. Someone hidden for 30 days stays out.
  const seenIds = new Set(profs.flatMap(r => r.data.map(p => p.id)));
  // someone you can't read in full (not listed, not connected: ticket 32) is still in the list, by name and picture
  const named = Object.values(await namesFor(pids.filter(id => !seenIds.has(id))));
  named.forEach(p => seenIds.add(p.id));
  const unread = pids.filter(id => !seenIds.has(id));
  let gone = [];
  if (unread.length) {
    const fm = await readTwice(() => sb.rpc('former_members', { p_ids: unread }));
    const ids = fm.error ? [] : (fm.data || []).map(x => typeof x === 'string' ? x : x.former_members || x.id).filter(Boolean);
    if (ids.length) {
      const kept = await readTwice(() => sb.from('former_contacts').select('member,name,owner,business_id').in('member', ids));
      const nameOf = id => ((kept.data || []).find(k => k.member === id && (biz ? k.business_id === biz : k.owner === me.id)) || {}).name || '';
      gone = ids.map(id => ({ id, kind: 'not_on_app', no_longer_on_app: true, name: nameOf(id), roles: null, city: null, company: null, has_email: false }));
    }
  }
  return profs.flatMap(r => r.data).concat(named).map(p => ({ id: p.id, kind: linked.has(p.id) ? 'connected' : 'on_app', handle: p.handle, first_name: p.first_name,
      last_name: p.last_name, name: fullName(p), roles: p.roles || null, city: p.city || null, company: p.company || null, avatar_path: p.avatar_path || null }))
    .concat(offs.flatMap(r => r.data).map(o => ({ id: o.id, kind: 'not_on_app', name: o.name || '', roles: o.roles || null, city: null,
      company: o.company || null, has_email: !!(o.email || '').trim() }))).concat(gone);
}

// The Invite to an event dialog: one of your upcoming events, and a message that starts with Tim's wording. Each
// guest gets it as a personal invite. Give `listId` when the whole list is invited, so the invite records the list.
// Resolves with how many were invited, or 'cancel' when nothing was sent (a bulk bar then keeps the selection).
// `known` (Business contacts): people picked who the screen already knows won't be invited, as { stopped, unavailable }
// counts: said in the dialog before sending, and added to what the database skipped afterwards. Never named.
// `business` (Business contacts): its name, for those lines.
// People and a list's page: ticked rows the action doesn't apply to (someone not on the app with no email for an
// event; anyone not on the app for a board), counted under `reason` so the dialog and the message say so, never who
const leftOut = (rows, picked, reason) => ({ [reason]: Math.max(0, (picked || rows).length - rows.length) });
async function inviteToEventDialog({ events, bizId, listId, listName, ids, returnTo, known, business }) {
  let list = events;
  const pick = h('select', {});
  const fill = () => pick.replaceChildren(...(list || []).map(e => h('option', { value: e.id, text: titleOf(e) + ' · ' + formatDate(e.starts_at, e.timezone) })));
  const msg = h('textarea', { rows: 3, maxlength: 1000 });
  msg.value = INVITE_MSG();
  const evBox = field('lists.invite_which', pick), status = h('p', { class: 'hint' });
  const show = () => { const some = !!(list && list.length); evBox.hidden = !some; status.hidden = some; status.textContent = t(list ? 'lists.invite_no_events' : 'list.events_failed'); };
  fill(); show();
  const before = known ? skipAheadLines(known, business) : [];
  let n = null;
  const ok = await appDialog({
    title: listId ? t('lists.invite_list', { name: listName }) : t('lists.invite_selected'),
    body: [before.length ? h('p', { class: 'hint skipahead', text: before.join(' ') }) : null, evBox, status,
      field('lists.invite_message', msg, 'lists.invite_message_hint')].filter(Boolean), ok: t('lists.invite_send'), cls: 'inviteev', returnTo,
    submit: async () => {
      if (!list) { list = await invitableEvents(bizId); fill(); show(); return null; }
      if (!pick.value) return 'lists.invite_pick_first';
      const { data, error } = await inviteToEvent({ p_event: pick.value, p_list: listId || null, p_ids: listId ? null : ids, p_message: msg.value });
      if (error) { console.error(error); return 'common.error'; }
      n = data.invited;
      track('invite_sent', pick.value);
      flashInvited(data, { business: business || await eventBusinessName(pick.value, list), extra: known });
      return true;
    } });
  return ok ? n : 'cancel';
}

async function listPageView(gid) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const back = backLink('#/contacts/lists', t('view.lists'));
  const retryLine = () => h('div', { class: 'listsfailed', role: 'alert' }, h('p', { class: 'typed', i18n: 'list.load_failed' }),
    h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => listPageView(gid)) }));
  const valid = /^[0-9a-f-]{36}$/i.test(gid || '');
  const gr = valid ? await readTwice(() => sb.from('lists').select('id,name,business_id,owner').eq('id', gid).maybeSingle()) : { data: null };
  if (gr.error) { console.error(gr.error); return page(back, h('section', { class: 'card pinned listpage' }, retryLine())); }
  if (!gr.data) {   // deleted, or not a list you can use
    return page(back, h('section', { class: 'card pinned listpage' }, h('p', { class: 'typed', i18n: 'list.gone' }),
      h('p', {}, h('a', { href: '#/contacts/lists', i18n: 'list.to_lists' }))));
  }
  const g = gr.data;
  const [people, biz, events, boards] = await Promise.all([listPeople(g.id, g.business_id || null),
    g.business_id ? readTwice(() => sb.from('businesses').select('id,name').eq('id', g.business_id).maybeSingle()) : null,
    invitableEvents(g.business_id || undefined), boardsIModerate()]);
  let all = people || [];
  const ownerName = g.business_id ? ((biz && biz.data && biz.data.name) || '—') : t('lists.owner_me');

  const title = h('h1', { text: g.name, tabindex: '-1' });
  const countText = h('span', {});
  const drawCount = () => { countText.textContent = people ? ' · ' + t('lists.n_people', { count: all.length }) : ''; };
  drawCount();
  const rename = () => {
    const name = h('input', { type: 'text', maxlength: 80, autocomplete: 'off', value: g.name });
    return appDialog({ title: t('list.rename_title'), body: field('lists.name_label', name), ok: t('common.save'),
      submit: async () => {
        const nm = name.value.trim();
        if (!nm) return 'lists.name_needed';
        if (nm === g.name) return true;
        const { error } = await sb.rpc('list_save', { p_id: g.id, p_name: nm, p_business: g.business_id || null });
        if (error) { console.error(error); return 'common.error'; }
        g.name = nm; title.textContent = nm; track('list_rename'); flash(t('common.saved'), 'ok');
        return true;
      } });
  };
  const drop = async () => {
    const done = await appDialog({ title: t('lists.delete'), body: h('p', { text: t(g.business_id ? 'list.delete_biz' : 'lists.delete_confirm', { name: g.name }) }), ok: t('lists.delete'), danger: true,
      submit: async () => {
        const { error } = await sb.rpc('list_drop', { p_id: g.id });
        if (error) { console.error(error); return 'common.error'; }
        return true;
      } });
    if (!done) return;
    track('list_delete'); listCountChanged(-1); flash(t('list.deleted', { name: g.name }), 'ok');
    location.hash = '#/contacts/lists';
  };
  const head = [h('div', { class: 'pagehead' }, title, h('div', { class: 'actions' },
      h('button', { type: 'button', class: 'btn small ghost g-rename', i18n: 'lists.rename', onclick: rename }),
      h('button', { type: 'button', class: 'btn small danger g-delete', i18n: 'lists.delete', onclick: drop }))),
    h('p', { class: 'hint g-owner' }, h('span', { text: t('list.owner', { name: ownerName }) }), countText),
    g.business_id ? h('p', { class: 'hint', i18n: 'lists.owner_biz_hint' }) : null];
  if (!people) return page(back, h('section', { class: 'card pinned listpage' }, ...head, retryLine()));

  // Whole list or some of it: when everyone in the list who can get it is ticked, the list itself is invited, so
  // the invite records which list it came through.
  const whole = (rows, can) => rows.length === all.filter(can).length;
  const canEvent = r => r.kind !== 'not_on_app' || !!r.has_email, canBoard = r => r.kind !== 'not_on_app';
  const takeOut = async rows => {
    const ids = rows.map(r => r.id);
    const done = await appDialog({ title: t('list.take_out_title', { count: ids.length, name: g.name }), body: h('p', { class: 'hint', i18n: 'list.take_out_body' }),
      ok: t('list.take_out'), returnTo: () => title,
      submit: async () => {
        const { error } = await sb.rpc('list_remove', { p_list: g.id, p_ids: ids });
        if (error) { console.error(error); return 'common.error'; }
        return true;
      } });
    if (!done) return 'cancel';
    all = all.filter(r => !ids.includes(r.id)); drawCount();
    track('list_remove', String(ids.length)); flash(t('list.taken_out', { count: ids.length }), 'ok');
  };
  const bulk = [{ key: 'takeout', label: () => t('list.take_out'), run: takeOut }];
  if (events === null || events.length) bulk.push({ key: 'invite', label: () => t('lists.invite'), applies: canEvent,
    run: (rows, picked) => inviteToEventDialog({ events, bizId: g.business_id || undefined, listId: whole(rows, canEvent) ? g.id : null, listName: g.name, ids: rows.map(r => r.id),
      known: leftOut(rows, picked, 'no_email'), returnTo: () => title }) });
  if (boards === null || boards.length) bulk.push({ key: 'board', label: () => t('lists.to_board'), applies: canBoard,
    run: (rows, picked) => inviteToBoardDialog({ boards, listId: whole(rows, canBoard) ? g.id : null, listName: g.name, ids: rows.map(r => r.id),
      known: leftOut(rows, picked, 'board_off_app'), returnTo: () => title }) });

  const nameCell = r => h('span', { class: 'ct-name' }, avatar(r.kind === 'not_on_app' ? { name: r.name } : r),
    h('span', { class: 'ct-who' },
      h('a', { href: contactHref(r) }, h('strong', { text: contactName(r) })), noLongerPill(r),
      h('span', { class: 'sub hint', text: [r.roles, r.company].filter(Boolean).join(' · ') }),
      r.kind === 'not_on_app' && !noLonger(r) ? h('span', { class: 'sub hint invitehow' + (r.has_email ? '' : ' warn'), i18n: r.has_email ? 'lists.email_only' : 'lists.no_email' }) : null));
  const order = { connected: 1, on_app: 2, not_on_app: 3 };
  const by = { name: r => r.name.toLowerCase(), kind: r => order[r.kind], role: r => (r.roles || '').toLowerCase(), city: r => (r.city || '').toLowerCase() };
  const table = dataTable({
    id: 'list', user: me.id, prefsId: 'group',   // column choices on this device are kept under the table's old name
    pageSize: Math.max(50, all.length),
    searchLabel: t('list.search'),
    columns: [
      { key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: nameCell },
      { key: 'kind', label: t('ct.col_kind'), sort: 'kind', cell: r => kindCell(r.kind, noLonger(r)) },
      { key: 'role', label: t('ct.col_role'), sort: 'role', cell: r => r.roles || '—' },
      { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' }],
    sort: { key: 'name', dir: 'asc' },
    rowName: r => r.name,
    phone: r => h('span', { class: 'ct-side' }, kindCell(r.kind, noLonger(r)), h('span', { class: 'hint', text: r.city || '' })),
    bulk,
    empty: s => s.q ? t('list.none_match') : t('lists.list_empty'),
    fetch: async s => {
      const words = (s.q || '').toLowerCase().split(/\s+/).filter(Boolean);
      const key = by[s.sort] || by.name, dir = s.dir === 'desc' ? -1 : 1;
      const rows = all.filter(r => words.every(w => [r.name, r.roles, r.company, r.city].join(' ').toLowerCase().includes(w)))
        .sort((a, b) => { const x = key(a), y = key(b); return ((x < y ? -1 : x > y ? 1 : 0) * dir) || a.name.localeCompare(b.name); });
      return { total: rows.length, rows: rows.slice(s.offset, s.offset + s.limit) };
    }
  });
  page(back, h('section', { class: 'card pinned listpage' }, ...head, table,
    all.length ? null : h('p', { class: 'hint g-howto' }, t('list.how_to_add') + ' ', h('a', { href: '#/contacts', i18n: 'view.people' }))));
}

// What an introduction offers: Connect; or, for someone you've blocked, a line only you see and Unblock in its place.
// blocked: null when that isn't known, and then only Open, to their page, which checks
function introActs(i, blocked) {
  const p = i.other, name = callName(p), by = i.by && i.by.id ? callName(i.by) : null, box = h('div', { class: 'reqacts introacts' });
  const put = (...kids) => { box.replaceChildren(...kids); land(box.querySelector('[role=status]')); };
  const btns = (...b) => h('div', { class: 'btns' }, b);
  const connect = drawn => h('button', { type: 'button', class: 'btn small' + (drawn ? ' withicon' : ''), onclick: once(async btn => {
    const got = await askToConnect(p.id, name, { box: true, look: async () => { const now = await blocksNow(); if (box.isConnected && now && now.has(p.id)) put(...shut(true)); } });
    if (got === 'unavailable') put(unavailableBox(name)); else if (got && got.until) put(...waitBox(name, got).filter(Boolean)); else if (got) { const undo = box.querySelector('.saybox'); if (undo) undo.remove(); saidInstead(btn, 'chip', got); } }) }, drawn ? [icon('sax', 16), h('span', { i18n: 'contacts.connect' })] : t('contacts.connect'));
  const shut = live => [sayBox(t('block.you_blocked', { name }), t(by ? 'block.only_you' : 'block.only_you_one', { by, name }), { live }),
    btns(h('button', { type: 'button', class: 'btn small ghost', text: t('block.unblock_name', { name }), onclick: once(async () => { if (await setBlock(p.id, name, false, box)) put(...open()); }) }))];
  const open = () => [sayBox(t('block.unblocked'), t('block.unblocked_body', { name }), { live: true,
    kids: btns(h('button', { type: 'button', class: 'btn small ghost', i18n: 'block.undo', onclick: once(async b => { if (await setBlock(p.id, name, true, boxOf(b))) put(...shut(true)); }) })) }), btns(connect(true))];
  box.append(...(blocked === null ? [btns(openPerson(p))] : blocked ? shut(false) : [btns(connect())]));
  return box;
}

// People you've blocked (new-look 58 part 2), from Contacts' filters and from Settings. Unblock turns the row into
// Undo, which blocks again without asking; the row goes the next time the page is opened.
// from: where the link was, so Back goes there: 'settings', or the id of the person just blocked. Their name is in the list;
// without it (it couldn't be read, or they've been unblocked since) the link says Back.
async function blockedView(from) {
  const nav = here(), { page } = nav;
  let back = from === 'settings' ? backLink('#/settings', t('nav.settings')) : isUuid(from) ? backLink('#/m/' + from, t('common.back')) : backLink('#/contacts', t('contacts.heading'));
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const blocks = await blocksNow();
  if (!blocks) return page(back, loadFailedCard(() => nav.run(() => blockedView(from))));
  const rows = [...blocks.values()];
  if (blocks.has(from)) back = backLink('#/m/' + from, blocks.get(from).name);
  // what they do, for those whose profile you can read; the list stands without it
  const got = await Promise.all(inChunks(rows.map(b => b.id)).map(ids => read(s => sb.from('profiles').select('id,roles,company').in('id', ids).abortSignal(s))));
  const does = new Map(got.flatMap(r => r.data || []).map(p => [p.id, [p.roles, p.company].filter(Boolean).join(' · ')]));
  const row = b => {
    const name = callName(b), said = h('div', {}), btn = h('button', { type: 'button', class: 'btn small ghost' });
    let on = true;
    const draw = () => {
      said.replaceChildren(...(on ? [does.get(b.id) ? h('span', { class: 'hint', text: does.get(b.id) }) : null, h('span', { class: 'hint', text: t('block.on', { date: dayMonth(b.blocked_at) }) })]
        : [h('span', { class: 'hint', role: 'status', text: t('block.unblocked_row', { name }) })]));
      btn.textContent = t(on ? 'block.unblock' : 'block.undo'); btn.setAttribute('aria-label', btn.textContent + ' · ' + b.name);
    };
    btn.onclick = once(async () => { if (await setBlock(b.id, name, !on, said)) { on = !on; if (on) b.blocked_at = new Date().toISOString(); draw(); } land(btn); });
    draw();
    return h('li', {}, avatar(b), h('div', {}, h('strong', { text: b.name }), said), btn);
  };
  page(back, h('section', { class: 'card pinned blockslist' }, h('h1', { i18n: 'block.list' }), h('p', { i18n: rows.length ? 'block.list_body' : 'block.list_none' }),
    rows.length ? h('ul', { class: 'plain' }, rows.map(row)) : null));
}

async function contactsView(kindArg) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const uid = me.id;
  // Whether there's an event or a board to invite people to: asked now, but the page doesn't wait for the answers
  const eventsAsk = kindArg === 'everyone' ? null : invitableEvents(), boardsAsk = kindArg === 'everyone' ? null : boardsIModerate();
  // Small, always-short lists first: requests waiting for you (with the sender's message, ticket 16) and introductions.
  const [reqs, { data: intros }, blocks] = await Promise.all([requestsForMe(), sb.rpc('intros_for_me'), blocksSoon()]);
  if (reqs.error) return fail(reqs.error);
  let table = null, everyone = null;   // everyone: the directory's table, when that's the one shown
  const reqList = reqs.received.filter(p => p && (p.handle || p.id)).map(p => requestRow(nav, p, () => table || everyone));
  const introsForMe = (intros || []).map(i => h('li', { class: 'result withpic' }, avatar(i.other), h('div', {},
    h('span', { text: t('net.x_introduced_you_to', { name: i.by && i.by.id ? fullName(i.by) : '—' }) + ' ' }), h('a', { href: memberHref(i.other) }, h('strong', { text: fullName(i.other) })),
    i.note ? h('div', { class: 'hint', text: '“' + i.note + '”' }) : null, introActs(i, blocks && blocks.has(i.other.id)))));
  const waiting = [reqList.length ? h('div', {}, h('h2', { i18n: 'contacts.incoming' }), h('ul', { class: 'plain' }, reqList)) : null,
    introsForMe.length ? h('div', {}, h('h2', { i18n: 'net.intros_for_you' }), h('ul', { class: 'plain' }, introsForMe)) : null];
  // the requests came back after the member left the directory: draw nothing
  if (kindArg === 'everyone') return location.hash.split('?')[0] === '#/contacts/everyone' ? nav.run(() => directoryView(waiting, reqs.requests, x => { everyone = x; })) : undefined;

  // Other members you could connect with or save: shown under your own contacts while you search.
  const others = h('div', { class: 'found' });
  let lastQ = '';
  const findOthers = async q => {
    others.replaceChildren();
    if (q.length < 2) return;
    const blocksAsk = blocksSoon(), { data, error } = await sb.rpc('find_member', { q }); if (error) return fail(error);
    if (q !== lastQ) return;
    const rows = data || [], ids = rows.map(p => p.id);
    const [{ data: out }, { data: inn }, blocked] = ids.length ? await Promise.all([
      sb.from('connections').select('addressee,status').eq('requester', uid).in('addressee', ids),
      sb.from('connections').select('requester,status').eq('addressee', uid).in('requester', ids),
      blocksAsk]) : [{ data: [] }, { data: [] }];
    if (q !== lastQ) return;
    // someone who asked you is Connect too: pressing it connects you, whether or not you'd pressed Not now
    const status = Object.fromEntries([...(out || []).map(c => [c.addressee, c.status]), ...(inn || []).filter(c => c.status === 'accepted').map(c => [c.requester, c.status])]);
    const fresh = rows.filter(p => status[p.id] !== 'accepted');
    others.append(h('h2', { i18n: 'contacts.other_members' }));
    if (!fresh.length) { others.append(h('p', { class: 'hint', text: t(/@.+\./.test(q) ? 'contacts.no_email_match' : 'contacts.no_match') })); return; }
    others.append(h('ul', { class: 'plain' }, fresh.map(p => h('li', { class: 'result withpic' }, avatar(p), h('div', {},
      h('a', { href: '#/m/' + p.handle }, h('strong', { text: fullName(p) })), p.aka ? h('span', { class: 'hint', text: ' (' + p.aka + ')' }) : null,
      h('div', { class: 'hint', text: ['@' + p.handle, p.company, p.roles, p.city].filter(Boolean).join(' · ') }),
      !blocked || blocked.has(p.id) ? h('div', { class: 'btns' }, blocked ? blockedPill() : null, openPerson(p)) :   // not known: their page checks
      h('div', { class: 'btns' },
        status[p.id] ? h('span', { class: 'hint', i18n: 'contacts.requested' }) :
          h('button', { class: 'btn small', i18n: 'contacts.connect', onclick: once(async btn => {
            const got = await askToConnect(p.id, callName(p), { look: async () => { if (q !== lastQ) return; await findOthers(q); land(firstIn(others)); } });
            const save = btn.parentNode && btn.parentNode.querySelector('.savecontact');
            if (got === 'unavailable' && save) save.remove();   // it could only say no
            if (got) { saidInstead(btn, 'hint', got, callName(p)); if (table && got !== 'unavailable') table.reload(); } }) }),
        h('button', { class: 'btn small ghost savecontact', i18n: 'member.save', onclick: once(async btn => {
          const { data, error } = await sb.rpc('contact_save', { p_member: p.id, p_source: 'search', p_event: null });
          if (error) return fail(error);
          if (data === false) return saidInstead(btn, 'hint', 'not_saved', callName(p));
          track('contact_save', 'search'); saidInstead(btn, 'hint', 'saved'); if (table) table.reload(); }) })))))));
  };

  const nameCell = r => h('span', { class: 'ct-name' }, avatar(r.kind === 'not_on_app' ? { name: r.name } : r),
    h('span', { class: 'ct-who' },
      h('a', { href: contactHref(r) }, h('strong', { text: contactName(r) })), noLongerPill(r),
      r.request ? h('span', { class: 'pill small', i18n: r.request === 'received' ? 'ct.request_received' : 'contacts.requested' }) : null,
      h('span', { class: 'sub hint', text: [r.roles, r.business].filter(Boolean).join(' · ') })));
  const columns = [
    { key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: nameCell },
    { key: 'kind', label: t('ct.col_kind'), sort: 'kind', cell: r => kindCell(r.kind, noLonger(r)) },
    { key: 'role', label: t('ct.col_role'), sort: 'role', cell: r => r.roles || '—' },
    { key: 'business', label: t('ct.col_business'), sort: 'business', cell: r => r.business_handle ? h('a', { href: '#/b/' + encodeURIComponent(r.business_handle), text: r.business }) : (r.business || '—') },
    { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' },
    { key: 'email', label: t('ct.col_email'), cell: r => r.email ? h('a', { href: 'mailto:' + r.email, text: r.email }) : r.email_hidden ? h('span', { class: 'hint', i18n: 'ct.email_hidden' }) : '—' },
    // the column's key stays `groups`: members' saved column choices (shown, order, width) name it
    { key: 'groups', label: t('ct.col_lists'), cell: r => listsOf(r).length ? h('span', { class: 'pills' }, listsOf(r).map(g => h('a', { class: 'pill small listpill', href: listHref(g), text: g.name }))) : '—' },
    { key: 'how_met', label: t('ct.col_how_met'), hidden: true, cell: r => r.how_met || ((r.met || []).length ? r.met.map(m => m.kind === 'event' ? titleOf(m) || t('notes.an_event') : m.title).join(', ') : '—') },
    { key: 'phone', label: t('ct.col_phone'), hidden: true, cell: r => r.phone || '—' },
    { key: 'added', label: t('ct.col_added'), hidden: true, sort: 'added', dir: 'desc', cell: r => r.added ? dayOf(r.added) : '—' }];
  // The bar's actions. Lists take all three kinds (7c PR 3); invites reach members in the app and your own contacts by
  // email, so a contact needs an address; boards are for members only, and each person has to accept.
  // Invite to an event and Invite to a board join once their lookups answer (undefined until then), and only if there's
  // something to invite to; if that couldn't be checked (null), they're offered and the dialog says so.
  let events, modBoards;
  const listAct = { key: 'list', label: n => t('ct.add_to_list'), primary: false, applies: r => KINDS.includes(r.kind) && !noLonger(r), run: addToList };
  const inviteAct = { key: 'invite', label: n => t('ct.invite_event'), primary: false, applies: r => r.kind !== 'not_on_app' || !!(r.email || '').trim(),
    run: (rows, picked) => inviteToEventDialog({ events, ids: rows.map(r => r.id), known: leftOut(rows, picked, 'no_email') }) };
  const boardAct = { key: 'board', label: n => t('lists.to_board'), primary: false, applies: r => r.kind !== 'not_on_app',
    run: (rows, picked) => inviteToBoardDialog({ ids: rows.filter(r => r.kind !== 'not_on_app').map(r => r.id), boards: modBoards, known: leftOut(rows, picked, 'board_off_app') }) };
  const offer = list => list === null || !!(list && list.length);
  const bulk = [];
  const setBulk = () => {
    bulk.splice(0, bulk.length, listAct, ...(offer(events) ? [inviteAct] : []), ...(offer(modBoards) ? [boardAct] : []));
    if (table) table.bulkChanged();
  };
  setBulk();
  table = dataTable({
    id: 'contacts', user: uid,
    statuses: [{ key: 'all', label: t('ct.chip_all') }, ...KINDS.map(k => ({ key: k, label: t('ct.chip_' + k) }))],
    status: KINDS.includes(kindArg) ? kindArg : 'all',
    filters: [
      { key: 'city', label: t('ct.f_city'), options: d => ((d.facets || {}).cities || []).map(c => [c, c]) },
      { key: 'list', label: t('ct.f_list'), options: d => listsOf(d.facets || {}).map(g => [g.id, g.name]) },
      // ticket 09: roles from profiles, business links and your own contacts; events where you could already see who went
      { key: 'role', label: t('ct.f_role'), options: d => ((d.facets || {}).roles || []).map(r => [r, r]) },
      { key: 'attended', label: t('ct.f_attended'), options: d => ((d.facets || {}).attended || []).filter(titleOf).map(e => [e.id, titleOf(e) + ' · ' + formatDate(e.starts_at, e.timezone)]) }],
    searchLabel: t('contacts.search_ph'),
    columns, sort: { key: 'name', dir: 'asc' }, reorder: true, resize: true,
    rowName: r => r.name,
    fetch: async s => {
      const { data, error } = await rpcTry('my_contacts_table', { p_kind: s.status, p_q: s.q || null, p_filters: s.filters, p_sort: s.sort, p_dir: s.dir, p_limit: s.limit, p_offset: s.offset });
      return error ? null : data;
    },
    loadPrefs: async () => { const { data } = await sb.rpc('my_table_prefs', { p_table: 'contacts' }); return data; },
    savePrefs: p => { sb.rpc('set_table_prefs', { p_table: 'contacts', p_prefs: p }).then(() => {}, () => {}); },
    phone: r => h('span', { class: 'ct-side' }, kindCell(r.kind, noLonger(r)), h('span', { class: 'hint', text: r.city || '' })),
    bulk,
    empty: s => s.q || Object.keys(s.filters || {}).length ? t('contacts.none_match') : t(s.status === 'all' ? 'contacts.empty' : 'ct.empty_' + s.status),
    filterLink: h('a', { class: 'dt-filterlink', href: '#/contacts/blocked', i18n: 'block.list' }),
    onData: () => {
      const s = table && table.state; if (!s) return;
      const want = '#/contacts' + (s.status && s.status !== 'all' ? '/' + s.status : '');
      nav.address(want);   // never once the member has moved on
      if (s.q !== lastQ) { lastQ = s.q; findOthers(s.q); }
    }
  });
  page(h('section', { class: 'card pinned contacts7c' },
    ...contactsHead(''), peopleScope(''),
    ...waiting,
    table, others));
  eventsAsk.then(x => x, () => null).then(x => { events = x; setBulk(); });
  boardsAsk.then(x => x, () => null).then(x => { modBoards = x; setBulk(); });
}

// A request waiting for you: Accept and Not now, with what each does. If it has gone by the time you press Accept (they
// took it back, or it ran out), the row says so and offers to ask them instead. In place (review-fixes 23): an answered
// request goes, with its heading once it was the last, and the table (table()) reads again. The focus goes on to the
// next request, else the one before, else what comes after the list.
function requestRow(nav, p, table) {
  const name = callName(p);
  const drop = li => {
    const list = li.closest('ul'), near = li.nextElementSibling || li.previousElementSibling, box = list && list.parentNode;
    let to = near && firstIn(near);
    for (let x = box && box.nextElementSibling; !to && x; x = x.nextElementSibling) to = firstIn(x);
    li.remove(); if (list && !list.children.length && box) box.remove();
    land(to);
    focusAfter(nav, again(), () => firstIn(table()));   // the table draws its own buttons afresh
  };
  const again = () => table().reload();
  const gone = li => {
    const say = sayBox(t('ask.gone'), t('ask.gone_body', { name }), { cls: 'grey', live: true });
    const ask = h('button', { type: 'button', class: 'btn', i18n: 'ask.ask', onclick: async () => {
      if (ask.getAttribute('aria-busy')) return;
      ask.setAttribute('aria-busy', 'true');
      const got = await askToConnect(p.id, name);
      ask.removeAttribute('aria-busy');
      if (got === 'connected') drop(li);
      if (got === 'unavailable') { const no = unavailableBox(name); say.replaceWith(no); ask.remove(); land(no); }
      if (got === 'sent') { const sent = sentSay(name); say.replaceWith(sent); ask.remove(); land(sent); again(); } } });
    acts.replaceChildren(say, ask); land(say); again();
  };
  const press = run => async e => {
    const b = e.currentTarget, li = b.closest('li'), btns = [...li.querySelectorAll('.btns button')];
    btns.forEach(b => { b.disabled = true; });
    const got = await run();
    if (got === 'gone') return gone(li);
    if (got === 'away') { const say = sayBox(t('ask.away'), null, { cls: 'grey', live: true }); acts.replaceChildren(say); land(say); return again(); }
    if (got === 'already') sayConnected(name);
    if (!got) { btns.forEach(x => { x.disabled = false; }); return land(b); }
    drop(li);
  };
  const accept = () => acceptAsk(p.connection_id, p.id);
  const notNow = () => notNowAsk(p.connection_id);
  const acts = h('div', { class: 'reqacts' }, h('div', { class: 'btns' },
      h('button', { type: 'button', class: 'btn small', i18n: 'contacts.accept', onclick: press(accept) }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'ask.not_now', onclick: press(notNow) })),
    h('p', { class: 'hint', i18n: 'ask.both_see' }), h('p', { class: 'hint', text: t('ask.not_told', { name }) }));
  return h('li', { class: 'result withpic reqrow' }, avatar(p), h('div', {},
    h('a', { href: memberHref(p) }, h('strong', { text: p.name || fullName(p) })), p.handle ? [' ', h('span', { class: 'hint', text: '@' + p.handle })] : null,
    p.message ? h('div', { class: 'reqmsg', text: '“' + p.message + '”' }) : null, acts));
}

// People's switch (ticket 15): My contacts, or Everyone findable (the directory, #/contacts/everyone)
function peopleScope(current) {
  return h('nav', { class: 'seg small peoplescope', 'aria-label': t('dir.scope') }, [['', 'dir.mine'], ['everyone', 'dir.everyone']].map(([key, label]) =>
    h('a', { href: '#/contacts' + (key ? '/' + key : ''), class: 'segbtn' + (current === key ? ' on' : ''), 'data-scope': key || 'mine', 'aria-current': current === key ? 'page' : null },
      h('span', { i18n: label }))));
}
// Everyone findable: every member who chose to be listed (directory_table), never anyone else, and only what their card
// shows: never an email. Browse without typing, search, filter by role and city, in pages. Each row offers Connect
// (an app dialog with an optional message) and Save, or says where you stand. Nothing here needs a link to someone, so
// there are no bulk actions (no business lists or invites); search never falls back to the old member search.
const DIR_STATES = ['none', 'saved', 'request_sent', 'request_received', 'connected'];
function directoryView(waiting, requests0, ready) {
  const nav = here(), { page } = nav;
  let table = null, requests = requests0, filtersSeen = null, notYet = false;
  const leftLine = h('p', { class: 'hint reqleft dirleft', hidden: true });
  const showLeft = r => { if (r) requests = r; const s = requestsLeftText(requests); leftLine.textContent = s; leftLine.hidden = !s; };
  showLeft();
  // An answer that lands after the member has left the directory draws nothing and opens nothing; a failure is still
  // said, as a line that goes by itself
  const stillOn = () => table.isConnected;
  const failedAway = () => flash(t('common.error'), 'bad');
  // read again after a press in a row; the row's buttons are drawn afresh, so the focus goes to what the row now offers or
  // says, or to the first person listed when the row has gone
  const reloadAt = r => focusAfter(nav, table.reload(), () => {
    const row = [...table.querySelectorAll('[data-id]')].find(x => x.getAttribute('data-id') === r.id);
    return row ? row.querySelector('.dt-actions .btn') || row.querySelector('.dirstate') : table.querySelector('[data-id] a[href]') || firstIn(table);
  });
  const connect = async r => {
    const got = await connectDialog(r, requests, () => stillOn() && reloadAt(r));
    if (!got) return;
    if (got.state === 'unavailable') return stillOn() ? reloadAt(r) : null;   // unblocked, and it has said they can't be asked
    track('connect_request', 'directory');
    if (!stillOn()) return;
    if (got.requests) showLeft(got.requests);
    flash(t(got.state === 'connected' ? 'dir.connected_now' : 'dir.request_sent', { name: r.name || '@' + r.handle }), 'ok');
    reloadAt(r);
  };
  // They asked you. A directory row carries no request id, so it's looked up; with none waiting, how you two stand
  // decides (acceptAsk)
  const accept = async (r, btn) => {
    btn.disabled = true;
    const name = callName(r), asks = await read(s => sb.rpc('asks_for_me', { p_connection: null }).abortSignal(s));
    const ask = (asks.data || []).find(a => a.person && a.person.id === r.id);
    const got = asks.state !== 'answered' ? (stillOn() ? fail(asks.error) : failedAway(), null) : await acceptAsk(ask ? ask.connection_id : null, r.id);
    btn.disabled = false;
    if (!got) land(btn);
    if (!got || !stillOn()) return;
    if (got === 'gone') await goneDialog(r.id, name);
    if (got === 'away') flash(t('ask.away'));
    if (got === 'already') sayConnected(name);
    if (stillOn()) reloadAt(r);
  };
  const save = async (r, btn) => {
    btn.disabled = true;
    const { data, error } = await sb.rpc('contact_save', { p_member: r.id, p_source: 'directory', p_event: null });
    btn.disabled = false;
    if (error) { land(btn); return stillOn() ? fail(error) : failedAway(); }
    if (data === false) { land(btn); return flash(t('block.save_unavailable', { name: callName(r) })); }
    track('contact_save', 'directory');
    if (!stillOn()) return;
    flash(t('member.saved_now'), 'ok'); reloadAt(r);
  };
  const stateOf = r => DIR_STATES.includes(r.state) ? r.state : r.request === 'sent' ? 'request_sent' : r.request === 'received' ? 'request_received' : r.saved ? 'saved' : 'none';
  const actions = r => {
    const st = stateOf(r), pill = key => h('span', { class: 'pill small dirstate asksaid', tabindex: '-1', 'data-state': st, i18n: key });
    const btn = (key, label, run, ghost) => h('button', { type: 'button', class: 'btn small' + (ghost ? ' ghost' : ''), 'data-act': key, i18n: label, onclick: e => run(r, e.currentTarget) });
    if (r.blocked) return [blockedPill(), openPerson(r)];
    if (st === 'connected') return [pill('member.connected')];
    if (st === 'request_sent') return [pill('contacts.requested')];
    if (st === 'request_received') return [pill('ct.request_received'), btn('accept', 'contacts.accept', accept)];
    if (st === 'saved') return [pill('member.saved'), btn('connect', 'contacts.connect', connect)];
    return [btn('connect', 'contacts.connect', connect), btn('save', 'member.save', save, true)];
  };
  const nameCell = r => h('span', { class: 'ct-name' }, avatar(r),
    h('span', { class: 'ct-who' },
      h('a', { href: memberHref(r) }, h('strong', { text: r.name || '@' + r.handle })),
      h('span', { class: 'sub hint', text: [r.roles, r.business].filter(Boolean).join(' · ') })));
  table = dataTable({
    id: 'directory', user: me.id,
    statuses: [{ key: 'all', label: t('ct.chip_all') }, ...DIR_STATES.map(k => ({ key: k, label: t('dir.chip_' + k) }))],
    filters: [
      { key: 'role', label: t('ct.f_role'), options: d => ((d.facets || {}).roles || []).map(r => [r, r]) },
      { key: 'city', label: t('ct.f_city'), options: d => ((d.facets || {}).cities || []).map(c => [c, c]) }],
    searchLabel: t('dir.search_ph'),
    // never an email column: the directory shows only what a card shows
    columns: [
      { key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: nameCell },
      { key: 'role', label: t('ct.col_role'), sort: 'role', cell: r => r.roles || '—' },
      { key: 'business', label: t('ct.col_business'), sort: 'business', cell: r => r.business_handle ? h('a', { href: '#/b/' + encodeURIComponent(r.business_handle), text: r.business }) : (r.business || '—') },
      { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' }],
    sort: { key: 'name', dir: 'asc' },
    rowName: r => r.name,
    actions: r => actions(r),
    phone: r => h('span', { class: 'ct-side' }, h('span', { class: 'hint', text: r.city || '' })),
    empty: s => t(s.q || Object.keys(s.filters || {}).length || s.status !== 'all' ? 'dir.none_match' : 'dir.empty'),
    fetch: async s => {
      const seen = JSON.stringify([s.status, s.filters]);
      if (filtersSeen !== null && seen !== filtersSeen) track('directory_filter');   // never which value, never the search
      filtersSeen = seen;
      const filters = Object.assign({}, s.filters, DIR_STATES.includes(s.status) ? { state: s.status } : {});
      const { data, error } = await rpcTry('directory_table', { p_q: s.q || null, p_filters: filters, p_sort: s.sort, p_dir: s.dir, p_limit: s.limit, p_offset: s.offset });
      notYet = noSuchFn(error);   // a database from before the directory (the moment between deploys)
      return error || !data ? null : data;
    },
    // a database without directory_table says so, rather than looking like a dropped connection
    failed: retry => h('div', { role: 'alert' }, h('p', { class: 'typed', i18n: notYet ? 'dir.not_ready' : 'common.error' }),
      h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: retry })),
    // only the requests line, never the address: the directory is only ever drawn at #/contacts/everyone, and a load
    // that lands after the member has left must leave the page they're on alone
    onData: d => { if (table.isConnected && d && d.requests) showLeft(d.requests); }
  });
  const head = contactsHead('');
  head[head.length - 1] = h('p', { class: 'hint' }, t('dir.intro') + ' ', h('a', { href: '#/profile', i18n: 'dir.your_listing' }));
  if (ready) ready(table);
  page(h('section', { class: 'card pinned contacts7c directory' }, ...head, peopleScope('everyone'), ...waiting, leftLine, table));
  track('directory_open');
}

// The Web view (was Network): the same people as the table, drawn around you. By event and By city add those as dots.
// Hidden for now (Tim, 21 Dec; dec-design 01): no route reaches it, kept for batch C to decide its future.
async function contactsWebView(byArg) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: net, error } = await rpcTry('my_network'); if (error) return fail(error);
  const d = net || {}, meId = me.id;
  const P = Object.fromEntries((d.people || []).map(p => [p.id, p]));
  let kind = 'all', by = ['event', 'city'].includes(byArg) ? byArg : 'people', data = null;
  const chips = h('div', { class: 'dt-chips', role: 'group', 'aria-label': t('table.status') });
  const bySeg = h('div', { class: 'seg small webby', role: 'group' });
  const box = h('div', { class: 'webbox' });
  const drawChips = () => {
    const counts = (data && data.counts) || {};
    chips.replaceChildren(...['all', ...KINDS].map(k => h('button', { type: 'button', class: 'chip dt-chip' + (k === kind ? ' on' : ''), 'aria-pressed': String(k === kind), 'data-status': k,
      onclick: () => { if (kind === k) return; kind = k; load(); } }, t('ct.chip_' + k), counts[k] != null ? h('span', { class: 'num', text: ' ' + counts[k] }) : null)));
    bySeg.replaceChildren(...['people', 'event', 'city'].map(k => h('button', { type: 'button', class: 'segbtn' + (by === k ? ' on' : ''), 'aria-pressed': String(by === k), 'data-by': k, i18n: 'ct.by_' + k,
      onclick: () => { if (by === k) return; by = k; history.replaceState(null, '', '#/contacts/web' + (k === 'people' ? '' : '/' + k)); drawWeb(); drawChips(); } })));
  };
  const drawWeb = () => {
    const rows = (data && data.rows) || [];
    const nodes = [], links = [], seen = new Set();
    const add = n => { if (!seen.has(n.id)) { seen.add(n.id); nodes.push(n); } };
    add({ id: meId, label: t('net.you'), kind: 'me', href: '#/profile', avatar_path: me.avatar_path, fixed: true });
    for (const r of rows) {
      // a contact who deleted their account: the name you knew them by, said to be no longer on the app (ticket 29)
      add({ id: r.id, label: noLonger(r) ? contactName(r) + ' (' + t('ct.kind_no_longer') + ')' : r.name, kind: r.kind, href: contactHref(r), avatar_path: r.avatar_path });
      links.push({ source: meId, target: r.id, kind: r.kind === 'connected' ? 'contact' : r.kind === 'on_app' ? 'saved' : 'offline', len: 130 });
      if (by === 'event') for (const m of r.met || []) { add({ id: 'e:' + m.id, label: m.kind === 'event' ? titleOf(m) : m.title, kind: 'event', href: (m.kind === 'event' ? '#/event/' : '#/log/') + m.id }); links.push({ source: 'e:' + m.id, target: r.id, kind: 'met', len: 55 }); }
      if (by === 'city' && r.city) { add({ id: 'c:' + r.city.toLowerCase(), label: r.city, kind: 'city' }); links.push({ source: 'c:' + r.city.toLowerCase(), target: r.id, kind: 'met', len: 55 }); }
    }
    for (const i of d.intros || []) {
      if (!seen.has(i.a) || !seen.has(i.b)) continue;
      links.push({ source: i.a, target: i.b, kind: 'intro', len: 90, title: t('net.intro_title', { by: i.by === meId ? t('net.you') : fullName(P[i.by] || {}) }) });
    }
    const key = (cls, label) => h('span', { class: 'lg' }, h('span', { class: 'key ' + cls }), label);
    box.replaceChildren(nodes.length > 1 ? graph(nodes, links) : h('p', { class: 'typed', i18n: 'net.empty' }),
      h('p', { class: 'legend hint' }, key('k-me', t('net.key_you')), key('k-connected', t('ct.key_connected')), key('k-on_app', t('ct.key_on_app')), key('k-not_on_app', t('ct.key_not_on_app')),
        rows.some(noLonger) ? key('k-not_on_app', t('ct.kind_no_longer')) : null,
        by === 'event' ? key('k-event', t('net.key_events')) : by === 'city' ? key('k-city', t('ct.key_cities')) : null, key('k-intro', t('net.key_intros'))));
  };
  const load = async () => {
    const { data: got, error } = await rpcTry('my_contacts_table', { p_kind: kind, p_q: null, p_filters: {}, p_sort: 'name', p_dir: 'asc', p_limit: 300, p_offset: 0 });
    if (error) return fail(error);
    data = got; drawChips(); drawWeb();
  };
  const intros = (d.intros || []).slice().sort((a, b) => String(b.on).localeCompare(String(a.on)));
  const intro = await introducePanel(null, () => nav.run(() => contactsWebView(by), 'again'));
  page(h('section', { class: 'card pinned contacts7c' },
    ...contactsHead('web'),
    h('div', { class: 'webtools' }, chips, bySeg),
    box,
    h('div', { class: 'pagehead' }, h('h2', { i18n: 'net.trail' }), h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'net.introduce', onclick: toggle(intro) }))),
    intro,
    intros.length ? h('ol', { class: 'timeline' }, intros.map(i => introLine(i, P, meId))) : h('p', { class: 'hint', i18n: 'net.no_intros' })));
  await load();
}

// Someone who isn't a member: private record
async function personView(id) {
  const nav = here(), { page } = nav;
  let o = { name: '', company: '', roles: '', email: '', notes: '', links: [] };
  if (id !== 'new') {
    const { data, error } = await sb.from('offline_contacts').select('*').eq('id', id).single();
    if (error) return fail(error); o = data;
  }
  const f = {
    name: h('input', { required: true, maxlength: 160, value: o.name }),
    company: h('input', { maxlength: 200, value: o.company || '' }),
    roles: h('input', { maxlength: 300, value: o.roles || '' }),
    email: h('input', { type: 'email', maxlength: 200, value: o.email || '' }),
    notes: h('textarea', { rows: 4, maxlength: 4000, value: o.notes || '' })
  };
  const links = linksEditor(o.links);
  const form = h('form', { 'data-guard': id === 'new' ? 'back' : '#/person/' + id, onsubmit: async e => {
    e.preventDefault();
    const row = { name: f.name.value.trim(), company: f.company.value.trim() || null, roles: f.roles.value.trim() || null,
      email: f.email.value.trim() || null, links: links.value() };
    const q = id === 'new' ? sb.from('offline_contacts').insert(row).select('id').single() : sb.from('offline_contacts').update(row).eq('id', id).select('id').single();
    const { data, error } = await q; if (error) return fail(error); if (id === 'new') track('contact_add');
    // A note typed when adding someone becomes their first dated note, pinned as the main one.
    const first = id === 'new' && f.notes.value.trim();
    if (first) {
      const { data: c, error: cerr } = await sb.from('conversations').insert({ owner: me.id, body: first, happened_on: isoDay(new Date()) }).select('id').single();
      if (cerr) return fail(cerr);
      const { error: lerr } = await sb.from('conversation_links').insert({ conversation_id: c.id, owner: me.id, kind: 'offline', target: data.id });
      if (lerr) return fail(lerr);
      await sb.rpc('note_pin', { p_conversation: c.id, p_kind: 'offline', p_target: data.id, p_on: true });
    }
    flash(t('common.saved')); location.hash = '#/person/' + data.id;
  } }, field('offline.name', f.name), h('div', { class: 'row' }, field('person.company', f.company), field('person.role', f.roles)),
    field('admin.email', f.email), links, id === 'new' ? field('contacts.note', f.notes) : null,
    h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.save' }),
      id === 'new' ? null : h('button', { type: 'button', class: 'link', i18n: 'common.delete', onclick: async () => {
        if (!confirm(t('offline.delete_confirm'))) return;
        // a guest of an event stays on its guest list with their own name and email (20261220213032_guest_list_event_owned.sql)
        const { error } = await sb.from('offline_contacts').delete().eq('id', id);
        if (error) return fail(error);
        location.hash = '#/contacts'; } })));
  const metEvents = [];
  if (id !== 'new') {
    const { data: mets } = await sb.from('met_at').select('event_id,log_event_id').eq('offline_id', id);
    for (const m of mets || []) {
      if (m.event_id) { const { data: ev } = await sb.from('events').select('id,title').eq('id', m.event_id).single(); if (ev) metEvents.push(h('a', { href: '#/event/' + ev.id, text: ev.title })); }
      else { const { data: l } = await sb.from('my_log_events').select('id,name').eq('id', m.log_event_id).single(); if (l) metEvents.push(h('a', { href: '#/log/' + l.id, text: l.name })); }
    }
  }
  page(backLink('#/contacts', t('contacts.heading')), h('section', { class: 'card pinned' },
    h('h1', { text: id === 'new' ? t('offline.add') : o.name }),
    h('p', { class: 'hint', i18n: 'offline.private_note' }),
    metEvents.length ? h('p', {}, h('span', { class: 'hint', i18n: 'contacts.met_at' }), ' ', ...metEvents.flatMap((n, i) => i ? [', ', n] : [n])) : null,
    form, id === 'new' ? null : [h('hr', { class: 'rule' }), await conversationsBlock({ kind: 'offline', id })],
    null));
}

// ---------- events ----------
function toLocalInput(d) { const z = new Date(d.getTime() - d.getTimezoneOffset() * 60000); return z.toISOString().slice(0, 16); }
// A host can add translations later: translations = { ja: { title, description }, ... }
function titleOf(ev) { return (ev.translations?.[locale()]?.title) || ev.title; }
function descOf(ev) { return (ev.translations?.[locale()]?.description) || ev.description; }

// The label-maker date on event rows: month, day, weekday
function dateBlock(iso, tz) {
  const d = new Date(iso), o = tz ? { timeZone: tz } : {};
  const part = opt => new Intl.DateTimeFormat(locale(), Object.assign({}, o, opt)).format(d);
  return h('span', { class: 'dateblock', 'aria-hidden': 'true' }, h('span', { class: 'mon', text: part({ month: 'short' }) }), h('span', { class: 'day', text: part({ day: 'numeric' }).replace(/\D+$/, '') }), h('span', { class: 'wd', text: part({ weekday: 'short' }) }));
}

// Events from one business (the business page's "N events coming up" opens this)
async function eventsByView(handle) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: rows, error } = await sb.from('businesses').select('id,name,handle').ilike('handle', handle).limit(1);
  if (error) return fail(error);
  const b = rows && rows[0]; if (!b) return nav.run(() => bizMissing(handle, hd => '#/events/by/' + encodeURIComponent(hd), () => nav.run(() => eventsByView(handle))));
  const from = new Date(Date.now() - 12 * 3600e3).toISOString();
  const [{ data: evs, error: e2 }, { data: mine }] = await Promise.all([
    sb.from('events').select('id,title,translations,starts_at,timezone,venue,city,series_id,cancelled').eq('business_id', b.id).order('starts_at'),
    sb.from('rsvps').select('event_id,status').eq('profile_id', me.id)]);
  if (e2) return fail(e2);
  const going = Object.fromEntries((mine || []).map(r => [r.event_id, r.status]));
  // a cancelled event shows, marked, only to someone who RSVPed to it
  const said = e => ['going', 'maybe'].includes(going[e.id]);
  const coming = collapseSeries((evs || []).filter(e => e.starts_at >= from && (!e.cancelled || said(e))), e => e.cancelled && said(e));
  const past = (evs || []).filter(e => e.starts_at < from && !e.cancelled).reverse();
  const row = ev => h('a', { class: 'event withdate', href: '#/event/' + ev.id }, dateBlock(ev.starts_at, ev.timezone),
    h('span', { class: 'evbody' }, h('strong', { text: titleOf(ev) }),
      h('span', { class: 'hint', text: [formatDate(ev.starts_at, ev.timezone), ev.venue, ev.city].filter(Boolean).join(' · ') }),
      h('span', { class: 'pills' },
        going[ev.id] ? h('span', { class: 'pill', i18n: 'rsvp.' + going[ev.id] }) : null,
        ev.series_id ? h('span', { class: 'pill', i18n: 'series.repeats_chip' }) : null,
        ev.cancelled ? h('span', { class: 'pill', i18n: 'series.cancelled' }) : null)));
  const pastBox = h('div', { class: 'events', hidden: true }, past.map(row));
  page(backLink('#/b/' + b.handle, b.name), h('section', { class: 'card pinned' },
    h('h1', { text: t('biz.events_from', { name: b.name }) }),
    coming.length ? h('div', { class: 'events' }, coming.map(row)) : h('p', { class: 'hint', i18n: 'biz.no_events_coming' }),
    past.length ? [h('p', {}, h('button', { type: 'button', class: 'link', text: t('biz.past_events', { count: past.length }),
      onclick: e => { pastBox.hidden = !pastBox.hidden; e.currentTarget.setAttribute('aria-expanded', String(!pastBox.hidden)); } })), pastBox] : null));
}

async function eventsView() {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const now = new Date().toISOString();
  const from = new Date(Date.now() - 12 * 3600e3).toISOString();
  const COLS = 'id,host_id,title,translations,starts_at,timezone,venue,city,business_id,series_id,cancelled,poster_path';
  const PAGE = 30;
  const upcomingPage = off => sb.from('events').select(COLS).gte('starts_at', from).order('starts_at').order('id').range(off, off + PAGE - 1);
  const [{ data: firstPage, error }, { data: mine }, { data: logs }, { data: myOrgs }, { data: myTeams }] = await Promise.all([
    upcomingPage(0),
    sb.from('rsvps').select('event_id,status').eq('profile_id', me.id),
    sb.from('my_log_events').select('*').order('happened_on', { ascending: false }),
    sb.from('event_organizers').select('event_id').eq('profile_id', me.id),
    sb.from('business_members').select('business_id,role').eq('profile_id', me.id)]);
  if (error) return fail(error);
  const orgIds = (myOrgs || []).map(o => o.event_id), orgOf = new Set(orgIds);
  const adminBiz = (myTeams || []).filter(x => x.role === 'admin').map(x => x.business_id);
  const canManage = ev => ev.host_id === me.id || orgOf.has(ev.id) || adminBiz.includes(ev.business_id);
  const going = Object.fromEntries((mine || []).map(r => [r.event_id, r.status]));
  const wentIds = new Set((mine || []).filter(r => r.status === 'going').map(r => r.event_id));
  const goingIds = (mine || []).filter(r => ['going', 'maybe'].includes(r.status)).map(r => r.event_id);
  // "Today" is this device's day, midnight to midnight, whatever the event's own time zone (review-fixes 20)
  const dayStart = new Date(); dayStart.setHours(0, 0, 0, 0);
  const dayEnd = new Date(dayStart); dayEnd.setDate(dayEnd.getDate() + 1);
  // Your events and the ones you're going to always show in full, whatever page they'd fall on.
  const [{ data: hosted }, { data: organized }, { data: bizEvents }, { data: goingEvents }, { data: pastEvs }, { data: todayEvs }] = await Promise.all([
    sb.from('events').select(COLS).gte('starts_at', from).eq('host_id', me.id).order('starts_at'),
    orgIds.length ? sb.from('events').select(COLS).gte('starts_at', from).in('id', orgIds).order('starts_at') : { data: [] },
    adminBiz.length ? sb.from('events').select(COLS).gte('starts_at', from).in('business_id', adminBiz).order('starts_at') : { data: [] },
    goingIds.length ? sb.from('events').select(COLS).gte('starts_at', from).in('id', goingIds).order('starts_at') : { data: [] },
    sb.from('events').select('id,title,translations,starts_at,timezone,venue,city,cancelled')
      .lt('starts_at', now).gte('starts_at', new Date(Date.now() - 365 * 864e5).toISOString()).order('starts_at', { ascending: false }).limit(200),
    // the ones you're going to (or maybe) that start today, however long ago they began: the Today flags
    goingIds.length ? sb.from('events').select('id,title,translations,starts_at,ends_at,timezone,cancelled').in('id', goingIds)
      .gte('starts_at', dayStart.toISOString()).lt('starts_at', dayEnd.toISOString()).order('starts_at') : { data: [] }]);
  const byStart = (a, b) => new Date(a.starts_at) - new Date(b.starts_at);
  const uniq = list => [...new Map(list.map(e => [e.id, e])).values()].sort(byStart);
  const myEvents = collapseSeries(uniq([...(hosted || []), ...(organized || []), ...(bizEvents || [])]));
  // a cancelled event you RSVPed to stays in your list, marked cancelled (its host may have deleted their account)
  const rsvped = e => e.cancelled && ['going', 'maybe'].includes(going[e.id]);
  const myGoing = collapseSeries(uniq(goingEvents || []).filter(e => !canManage(e)), rsvped);
  const bizName = {};
  const loadBizNames = async evs => {
    const ids = [...new Set(evs.map(e => e.business_id).filter(id => id && !(id in bizName)))];
    if (!ids.length) return;
    const { data } = await sb.from('businesses').select('id,name,handle').in('id', ids);
    (data || []).forEach(b => { bizName[b.id] = b.name; });
  };
  await loadBizNames([...(firstPage || []), ...myEvents, ...myGoing]);
  // One card per event: a date block, the title, who and where, then pills (Hosting, your RSVP, Weekly, Cancelled)
  const evCard = ev => { const at = ev.starts_at || ev.at; return h('a', { class: 'event withdate', href: '#/event/' + ev.id },
    dateBlock(at, ev.timezone),
    h('span', { class: 'evbody' },
      h('strong', { text: titleOf(ev) }),
      h('span', { class: 'hint', text: [formatDate(at, ev.timezone), ev.business || bizName[ev.business_id], ev.venue, ev.city].filter(Boolean).join(' · ') }),
      h('span', { class: 'pills' },
        canManage(ev) ? h('span', { class: 'pill hosting', i18n: 'events.hosting' }) : null,
        going[ev.id] ? h('span', { class: 'pill', i18n: 'rsvp.' + going[ev.id] }) : null,
        ev.series_id ? h('span', { class: 'pill', i18n: 'series.repeats_chip' }) : null,
        ev.cancelled ? h('span', { class: 'pill', i18n: 'series.cancelled' }) : null))); };
  const logCard = l => h('a', { class: 'event', href: '#/log/' + l.id },
    h('span', { class: 'when', text: dayOf(l.happened_on || l.at) }), h('strong', { text: l.name || l.title }),
    h('span', { class: 'hint', text: [l.place || l.venue, t('log.yours')].filter(Boolean).join(' · ') }));
  const tl = [...(pastEvs || []).filter(e => !e.cancelled).map(e => ({ date: e.starts_at, title: titleOf(e), href: '#/event/' + e.id, sub: [e.venue, e.city].filter(Boolean).join(' · '), mine: wentIds.has(e.id) })),
    ...(logs || []).map(l => ({ date: l.happened_on, title: l.name, href: '#/log/' + l.id, sub: l.place, mine: true, log: true }))]
    .sort((a, b) => new Date(b.date) - new Date(a.date));

  const lf = { name: h('input', { required: true, maxlength: 200 }), date: h('input', { type: 'date', required: true, value: isoDay(new Date()) }), place: h('input', { maxlength: 200 }) };
  const logForm = panel(h('h2', { i18n: 'log.new' }),
    h('p', { class: 'hint', i18n: 'log.explain' }),
    h('form', { onsubmit: async e => {
      e.preventDefault();
      const { data, error } = await sb.from('my_log_events').insert({ name: lf.name.value.trim(), happened_on: lf.date.value, place: lf.place.value.trim() || null }).select('id').single();
      if (error) return fail(error); track('log_event_add'); e.target.dispatchEvent(new Event('saved')); location.hash = '#/log/' + data.id;
    } }, field('log.name', lf.name), h('div', { class: 'row' }, field('log.date', lf.date), field('log.place', lf.place)),
      h('button', { class: 'btn', i18n: 'log.create' })));

  // Coming up: 30 at a time. A weekly series shows once, even across pages.
  const seriesSeen = new Set();
  const firstOfSeries = list => list.filter(e => { if (e.cancelled) return false; if (!e.series_id) return true; if (seriesSeen.has(e.series_id)) return false; seriesSeen.add(e.series_id); return true; });
  const list = h('div', { class: 'events' });
  let upOff = 0;
  const moreUp = h('button', { type: 'button', class: 'btn small ghost more', i18n: 'common.show_more', hidden: true, onclick: async () => {
    moreUp.disabled = true;
    let { data, error } = await upcomingPage(upOff);
    if (error) { await new Promise(r => setTimeout(r, 1200)); ({ data, error } = await upcomingPage(upOff)); }
    moreUp.disabled = false;
    if (error) return fail(error);
    await loadBizNames(data || []); addUpcoming(data || []);
  } });
  const addUpcoming = rows => { upOff += rows.length; list.append(...firstOfSeries(rows).map(evCard)); moreUp.hidden = rows.length < PAGE; };
  addUpcoming(firstPage || []);

  // "+ New event" for everyone (ticket 11): it finds which business, or explains
  const postBtn = startButton('event');

  // Find an event: searched by the database across every event and your own log.
  const none = h('p', { class: 'hint', i18n: 'events.none_match', hidden: true });
  const found = h('div', { class: 'events', hidden: true });
  const sections = h('div');
  let qSeq = 0, timer = null;
  const runFind = async () => {
    const v = q.value.trim(), my = ++qSeq;
    if (!v) { found.hidden = true; none.hidden = true; sections.hidden = false; return; }
    const { data, error } = await sb.rpc('find_events', { q: v, lim: 30 });
    if (my !== qSeq) return;
    if (error) return fail(error);
    const rows = data || [];
    found.replaceChildren(...rows.map(e => e.kind === 'log' ? logCard(e) : evCard(e)));
    found.hidden = !rows.length; none.hidden = !!rows.length; sections.hidden = true;
  };
  const q = { get value() { return search.input.value; } };

  const hasAny = upOff || myEvents.length || myGoing.length || tl.length;
  const invites = await invitesBlock();
  // One Coming up list: yours (tagged Hosting) and the ones you're going to sit in it by date (design review, 5 Dec)
  const pinnedIds = new Set();
  const yours = collapseSeries(uniq([...myEvents, ...myGoing]), rsvped);
  yours.forEach(e => pinnedIds.add(e.id));
  const ownList = h('div', { class: 'events' }, yours.map(evCard));
  [...list.children].forEach(c => { const id = (c.getAttribute('href') || '').split('/').pop(); if (pinnedIds.has(id)) c.remove(); });
  const pastBox = h('div', { hidden: true }, tl.length ? timeline(tl) : h('p', { class: 'hint', i18n: 'events.no_past' }));
  const wentThisYear = tl.filter(x => x.mine && new Date(x.date).getFullYear() === new Date().getFullYear()).length;
  sections.append(
    ...(invites ? [invites] : []),
    h('h2', { i18n: 'events.coming_up' }),
    yours.length ? ownList : null,
    upOff ? list : (yours.length ? null : h('p', { class: 'typed', i18n: 'events.empty' })), moreUp,
    h('h2', { i18n: 'events.past' }),
    h('p', { class: 'hint', text: t('events.past_line', { count: wentThisYear }) }),
    h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small ghost withicon', 'aria-expanded': 'false', onclick: e => {
      pastBox.hidden = !pastBox.hidden; e.currentTarget.setAttribute('aria-expanded', String(!pastBox.hidden)); } }, h('span', { i18n: 'events.see_timeline' }), icon('down', 16))),
    pastBox,
    h('p', {}, h('button', { type: 'button', class: 'link iconlink', onclick: toggle(logForm) }, icon('plus', 16), h('span', { i18n: 'log.new' }))),
    logForm);

  // Today: one flag per event you RSVPed going or maybe to that starts today on this device and hasn't ended
  // (no end time: it clears at midnight). A plain read of your RSVPs: nothing is sent, so no consent check.
  const nowMs = Date.now();
  const today = (todayEvs || []).filter(e => !e.cancelled && ['going', 'maybe'].includes(going[e.id])
    && new Date(e.starts_at) >= dayStart && new Date(e.starts_at) < dayEnd && (e.ends_at ? nowMs < new Date(e.ends_at).getTime() : nowMs < dayEnd.getTime()))
    .sort(byStart);
  const todayFlags = today.length ? h('div', { class: 'events' }, today.map(e => h('a', { class: 'event', href: '#/event/' + e.id },
    h('strong', { i18n: 'events.today_flag' }),
    h('span', { class: 'hint', text: [titleOf(e), formatDate(e.starts_at, e.timezone)].join(' · ') })))) : null;

  const search = searchField(t('events.find'), () => runFind());
  page(h('section', { class: 'card pinned' },
    pageHead('events.heading', postBtn),
    viewSwitch('events', '', [['', 'view.list'], ['calendar', 'view.calendar'], ['map', 'view.map']]),
    todayFlags,
    hasAny ? h('div', { class: 'topsearch' }, search) : null, none, found, sections));
}

// The Look section of the event and series forms.
// With a poster: the layout, picked from the poster's shape until the host changes it.
// With no poster: our pink or black for our own businesses; for everyone else a background, a highlight, their colour and their logo.
function lookEditor(initial, posterLine, poster, biz, sample) {
  const look = initial && typeof initial === 'object' ? initial : {};
  const house = !!(biz && biz.is_house);
  let touched = LAYOUTS.includes(look.layout);
  const opt = (v, key, cur) => h('option', { value: v, i18n: key, selected: v === cur });
  const kind = (v, d) => v === 'black' || v === 'white' ? v : /^#[0-9a-f]{6}$/i.test(v || '') ? 'colour' : d;
  const layout = h('select', {}, LAYOUTS.map(l => opt(l, 'look.layout_' + l, look.layout || 'band')));
  layout.addEventListener('change', () => { touched = true; });
  const ours = h('select', {}, opt('pink', 'look.pink', look.bg === 'black' ? 'black' : 'pink'), opt('black', 'look.black', look.bg === 'black' ? 'black' : 'pink'));
  const bgK = kind(look.bg, 'white'), hiK = kind(look.hi, 'black');
  const bg = h('select', {}, ['black', 'white', 'colour'].map(v => opt(v, 'look.' + v, bgK)));
  const hi = h('select', {}, ['black', 'white', 'colour'].map(v => opt(v, 'look.' + v, hiK)));
  const colour = h('input', { type: 'color', value: [look.bg, look.hi].find(v => /^#[0-9a-f]{6}$/i.test(v || '')) || '#2563eb' });
  const logo = h('input', { type: 'checkbox', checked: look.logo !== false });
  const line = h('input', { maxlength: 120, value: posterLine || '' });
  const prev = h('div', { class: 'lookprev', 'aria-hidden': 'true' });
  const colourRow = field('look.colour', colour), logoRow = biz ? h('label', { class: 'ch' }, logo, h('span', { i18n: 'look.show_logo' })) : null;
  const layoutRow = field('look.layout', layout);
  const noPoster = h('div', {}, h('p', { class: 'label', i18n: 'look.no_poster' }),
    house ? field('look.ours', ours) : [h('div', { class: 'row' }, field('look.background', bg), field('look.highlight', hi)), colourRow, logoRow], prev);
  const value = () => {
    const out = {};
    if (touched) out.layout = layout.value;
    if (house) out.bg = ours.value;
    else { const pick = sel => sel.value === 'colour' ? colour.value.toLowerCase() : sel.value; out.bg = pick(bg); out.hi = pick(hi); out.logo = logo.checked; }
    return { look: out, poster_line: line.value.trim() || null };
  };
  let timer = null;
  const redraw = () => { clearTimeout(timer); timer = setTimeout(async () => {
    if (noPoster.hidden) return;
    const v = value();
    try { const c = await drawEvent({ ev: Object.assign(sample(), { look: v.look, poster_line: v.poster_line, poster_path: null }), host: eventHost(biz), house, url: location.origin + '/' }, { width: 180, scale: 2 });
      prev.replaceChildren(c); } catch (e) {}
  }, 150); };
  const sync = () => {
    const has = poster.has();
    layoutRow.hidden = !has; noPoster.hidden = has;
    colourRow.hidden = house || (bg.value !== 'colour' && hi.value !== 'colour');
    redraw();
  };
  // until the host picks a layout, follow the poster's shape
  const fromShape = () => { const u = poster.currentUrl(); if (!u || touched) return;
    const i = new Image(); i.onload = () => { if (!touched) layout.value = layoutFor(i.naturalWidth, i.naturalHeight); }; i.src = u; };
  poster.addEventListener('imgchange', () => { fromShape(); sync(); });
  [ours, bg, hi, colour, logo, line].forEach(el => el.addEventListener(el.type === 'color' || el.tagName === 'INPUT' && el.type !== 'checkbox' ? 'input' : 'change', sync));
  const el = h('div', { class: 'lookbox' }, h('h2', { i18n: 'look.heading' }), layoutRow, noPoster, field('events.poster_line', line, 'events.poster_line_hint'));
  el.value = value;
  el.redraw = redraw;
  fromShape(); sync();
  return el;
}
// Who an event is from, for the poster: the business (its logo, or its parent's) or the person
function eventHost(biz, person) {
  if (biz) return { name: biz.name, handle: biz.handle, logo_path: biz.logo_path || biz.parent_logo || null, business: true };
  return person ? { name: fullName(person), handle: person.handle, business: false } : null;
}
async function hostBusiness(id) {
  if (!id) return null;
  const { data: b } = await sb.from('businesses').select('id,name,handle,logo_path,is_house,parent_id').eq('id', id).maybeSingle();
  if (b && !b.logo_path && b.parent_id) { const { data: pb } = await sb.from('businesses').select('logo_path').eq('id', b.parent_id).maybeSingle(); b.parent_logo = pb && pb.logo_path; }
  return b;
}
const eventUrl = id => new URL('event.html?id=' + id, location.href).href;

// Who can see it (hidden events 04): Anyone, All members, or Only people invited (stored as 'hidden'). The last one has a
// second choice, email_guests: true, an email link is enough; false, in the app only. A stored null means an email link is
// enough, and on any other event the column means nothing, so null is what's saved there. An old event with no business
// can't be hidden (the database refuses it), so it isn't offered the choice. A series has the same two settings
// (hidden events 05), with its own words in the warning (`series`). `row`: the event or series being edited, or null for a new one.
// `organizer`: they run the event but aren't an admin of its business (hidden events 09). Only an admin changes who sees
// a hidden event, or hides one, and the database refuses anyone else: so on a hidden event they read the two settings as
// text and neither is saved, and on any other they aren't offered "Only people invited" and only `visibility` is saved.
// `fields` is what the form shows, and value() what it saves.
function whoSees(row, series, organizer) {
  const wasHidden = !!row && row.visibility === 'hidden', wasAppOnly = wasHidden && row.email_guests === false;
  const visibility = h('select', {}, h('option', { value: 'public', i18n: 'events.visibility_public', selected: !!row && row.visibility === 'public' }),
    h('option', { value: 'members', i18n: 'events.visibility_members', selected: !wasHidden && !(row && row.visibility === 'public') }),
    (row && !row.business_id) || (organizer && !wasHidden) ? null : h('option', { value: 'hidden', i18n: 'events.visibility_hidden', selected: wasHidden }));
  const emailGuests = h('select', {}, h('option', { value: 'yes', i18n: 'events.email_guests_yes', selected: !wasAppOnly }),
    h('option', { value: 'no', i18n: 'events.email_guests_no', selected: wasAppOnly }));
  const isHidden = () => visibility.value === 'hidden', appOnly = () => isHidden() && emailGuests.value === 'no';
  const emailField = field('events.email_guests', emailGuests);   // only while "Only people invited" is chosen
  const showEmail = () => { emailField.hidden = !isHidden(); };
  visibility.addEventListener('change', showEmail); showEmail();
  // Opening up something hidden: say who will see it first, before anything is saved or uploaded. False when cancelled:
  // the caller saves nothing and leaves the form as it was.
  const openUpOk = async form => {
    if (!wasHidden || isHidden()) return true;
    const ok = await appDialog({ title: t('events.visibility'), ok: t('events.open_up_ok'), cls: 'openupdlg',
      body: h('p', { i18n: visibility.value === 'public' ? (series ? 'series.open_up_public' : 'events.open_up_public') : (series ? 'series.open_up_members' : 'events.open_up_members') }) });
    form.dispatchEvent(new Event(ok ? 'saving' : 'notsaved'));
    return ok;
  };
  // An organizer's hidden event: the two selects are never on the page, so they keep what's stored and nothing above warns
  const plain = (label, value) => h('div', { class: 'f' }, h('span', { i18n: label }), h('p', { i18n: value }));
  const fields = organizer && wasHidden ? [plain('events.visibility', 'events.visibility_hidden'),
    plain('events.email_guests', wasAppOnly ? 'events.email_guests_no' : 'events.email_guests_yes'), h('p', { class: 'hint', i18n: 'events.who_sees_admin_only' })]
    : [field('events.visibility', visibility), emailField];
  const value = () => !organizer ? { visibility: visibility.value, email_guests: isHidden() ? !appOnly() : null } : wasHidden ? {} : { visibility: visibility.value };
  return { visibility, emailGuests, emailField, wasHidden, wasAppOnly, isHidden, appOnly, openUpOk, fields, value };
}
// `organizer`: see whoSees above. onSaved(row, form, err): err is the line above the Save button
function eventForm(ev, onSaved, biz, organizer) {
  const { visibility, emailGuests, wasHidden, wasAppOnly, isHidden, appOnly, openUpOk, fields: seeFields, value: seeValue } = whoSees(ev, false, organizer);
  const start = ev && ev.starts_at ? new Date(ev.starts_at) : (() => { const d = new Date(Date.now() + 7 * 864e5); d.setHours(19, 0, 0, 0); return d; })();
  const end = ev && ev.ends_at ? new Date(ev.ends_at) : new Date(start.getTime() + 3 * 3600e3);
  const f = {
    title: h('input', { required: true, maxlength: 200, value: (ev && ev.title) || '' }),
    description: h('textarea', { rows: 4, maxlength: 5000, value: (ev && ev.description) || '' }),
    starts: h('input', { type: 'datetime-local', required: true, value: toLocalInput(start) }),
    ends: h('input', { type: 'datetime-local', value: toLocalInput(end) }),
    venue: h('input', { maxlength: 300, value: (ev && ev.venue) || '' }),
    address: h('input', { maxlength: 300, value: (ev && ev.address) || '' }),
    city: h('input', { maxlength: 120, value: (ev && ev.city) || me.city || '' }),
    capacity: h('input', { type: 'number', min: 1, value: (ev && ev.capacity) || '' }),
    visibility, emailGuests
  };
  const links = linksEditor(ev && ev.links);
  const place = placePicker({ venue: f.venue, address: f.address, city: f.city, initial: ev ? { venue_business_id: ev.venue_business_id, lat: ev.lat, lng: ev.lng } : null });
  const poster = imageField({ label: 'events.poster', path: ev && ev.poster_path, mode: 'fit', max: 1800, shape: 'poster', hint: 'events.poster_hint' });
  const partners = partnersEditor(ev && ev.partners, findBusiness);
  const look = lookEditor(ev && ev.look, ev && ev.poster_line, poster, biz,
    () => ({ title: f.title.value.trim() || '…', starts_at: f.starts.value ? new Date(f.starts.value).toISOString() : new Date().toISOString(), timezone: null, venue: f.venue.value.trim(), city: f.city.value.trim() }));
  const err = h('p', { class: 'error', role: 'alert' });
  const repeat = ev ? null : h('select', {}, h('option', { value: '0', i18n: 'series.once' }), h('option', { value: '1', i18n: 'series.weekly' }), h('option', { value: '2', i18n: 'series.fortnightly' }));
  const until = ev ? null : h('input', { type: 'date' });
  const untilField = until ? field('series.until', until, 'series.until_hint') : null;
  const dates = until ? untilAfter(until, f.starts, () => repeat.value === '0' ? '' : f.starts.value.slice(0, 10), err) : null;
  if (untilField) { untilField.hidden = true; repeat.addEventListener('change', () => { untilField.hidden = repeat.value === '0'; dates.follow(); }); }
  // What the two settings do to this event, said before Save. The counts are read once, as the form opens; one that
  // can't be read says so (never as if it were 0) and Save still works.
  const seeNotes = h('div', { class: 'seenotes', role: 'status' });
  let counts;   // undefined: still reading; null: couldn't be read
  const showSettings = () => {
    const closing = !!ev && !wasHidden && isHidden(), stopping = !!ev && !wasAppOnly && appOnly();
    const line = text => h('p', { class: 'hint', text });
    seeNotes.replaceChildren(!closing && !stopping ? null : counts === undefined ? line(t('common.loading')) : !counts ? line(t('events.counts_failed')) : [
      closing && counts.going_maybe ? line(t('events.closing_keeps', { count: counts.going_maybe })) : null,
      stopping && counts.email_guests ? line(t('events.app_only_keeps', { count: counts.email_guests })) : null]);
  };
  [f.visibility, f.emailGuests].forEach(el => el.addEventListener('change', showSettings));
  showSettings();
  if (ev && !wasAppOnly && !organizer) read(s => sb.rpc('event_visibility_counts', { p_event: ev.id }).abortSignal(s)).then(r => {
    const d = r.data;
    counts = r.state === 'answered' && d && typeof d.going_maybe === 'number' && typeof d.email_guests === 'number' ? d : null;
    if (!counts) console.error(r.error || 'event_visibility_counts: no counts');
    showSettings();
  });
  // Move the start and the end comes along, keeping the same length. Nothing is checked while you pick the end.
  let lastStart = f.starts.value;
  f.starts.addEventListener('change', () => {
    const a = new Date(lastStart), b = new Date(f.starts.value), en = f.ends.value ? new Date(f.ends.value) : null;
    if (en && !isNaN(a) && !isNaN(b)) f.ends.value = toLocalInput(new Date(en.getTime() + (b - a)));
    lastStart = f.starts.value; endErr.textContent = '';
  });
  const endErr = h('p', { class: 'error', role: 'alert' });
  f.ends.addEventListener('input', () => { endErr.textContent = ''; });
  return h('form', { 'data-guard': ev ? '#/event/' + ev.id : 'back', onsubmit: async e => {
    const form = e.currentTarget;
    e.preventDefault(); endErr.textContent = '';
    const s = new Date(f.starts.value), en = f.ends.value ? new Date(f.ends.value) : null;
    if (en && en <= s) { endErr.textContent = t('events.end_before_start'); f.ends.focus(); f.ends.scrollIntoView({ block: 'center' }); return; }
    if (dates && !dates.ok(form)) return;
    if (!await openUpOk(form)) return;
    await onSaved({ title: f.title.value.trim(), description: f.description.value.trim() || null,
      starts_at: s.toISOString(), ends_at: en ? en.toISOString() : null,
      timezone: Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC',
      venue: f.venue.value.trim() || null, address: f.address.value.trim() || null, city: f.city.value.trim() || null,
      capacity: f.capacity.value ? Number(f.capacity.value) : null, ...seeValue(),
      links: links.value(), ...place.value(), ...look.value(),
      _repeat: repeat ? Number(repeat.value) : 0, _until: until ? until.value || null : null, _media: { poster, partners } }, form, err);
  } },
    field('events.title', f.title), field('events.description', f.description),
    h('div', { class: 'row' }, field('events.starts', f.starts), h('div', {}, field('events.ends', f.ends), endErr)),
    place,
    h('div', { class: 'row' }, field('events.venue', f.venue), field('events.city', f.city)),
    field('events.address', f.address), links,
    h('div', { class: 'row' }, field('events.capacity', f.capacity), h('div', {}, seeFields, seeNotes)),
    h('hr', { class: 'rule' }), poster, look, h('hr', { class: 'rule' }), partners,
    repeat ? h('div', { class: 'row' }, field('series.repeats', repeat), untilField) : null,
    err, h('button', { class: 'btn', i18n: ev ? 'common.save' : 'events.create' }));
}

// An event shown full screen with its QR, plus a picture of it for emails and posts.
// The QR and link open the public event page. The thumbnail, the saved image and the printed poster all follow the event's Look.
function eventCardView(ev, biz) {
  const nav = here(), { page } = nav;
  const url = eventUrl(ev.id);
  const canvas = qrCanvas(url, 240);
  const place = [ev.venue, ev.city].filter(Boolean).join(', ');
  const info = { ev, host: eventHost(biz, ev._host), house: !!(biz && biz.is_house), url };
  const fileBase = (titleOf(ev) || 'event').replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '').slice(0, 40) || 'event';
  const save = async () => {
    try {
      const blob = await eventImageBlob(info);
      const a = h('a', { href: URL.createObjectURL(blob), download: fileBase + '.png' });
      document.body.append(a); a.click(); a.remove();
    } catch (e) { fail(e); }
  };
  const print = async () => {
    try {
      const blob = await eventImageBlob(info, { width: 600, scale: 3 });
      const old = document.querySelector('.printposter'); if (old) old.remove();
      const img = h('img', { class: 'printposter', alt: '', src: URL.createObjectURL(blob) });
      document.querySelector('.showmode').append(img);
      await img.decode().catch(() => {});
      window.print();
    } catch (e) { fail(e); }
  };
  const thumb = h('div', { class: 'showlook' });
  drawEvent(info, { width: 84, scale: 3 }).then(c => thumb.replaceChildren(c)).catch(() => drawEvent(info, { width: 84, scale: 3, images: false }).then(c => thumb.replaceChildren(c)).catch(() => thumb.remove()));
  track('share_show', 'event');
  nav.show('#/event/' + ev.id, t('events.showing'),
    h('section', { class: 'card pinned center showcard' },
      h('div', { class: 'mycard-head' }, thumb,
        h('div', { class: 'mycard-id' }, h('p', { class: 'when', text: formatDate(ev.starts_at, ev.timezone) }), h('h1', { class: 'profname', text: titleOf(ev) }),
          h('p', { class: 'hint', text: [place, biz ? biz.name : null].filter(Boolean).join(' · ') }))),
      canvas,
      h('p', { class: 'scanline', i18n: 'events.scan' })),
    shareTools(url, titleOf(ev), canvas, 'event-qr.png', 'biz.print_poster', null, null, 'event', { key: 'events.save_image', fn: save, print }));
}

async function eventView(id, mode) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  let { data: ev, error } = await sb.from('events').select('*').eq('id', id).maybeSingle();
  if (error) { await new Promise(r => setTimeout(r, 1200)); ({ data: ev, error } = await sb.from('events').select('*').eq('id', id).maybeSingle()); }
  const instead = mode === 'card' ? (...kids) => nav.instead(t('events.showing'), ...kids) : page;
  const loadFailed = () => instead(h('section', { class: 'card pinned' }, h('h1', { i18n: 'events.load_failed' }), h('p', { class: 'typed', i18n: 'events.load_failed_body' }),
    h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => nav.run(() => eventView(id, mode)) }))));
  if (error) return loadFailed();
  if (!ev) {
    // No row: a removed event, or a hidden one this member doesn't read (hidden events 03). The public event function
    // tells them apart: null is removed; { private: true, host } is the private page, with no button (they're signed in).
    const r = await read(s => sb.rpc('public_event', { p_id: id }).abortSignal(s));
    if (r.state !== 'answered') return loadFailed();
    const p = r.data;
    if (p && p.private === true) {
      const host = p.host || {};
      return instead(h('section', { class: 'card pinned evpriv' }, h('h1', { i18n: 'evpage.private' }),
        host.name ? h('p', {}, ...(() => { const [a, b] = t('events.hosted_by', { name: '\u0000' }).split('\u0000');
          return [a, host.handle ? h('a', { href: '#/b/' + host.handle, text: host.name }) : h('strong', { text: host.name }), b]; })()) : null));
    }
    return instead(h('section', { class: 'card pinned' }, h('h1', { i18n: 'events.gone' }), h('p', { class: 'typed', i18n: 'events.gone_body' }),
      h('p', {}, h('a', { href: '#/events', i18n: 'events.see_all' }))));
  }
  // Who sees a hidden event is its business's admins' to change (hidden events 09), so the edit form asks for your role,
  // beside the page's other reads. One try and three seconds: the form never waits longer for it. A role that can't be read
  // is an organizer's: the form opens and saves, without the choice the database might refuse.
  const roleRead = mode === 'edit' && ev.business_id ? read(s => sb.from('business_members').select('role').eq('business_id', ev.business_id).eq('profile_id', me.id).abortSignal(s), { tries: 1, limitMs: 3000 }) : null;
  const [{ data: rsvps }, { data: orgs }, { data: biz }, { data: canManage }, { data: series }, { data: reg }, role] = await Promise.all([
    sb.from('rsvps').select('*').eq('event_id', id),
    sb.from('event_organizers').select('profile_id').eq('event_id', id),
    hostBusiness(ev.business_id).then(data => ({ data })),
    sb.rpc('can_i_manage_event', { p_event: id }),
    ev.series_id ? sb.from('event_series').select('*').eq('id', ev.series_id).single() : { data: null },
    ev.series_id ? sb.from('series_regulars').select('series_id').eq('series_id', ev.series_id).eq('profile_id', me.id) : { data: [] },
    roleRead]);
  const people = await profilesById([...(rsvps || []).map(r => r.profile_id), ...(orgs || []).map(o => o.profile_id), ev.host_id], { former: true });
  ev._host = people[ev.host_id];
  // Share on a hidden event (hidden events 06): only for those who run it or are on its business's team, never a
  // guest. The card's own address refuses a guest the same way, by showing the event page. A role that can't be read
  // withholds Share; the page shows as normal.
  let mayShare = true;
  if (ev.visibility === 'hidden' && !canManage) {
    const { data: role, error: roleErr } = await readTwice(() => sb.from('business_members').select('role').eq('business_id', ev.business_id).eq('profile_id', me.id));
    if (roleErr) console.error(roleErr);
    mayShare = !roleErr && (role || []).some(m => ['admin', 'team'].includes(m.role));
  }
  if (mode === 'card' && mayShare) return nav.run(() => eventCardView(ev, biz));
  const name = pid => people[pid] ? fullName(people[pid]) : '—';
  if (mode === 'edit' && canManage) {
    if (role && role.state !== 'answered') console.error(role.error);
    const organizer = !!role && !(role.data || []).some(m => m.role === 'admin');
    return page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'events.edit' }),
      ev.series_id ? h('p', { class: 'hint' }, t('series.night_only') + ' ', h('a', { href: '#/series/' + ev.series_id, i18n: 'series.edit' })) : null,
      eventForm(ev, async (row, form, err) => { const m = row._media; delete row._repeat; delete row._until; delete row._media; if (ev.series_id) row.detached = true;
        let res; try { res = await whileLocked(form, async () => {
          row.poster_path = await m.poster.commit('e', id); row.partners = await m.partners.commit('e', id);
          return sb.from('events').update({ ...row, rev: ev.rev ?? null }).eq('id', id).select('id'); }); } catch (x) { return fail(x); }
        if (!savedOrSaid(form, err, res, 'events.stale', () => nav.run(() => eventView(id, mode)))) return; flash(t('common.saved')); location.hash = '#/event/' + id; }, biz, organizer),
      h('p', {}, h('a', { href: '#/event/' + id, i18n: 'common.cancel' }))));
  }
  if (!canManage) sb.rpc('invite_opened_in_app', { p_event: id });   // marks your invite opened, if you have one
  const mine = (rsvps || []).find(r => r.profile_id === me.id);
  // a former member's "going" still counts, without a name: among the others, not in the list of names
  const goingPublic = (rsvps || []).filter(r => r.status === 'going' && r.visibility === 'public' && !isFormer(people[r.profile_id]));
  const goingAll = (rsvps || []).filter(r => r.status === 'going');
  const isPast = new Date(ev.ends_at || ev.starts_at) < new Date();
  const isRegular = (reg || []).length > 0;
  let insights = null, insightMap = null, insightCities = [], checkedIn = 0, checkedLine = null;
  if (canManage) {
    const { data: ins } = await sb.rpc('event_insights', { p_event: id });
    if (ins) {
      insightCities = ins.cities || [];
      insightMap = insightCities.length ? h('div', { class: 'bigmap small' }) : null;
      checkedIn = ins.checked_in || 0;
      checkedLine = h('p', { class: 'hint', text: t('ins.checked_in', { n: checkedIn }) });
      insights = h('div', { class: 'insights' }, h('h2', { i18n: 'ins.heading' }),
        rsvpChart(ins.rsvps || [], ev.starts_at),
        checkedLine,
        insightCities.length ? [h('h3', { class: 'label', i18n: 'ins.where_from' }), insightMap,
          h('ul', { class: 'plain citylist' }, insightCities.slice(0, 8).map(c => h('li', {}, h('span', { text: c.city }), h('strong', { text: String(c.n) }))))] : null);
    }
  }
  let seriesBox = null;
  if (series) {
    const regBox = h('input', { type: 'checkbox', checked: isRegular, onchange: async e => {
      const { error } = e.target.checked ? await sb.from('series_regulars').insert({ series_id: series.id, profile_id: me.id })
        : await sb.from('series_regulars').delete().eq('series_id', series.id).eq('profile_id', me.id);
      if (error) { e.target.checked = !e.target.checked; return fail(error); }
      flash(t(e.target.checked ? 'series.regular_on' : 'series.regular_off')); } });
    seriesBox = h('div', { class: 'seriesbox' },
      h('p', {}, h('strong', { text: seriesLine(series, ev) })),
      h('label', { class: 'ch' }, regBox, h('span', { i18n: 'series.regular' })),
      h('p', { class: 'hint', i18n: 'series.regular_hint' }),
      null);
  }


  const showMe = h('input', { type: 'checkbox', checked: !mine || mine.visibility === 'public' });
  let saving = false;
  const setRsvp = async status => {
    if (saving) return; saving = true;
    document.querySelectorAll('.rsvp-seg button').forEach(b => { b.disabled = true; });
    const vis = showMe.checked ? 'public' : 'anonymous';
    const save = async () => {
      // add it; if it's already there (another tab, a double tap), change it instead
      let { error } = await sb.from('rsvps').insert({ event_id: id, profile_id: me.id, status, visibility: vis });
      if (error && (error.code === '23505' || /duplicate/i.test(error.message || ''))) {
        ({ error } = await sb.from('rsvps').update({ status, visibility: vis }).eq('event_id', id).eq('profile_id', me.id));
      }
      if (error) return error;
      // read it back so we only say "saved" when it really is
      const { data: back } = await sb.from('rsvps').select('status').eq('event_id', id).eq('profile_id', me.id).maybeSingle();
      if (back && back.status === status) track('rsvp_' + status, id);
      return back && back.status === status ? null : new Error('rsvp not saved');
    };
    let error = await save();
    if (error) { await new Promise(r => setTimeout(r, 1200)); error = await save(); }
    saving = false;
    if (error) { document.querySelectorAll('.rsvp-seg button').forEach(b => { b.disabled = false; }); console.error(error); flash(t('rsvp.not_saved'), 'bad'); return; }
    flash(t('rsvp.saved')); nav.run(() => eventView(id), 'again');
  };
  showMe.addEventListener('change', () => { if (mine) setRsvp(mine.status); });
  // RSVP as the black switch, with a tick on your answer
  const rsvpBtn = st => h('button', { type: 'button', role: 'radio', 'aria-checked': String(mine?.status === st), class: 'segbtn' + (mine?.status === st ? ' on' : ''), onclick: () => setRsvp(st) },
    mine?.status === st ? icon('check', 14) : null, h('span', { i18n: 'rsvp.' + st }));
  const organizerIds = [ev.host_id, ...(orgs || []).map(o => o.profile_id)];
  const others = goingAll.length - goingPublic.length;
  const mapUrl = ev.address || ev.lat != null ? 'https://www.google.com/maps/search/?api=1&query=' + encodeURIComponent(ev.lat != null ? ev.lat + ',' + ev.lng : [ev.venue, ev.address, ev.city].filter(Boolean).join(', ')) : null;
  const { data: venueBiz } = ev.venue_business_id ? await sb.from('businesses').select('id,name,handle').eq('id', ev.venue_business_id).maybeSingle() : { data: null };
  const dayKey = d => new Intl.DateTimeFormat('en-CA', { timeZone: ev.timezone || undefined, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(d));
  const endText = !ev.ends_at ? '' : dayKey(ev.ends_at) === dayKey(ev.starts_at)
    ? new Intl.DateTimeFormat(locale(), { timeZone: ev.timezone || undefined, hour: 'numeric', minute: '2-digit' }).format(new Date(ev.ends_at))
    : formatDate(ev.ends_at, ev.timezone);
  const when = formatDate(ev.starts_at, ev.timezone) + (endText ? ' – ' + endText : '');

  // Hand on (tickets 14 and 15): a business's admin moves the event to another admin of the business. Its RSVPs,
  // organizers and who met whom stay; a series night takes the series and its nights still to come with it.
  let handOn = null;
  if (canManage && ev.business_id && !isPast) {
    const { data: admins } = await sb.from('business_members').select('profile_id').eq('business_id', ev.business_id).eq('role', 'admin');
    const ids = (admins || []).map(m => m.profile_id);
    const choices = ids.filter(pid => pid !== ev.host_id);
    if (ids.includes(me.id) && choices.length) {
      const ppl = await profilesById(choices);
      const pick = h('select', {}, choices.map(pid => h('option', { value: pid, text: ppl[pid] ? fullName(ppl[pid]) : '—' })));
      handOn = h('form', { class: 'search handon', onsubmit: async e => {
        e.preventDefault(); const to = pick.value, who = ppl[to] ? fullName(ppl[to]) : '—';
        const ok = await appDialog({ title: t('events.hand_on_title', { name: who }), cls: 'handondlg', ok: t('events.hand_on_button'),
          body: h('div', {}, h('p', { i18n: 'events.hand_on_body' }), ev.series_id ? h('p', { class: 'hint', i18n: 'events.hand_on_series' }) : null),
          submit: async () => {
            const { data, error } = await sb.rpc('event_hand_on', { p_event: id, p_to: to });
            if (error) { console.error(error); return 'common.error'; }
            return data && data.status === 'not_admin' ? 'events.hand_on_not_admin' : true;
          } });
        if (!ok) return;
        track('event_hand_on', id); flash(t('events.handed_on', { name: who })); nav.run(() => eventView(id), 'again');
      } }, field('events.hand_on', pick), h('button', { class: 'btn small', i18n: 'events.hand_on_button' }));
    }
  }

  let orgAdd = null;
  if (canManage) {
    const handle = h('input', { placeholder: '@handle', maxlength: 31 });
    orgAdd = h('form', { class: 'search', onsubmit: async e => {
      e.preventDefault(); const p = await profileByHandle(handle.value);
      if (!p) return flash(t('contacts.no_match'), 'bad');
      const { error } = await sb.from('event_organizers').insert({ event_id: id, profile_id: p.id });
      if (error && error.code !== '23505') return fail(error); nav.run(() => eventView(id), 'again');
    } }, field('events.add_organizer', handle), h('button', { class: 'btn small', i18n: 'common.add' }));
  }

  const lookInfo = { ev, host: eventHost(biz, ev._host), house: !!(biz && biz.is_house), url: eventUrl(id) };
  const { el: lookEl } = posterBlock(lookInfo, { cssWidth: 540 });
  // "Thu 10 Dec · 10pm–2am": the end is just a time when it's within a day of the start
  const shortDate = shortWhen(ev.starts_at, ev.timezone) + (!ev.ends_at ? '' : new Date(ev.ends_at) - new Date(ev.starts_at) < 864e5 ? '–' + shortWhen(ev.ends_at, ev.timezone).split(' · ').pop() : ' – ' + shortWhen(ev.ends_at, ev.timezone));
  const personLink = pid => isFormer(people[pid]) ? h('span', { text: fullName(people[pid]) }) : people[pid] ? h('a', { href: memberHref(people[pid]), text: fullName(people[pid]) }) : h('span', { text: '—' });
  const joinNodes = nodes => nodes.flatMap((n, i) => i ? [', ', n] : [n]);
  const calendar = () => {
    const stamp = d => new Date(d).toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
    const esc = v => String(v || '').replace(/\\/g, '\\\\').replace(/\n/g, '\\n').replace(/([,;])/g, '\\$1');
    const end = ev.ends_at || new Date(new Date(ev.starts_at).getTime() + 3 * 3600e3).toISOString();
    const lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Familiar Strangers//Events//EN', 'BEGIN:VEVENT', 'UID:' + ev.id + '@familiarstrangers.org',
      'DTSTAMP:' + stamp(Date.now()), 'DTSTART:' + stamp(ev.starts_at), 'DTEND:' + stamp(end), 'SUMMARY:' + esc(titleOf(ev)),
      'LOCATION:' + esc([ev.venue, ev.address, ev.city].filter(Boolean).join(', ')), 'URL:' + eventUrl(id), 'END:VEVENT', 'END:VCALENDAR'];
    const a = h('a', { href: URL.createObjectURL(new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/calendar' })), download: (titleOf(ev) || 'event').replace(/[^\p{L}\p{N}]+/gu, '-').slice(0, 40) + '.ics' });
    document.body.append(a); a.click(); a.remove(); track('event_calendar', id);
  };
  const hostInvites = canManage && !isPast && !ev.cancelled ? await hostInvitesBlock(id, ev, biz, () => nav.run(() => eventView(id), 'again')) : null;
  if (hostInvites) hostInvites.id = 'invites';
  // Host tools, together, only for hosts
  const hostBox = canManage ? h('div', { class: 'hostbox' }, h('span', { class: 'ltag', i18n: 'events.you_host' }),
    h('div', { class: 'btns' },
      h('a', { class: 'btn small ghost withicon', href: '#/event/' + id + '/edit' }, icon('pen', 16), h('span', { i18n: 'common.edit' })),
      hostInvites || insights ? h('a', { class: 'btn small ghost', href: '#/event/' + id, onclick: e => { e.preventDefault(); (document.getElementById('invites') || document.querySelector('.insights')).scrollIntoView({ behavior: 'smooth' }); }, i18n: 'events.invites_numbers' }) : null,
      series ? h('a', { class: 'btn small ghost', href: '#/series/' + series.id, i18n: 'series.edit' }) : null),
    series && !isPast ? h('button', { type: 'button', class: 'link danger', i18n: ev.cancelled ? 'series.uncancel' : 'series.cancel_night', onclick: async () => {
      if (!ev.cancelled && !confirm(t('series.cancel_confirm'))) return;
      const { error } = await sb.from('events').update({ cancelled: !ev.cancelled }).eq('id', id);
      if (error) return fail(error); nav.run(() => eventView(id), 'again'); } }) : null) : null;
  page(backLink('#/events', t('events.heading')),
    h('section', { class: 'card pinned evpage' },
    h('h1', { text: titleOf(ev) }),
    h('p', { class: 'when strong', text: shortDate }),
    biz ? h('p', {}, ...(() => { const [a, b] = t('events.hosted_by', { name: '\u0000' }).split('\u0000'); return [a, h('a', { href: '#/b/' + biz.handle, text: biz.name }), b]; })()) : null,
    // only for those who run it and its business's team, the same people as Share; a guest is never told (hidden events 04)
    ev.visibility === 'hidden' && mayShare ? h('p', { class: 'hint evhidden', i18n: 'events.visibility_hidden' }) : null,
    ev.cancelled ? h('p', { class: 'banner', i18n: series ? 'series.cancelled_night' : 'evpage.cancelled' }) : null,
    ev.venue || ev.address ? h('p', {}, ev.venue ? (venueBiz ? h('a', { href: '#/b/' + venueBiz.handle }, h('strong', { text: ev.venue })) : h('strong', { text: ev.venue })) : null, ev.venue && ev.address ? h('br') : null,
      ev.address || mapUrl ? h('a', { href: mapUrl, target: '_blank', rel: 'noopener', text: [ev.address, ev.city].filter(Boolean).join(', ') || t('place.open_map') }) : null) : null,
    h('div', { class: 'btns' },
      mayShare ? h('a', { class: 'btn small ghost withicon', href: '#/event/' + id + '/card' }, icon('share', 16), h('span', { i18n: 'common.share' })) : null,
      isPast || ev.cancelled ? null : h('button', { type: 'button', class: 'btn small ghost withicon', onclick: calendar }, icon('calendar', 16), h('span', { i18n: 'events.add_calendar' }))),
    lookEl,
    descOf(ev) ? h('p', { class: 'typed pre', text: descOf(ev) }) : null,
    linksList(ev.links),
    partnersStrip(ev.partners),
    h('p', { class: 'hint' }, t('events.organizers') + ': ', ...joinNodes([...new Set(organizerIds)].map(personLink))),
    isPast || ev.cancelled ? null : [h('h2', { i18n: 'rsvp.heading' }),
      h('div', { class: 'seg rsvp-seg', role: 'radiogroup', 'aria-label': t('rsvp.heading') }, rsvpBtn('going'), rsvpBtn('maybe'), rsvpBtn('not_going')),
      h('label', { class: 'ch' }, showMe, h('span', { i18n: 'rsvp.show_me' })),
      !showMe.checked ? h('p', { class: 'hint', i18n: 'rsvp.anonymous_note' }) : null,
      mine?.status === 'going' ? h('a', { class: 'btn block', href: '#/card' }, icon('profile'), h('span', { i18n: 'rsvp.show_at_door' })) : null],
    seriesBox,
    h('h2', { i18n: isPast ? 'rsvp.who_went' : 'rsvp.whos_going' }),
    h('p', {}, ...(goingPublic.length ? joinNodes(goingPublic.map(r => personLink(r.profile_id))) : ['—']), others > 0 && !canManage ? ' ' + t('rsvp.and_others', { count: others }) : ''),
    mine?.status === 'going' || isPast ? await metList({ event_id: id }) : null,
    hostBox,
    insights,
    hostInvites,
    canManage ? h('div', { class: 'door' }, h('h2', { i18n: 'host.door_list' }),
      h('ul', { class: 'plain' }, goingAll.map(r => h('li', { class: 'person' }, personLink(r.profile_id),
        r.checked_in_at ? h('span', { class: 'pill', i18n: 'host.checked_in' }) :
          h('button', { class: 'btn small ghost', i18n: 'host.check_in', onclick: async e => {
            const btn = e.currentTarget; btn.disabled = true;
            const { error } = await sb.rpc('check_in', { p_event: id, p_profile: r.profile_id });
            if (error) { btn.disabled = false; return fail(error); }
            track('check_in', id);
            // this guest's row and the count only, as a full reload would draw them: the host stays where they are in
            // the list, and nothing is read again (review-fixes 23)
            r.checked_in_at = new Date().toISOString();
            btn.replaceWith(h('span', { class: 'pill', i18n: 'host.checked_in' }));
            if (checkedLine) checkedLine.textContent = t('ins.checked_in', { n: ++checkedIn }); } })))), orgAdd, handOn) : null));
  if (insightMap) cityHeat(insightMap, insightCities, loadLeaflet, baseMap);
}

// One of your own log entries
async function logView(id) {
  const nav = here(), { page } = nav;
  const { data: l, error } = await sb.from('my_log_events').select('*').eq('id', id).single();
  if (error) return fail(error);
  const f = { name: h('input', { required: true, maxlength: 200, value: l.name }), date: h('input', { type: 'date', required: true, value: l.happened_on }),
    place: h('input', { maxlength: 200, value: l.place || '' }), notes: h('textarea', { rows: 3, maxlength: 2000, value: l.notes || '' }) };
  const edit = h('details', {}, h('summary', { class: 'link', i18n: 'log.edit' }),
    h('form', { onsubmit: async e => {
      e.preventDefault();
      const { error } = await sb.from('my_log_events').update({ name: f.name.value.trim(), happened_on: f.date.value, place: f.place.value.trim() || null, notes: f.notes.value.trim() || null }).eq('id', id);
      if (error) return fail(error); flash(t('common.saved')); nav.run(() => logView(id), 'again');
    } }, field('log.name', f.name), h('div', { class: 'row' }, field('log.date', f.date), field('log.place', f.place)), field('contacts.note', f.notes),
      h('div', { class: 'btns' }, h('button', { class: 'btn small', i18n: 'common.save' }),
        h('button', { type: 'button', class: 'link', i18n: 'common.delete', onclick: async () => {
          if (!confirm(t('log.delete_confirm'))) return; await sb.from('my_log_events').delete().eq('id', id); location.hash = '#/events'; } }))));
  page(backLink('#/events', t('events.heading')), h('section', { class: 'card pinned' },
    h('p', { class: 'when', text: dayOf(l.happened_on) }), h('h1', { text: l.name }),
    h('p', { class: 'hint', text: [l.place, t('log.yours')].filter(Boolean).join(' · ') }),
    l.notes ? h('p', { class: 'pre', text: l.notes }) : null,
    await metList({ log_event_id: id }), h('hr', { class: 'rule' }), edit,
    null));
}

// ---------- businesses ----------
// Businesses (ticket 05): a view of Contacts drawn with the shared table part, like People: Name, Part of, City, Your role,
// Following; chips All / Following / Yours with counts. #/contacts/businesses/following and /yours open on their chip.
// Every business you can see comes in one query, so sorting, search and counts happen here, not on the server.
// Offices stay findable under their main business: sorted by name, an office comes straight after its main business,
// and searching a business's name finds its offices too. A row opens the business's page.
// Each load is tried twice. A failed load never looks like "none": if the businesses themselves can't be loaded, a
// line and Try again; if which ones you follow or work at can't be, every business still shows, with the line, and
// Following or Yours shows no count and no "none" text.
async function businessesView(which) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const [{ data: all, error }, { data: myTeams, error: teamsErr }, { data: follows, error: followsErr }] = await Promise.all([
    readTwice(() => sb.from('businesses').select('id,name,handle,city,parent_id,logo_path').order('name')),
    readTwice(() => sb.from('business_members').select('business_id,role').eq('profile_id', me.id)),
    readTwice(() => sb.from('business_follows').select('business_id').eq('profile_id', me.id))]);
  [error, teamsErr, followsErr].filter(Boolean).forEach(e => console.error(e));
  const retryLine = key => h('div', { class: 'bizfailed listsfailed', role: 'alert' }, h('p', { class: 'typed', i18n: key }),
    h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => businessesView(which)) }));
  if (error || !all) {
    return page(h('section', { class: 'card pinned' }, pageHead('contacts.heading'), contactsBar('businesses'), retryLine('biz.load_failed')));
  }
  const unknown = { yours: !!teamsErr, following: !!followsErr };   // chips whose list couldn't be loaded
  const adminOf = new Set((myTeams || []).filter(x => x.role === 'admin').map(x => x.business_id));
  const roleOf = Object.fromEntries((myTeams || []).map(x => [x.business_id, x.role]));
  const followed = new Set((follows || []).map(x => x.business_id));
  const byId = Object.fromEntries(all.map(b => [b.id, b]));
  const parentOf = b => (b.parent_id && byId[b.parent_id]) || null;
  const rowsAll = all.map(b => ({ id: b.id, name: b.name, handle: b.handle, city: b.city || '', logo_path: b.logo_path || (parentOf(b) || {}).logo_path,
    parent: parentOf(b) ? parentOf(b).name : '', parent_handle: parentOf(b) ? parentOf(b).handle : null,
    role: roleOf[b.id] || null, following: followed.has(b.id) }));
  const low = v => String(v || '').toLowerCase();
  const inChip = (r, k) => k === 'all' || (k === 'following' ? r.following : !!r.role);
  const hit = (r, q) => !q || low([r.name, r.handle, r.city, r.parent].join(' ')).includes(q);
  // what each heading sorts by; the first value is the column itself (empty sorts last either way), the rest break ties
  const sortVal = {
    name: r => [low(r.parent || r.name), r.parent ? 1 : 0, low(r.name)],
    parent: r => [low(r.parent), low(r.name)], city: r => [low(r.city), low(r.name)],
    role: r => [r.role === 'admin' ? 'a' : r.role ? 'b' : '', low(r.name)], following: r => [r.following ? 'a' : '', low(r.name)] };
  const cmp = (key, dir) => (x, y) => {
    const a = sortVal[key](x), b = sortVal[key](y);
    for (let i = 0; i < a.length; i++) {
      if (a[i] === b[i]) continue;
      if (i === 0 && (a[i] === '' || b[i] === '')) return a[i] === '' ? 1 : -1;
      return (a[i] < b[i] ? -1 : 1) * (dir === 'desc' && i === 0 ? -1 : 1);
    }
    return 0;
  };
  const rolePill = r => r.role ? h('span', { class: 'pill small', i18n: r.role === 'admin' ? 'biz.admin' : 'biz.team_member' }) : null;
  const followPill = r => r.following ? h('span', { class: 'pill small following' }, star(true, 11), h('span', { i18n: 'biz.following_pill' })) : null;
  const nameCell = r => h('span', { class: 'ct-name bz-name' }, logoBox(r.logo_path, r.name),
    h('span', { class: 'ct-who' }, h('a', { href: '#/b/' + encodeURIComponent(r.handle) }, h('strong', { text: r.name })),
      r.parent ? h('span', { class: 'sub hint', text: t('biz.part_of', { name: r.parent }) }) : null));
  const columns = [
    { key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: nameCell },
    { key: 'parent', label: t('biz.parent'), sort: 'parent', cell: r => r.parent_handle ? h('a', { href: '#/b/' + encodeURIComponent(r.parent_handle), text: r.parent }) : '—' },
    { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' },
    { key: 'role', label: t('biz.col_role'), sort: 'role', cell: r => rolePill(r) || '—' },
    { key: 'following', label: t('biz.chip_following'), sort: 'following', cell: r => followPill(r) || '—' }];
  const table = dataTable({
    id: 'businesses', user: me.id,
    statuses: [{ key: 'all', label: t('biz.chip_all') },
      { key: 'following', label: h('span', { class: 'withstar' }, star(true, 12), ' ', t('biz.chip_following')) },
      { key: 'yours', label: t('biz.chip_yours') }],
    status: ['following', 'yours'].includes(which) ? which : 'all',
    searchLabel: t('biz.search'),
    columns, sort: { key: 'name', dir: 'asc' }, reorder: true, resize: true,
    rowName: r => r.name,
    fetch: async s => {
      const q = low(s.q), rows = rowsAll.filter(r => hit(r, q) && inChip(r, s.status)).sort(cmp(sortVal[s.sort] ? s.sort : 'name', s.dir));
      const counts = Object.fromEntries(['all', 'following', 'yours'].map(k => [k, unknown[k] ? null : rowsAll.filter(r => inChip(r, k)).length]));
      return { counts, total: rows.length, rows: rows.slice(s.offset, s.offset + s.limit) };
    },
    phone: r => h('span', { class: 'ct-side' }, rolePill(r), followPill(r), r.city ? h('span', { class: 'hint', text: r.city }) : null),
    empty: s => unknown[s.status] ? t('biz.some_failed') : s.q ? t('biz.none_match') : s.status === 'following' ? t('biz.none_following') : s.status === 'yours' ? t('biz.mine_none') : t('biz.empty'),
    onData: () => {
      const s = table && table.state; if (!s) return;
      const want = '#/contacts/businesses' + (s.status && s.status !== 'all' ? '/' + s.status : '');
      nav.address(want);   // never once the member has moved on
    }
  });
  // a tap anywhere on a row (not on a link or button in it) opens the business's page
  table.addEventListener('click', e => {
    if (e.target.closest('a,button,input,select,label,.dt-menu')) return;
    const el = e.target.closest('tr[data-id], li.dt-prow[data-id]'); const b = el && byId[el.getAttribute('data-id')];
    if (b) location.hash = '#/b/' + b.handle;
  });
  const f = { name: h('input', { required: true, maxlength: 120 }), handle: h('input', { required: true, maxlength: 31 }),   // no pattern: a handle that won't do gets our words, not the browser's
    city: h('input', { maxlength: 120 }), parent: h('select', {}, h('option', { value: '', i18n: 'biz.no_parent' }), all.filter(b => !b.parent_id && adminOf.has(b.id)).map(b => h('option', { value: b.id, text: b.name }))) };
  const err = h('p', { class: 'error' });
  let making = false;
  // On the way to a new event or promo (ticket 11): say where making it leads, and keep the form open after a reload
  const detour = peekDetour();
  const detourLine = detour ? h('p', { class: 'typed detourline', i18n: detour.kind === 'event' ? 'biz.then_event' : 'biz.then_promo' }) : null;
  const create = panel(h('h2', { i18n: 'biz.create' }),
    h('form', { onsubmit: async e => {
      e.preventDefault(); if (making) return; err.textContent = '';
      const handle = cleanHandle(f.handle.value);
      if (!/^[A-Za-z0-9_]{2,30}$/.test(handle)) { err.textContent = t('profile.handle_invalid'); return; }
      const btn = e.target.querySelector('button.btn'); making = true; btn.disabled = true;   // one make at a time
      const { error } = await sb.from('businesses').insert({ name: f.name.value.trim(), handle, city: f.city.value.trim() || null, parent_id: f.parent.value || null, created_by: me.id });
      if (error) { making = false; btn.disabled = false; if (error.code === '23505') { err.textContent = t('profile.handle_taken'); return; } return fail(error); }
      myBizAt = 0; track('business_new');   // you're its admin: My businesses checks again
      await afterNewBusiness(handle);   // its dashboard, or the event or promo form you came from (ticket 11)
    } }, detourLine, h('p', { class: 'hint', i18n: 'biz.what_counts' }), field('biz.name', f.name), field('profile.handle', h('span', { class: 'at' }, '@', f.handle), 'profile.handle_hint'),
      h('div', { class: 'row' }, field('profile.city', f.city), field('biz.parent', f.parent, 'biz.parent_hint')), err,
      h('button', { class: 'btn', i18n: 'biz.create_button' })));
  page(h('section', { class: 'card pinned' },
    pageHead('contacts.heading', h('button', { type: 'button', class: 'btn small ghost withicon', onclick: () => { toggle(create)(); if (create.hidden) dropDetour(); } }, icon('plus', 16), h('span', { i18n: 'biz.create_short' }))),
    contactsBar('businesses'),
    create,
    h('p', { class: 'hint', i18n: 'biz.intro' }),
    teamsErr || followsErr ? retryLine('biz.some_failed') : null,
    table));
  if (which === 'new' || detour) toggle(create)();   // "+ Add a business" in the menu opens the form, as does a detour
}

// A business shown full screen with its QR, so people can scan it and choose to follow
function businessCardView(b) {
  const nav = here(), { page } = nav;
  const url = new URL('business.html?h=' + encodeURIComponent(b.handle), location.href).toString();   // the public page, open without signing in
  track('share_show', 'business');
  const canvas = qrCanvas(url, 240);
  nav.show('#/b/' + b.handle, t('biz.showing', { name: b.name }),
    h('section', { class: 'card pinned center showcard' },
      h('div', { class: 'mycard-head' }, logoBox(b.logo_path, b.name, 'lg'),
        h('div', { class: 'mycard-id' }, h('h1', { class: 'profname', text: b.name }), h('p', { class: 'hint', text: ['@' + b.handle, b.city].filter(Boolean).join(' · ') }))),
      canvas,
      h('p', { class: 'scanline', text: t('biz.scan', { name: b.name }) })),
    shareTools(url, b.name, canvas, b.handle + '-qr.png', 'biz.print_poster', null, null, 'business'));
}

// A business keeps every handle it has held (ticket 19), so a link or printed QR with an old one still opens it: when
// no business has the handle now, public_business finds the one that held it and the page moves to its current handle.
// Returns true if it moved; false if no business ever held it; an error if that couldn't be checked.
async function toCurrentHandle(nav, handle, rest) {
  if (isUuid(handle)) return false;
  const { data, error } = await readTwice(() => sb.rpc('public_business', { p_handle: handle }));
  if (error) return error;
  if (!data || !data.handle || data.handle.toLowerCase() === String(handle).toLowerCase()) return false;
  nav.swap(rest(data.handle)); return true;
}
// The "not found" page, unless the handle is an old one (then it moves on), or that couldn't be checked (Try again).
async function bizMissing(handle, rest, retry, card) {   // card: its card's address, so it's said where the card would be
  const nav = here(), page = card ? (...kids) => nav.instead(t('biz.showing', { name: decodeOr(handle) || '' }), ...kids) : nav.page;
  const moved = await toCurrentHandle(nav, handle, rest);
  if (moved === true) return;
  if (moved) { console.error(moved); return page(h('section', { class: 'card pinned', role: 'alert' }, h('p', { class: 'typed', i18n: 'bizpage.load_failed' }),
    h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: retry }))); }
  page(h('section', { class: 'card pinned' }, h('p', { i18n: 'biz.not_found' })));
}

async function businessView(handle, mode) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: rows, error } = await (isUuid(handle) ? sb.from('businesses').select('*').eq('id', handle) : sb.from('businesses').select('*').ilike('handle', handle)).limit(1);
  if (error && mode === 'card') return nav.instead(t('biz.showing', { name: decodeOr(handle) || '' }), h('section', { class: 'card pinned', role: 'alert' }, h('p', { class: 'typed', i18n: 'bizpage.load_failed' }),
    h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => businessView(handle, mode)) })));
  if (error) return fail(error);
  const b = rows && rows[0]; if (!b) return nav.run(() => bizMissing(handle, hd => '#/b/' + encodeURIComponent(hd) + (mode ? '/' + mode : ''), () => nav.run(() => businessView(handle, mode)), mode === 'card'));
  if (mode === 'card') return nav.run(() => businessCardView(b));
  const [{ data: team, error: teamErr }, { data: follow }, { data: parent }, { data: offices }, { data: evs, error: evsErr }, { data: followers }] = await Promise.all([
    readTwice(() => sb.from('business_members').select('*').eq('business_id', b.id)),
    sb.from('business_follows').select('*').eq('business_id', b.id).eq('profile_id', me.id).maybeSingle(),
    b.parent_id ? sb.from('businesses').select('id,name,handle,logo_path').eq('id', b.parent_id).single() : { data: null },
    sb.from('businesses').select('id,name,handle,city,logo_path').eq('parent_id', b.id).order('name'),
    readTwice(() => sb.from('events').select('id,title,translations,starts_at,timezone,venue,city,series_id,cancelled,poster_path').eq('business_id', b.id).order('starts_at', { ascending: false })),
    sb.rpc('business_follower_count', { b: b.id })]);
  // Who's on the team decides what this member may do here. If that couldn't be read, say so with Try again: never
  // redirect, or leave out Manage, on a guess.
  if (teamErr || !team) {
    console.error(teamErr);
    return page(backLink('#/contacts/businesses', t('nav.businesses')), h('section', { class: 'card pinned' }, h('h1', { text: b.name }),
      h('div', { class: 'bizfailed listsfailed', role: 'alert' }, h('p', { class: 'typed', i18n: 'biz.team_failed' }),
        h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => businessView(handle, mode)) }))));
  }
  if (evsErr) console.error(evsErr);
  const people = await profilesById((team || []).map(m => m.profile_id));
  const isAdmin = (team || []).some(m => m.profile_id === me.id && m.role === 'admin');
  const myRole = (team || []).find(m => m.profile_id === me.id);
  // The tools live on the dashboard (ticket 10). Admin-only screens send the rest of the team to the dashboard, and the
  // dashboard sends anyone outside the team to the public page; old links to each tool keep working.
  if ((['manage', 'contacts'].includes(mode) && !myRole) || (['inbox', 'edit', 'team', 'new-event'].includes(mode) && !isAdmin)) {
    nav.swap('#/b/' + b.handle + (myRole ? '/manage' : '')); return;
  }
  if (mode === 'manage') return nav.run(() => businessDashboardView(b, isAdmin ? 'admin' : 'team', team, evsErr ? null : evs || []));
  if (mode === 'contacts') return nav.run(() => businessContactsView(b, isAdmin ? 'admin' : 'team'));
  if (mode === 'team') return nav.run(() => businessTeamView(b, team || [], people, offices || [], handle));
  if (mode === 'inbox') return nav.run(() => businessInboxView(b));
  // Sender stats (W5a): the business's team, or an app admin
  const onTeam = (team || []).some(m => m.profile_id === me.id) || appAdmin();
  if (mode === 'stats') return nav.run(() => route()[3] ? wirePromoStatsView(b, route()[3], onTeam) : wireStatsView(b, onTeam));
  // W5b: the business's promos (drafts and sent), and New promo
  if (mode === 'promos') return nav.run(() => wirePromosView(b, onTeam));
  // Its public boards, and what it has on the News wire
  const [{ data: bizBoards }, { data: onWire }] = await Promise.all([
    sb.rpc('business_boards', { p_business: b.id }),
    sb.rpc('business_wire_summary', { p_business: b.id })]);
  const evIdsHere = (evs || []).map(e => e.id);
  const { data: myR } = evIdsHere.length ? await sb.from('rsvps').select('event_id').eq('profile_id', me.id).eq('status', 'going').in('event_id', evIdsHere) : { data: [] };
  const myRsvps = new Set((myR || []).map(r => r.event_id));

  if (mode === 'edit' && isAdmin) {
    const f = { name: h('input', { required: true, maxlength: 120, value: b.name }), city: h('input', { maxlength: 120, value: b.city || '' }),
      isVenue: h('input', { type: 'checkbox', checked: !!b.is_venue }), address: h('input', { maxlength: 300, value: b.address || '' }),
      description: h('textarea', { rows: 4, maxlength: 2000, value: b.description || '' }) };
    const links = linksEditor(b.links);
    const bizPlace = placePicker({ address: f.address, city: f.city, initial: { lat: b.lat, lng: b.lng }, withVenues: false });
    const logo = imageField({ label: 'biz.logo', path: b.logo_path, mode: 'fit', max: 800, keepAlpha: true, shape: 'logo', hint: 'biz.logo_hint' });
    return page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned' }, h('h1', { i18n: 'biz.edit' }),
      h('form', { 'data-guard': '#/b/' + b.handle + '/manage', onsubmit: async e => {
        e.preventDefault();
        let logo_path; try { logo_path = await logo.commit('b', b.id); } catch (x) { return fail(x); }
        const pv = bizPlace.value();
        const { error } = await sb.from('businesses').update({ name: f.name.value.trim(), city: f.city.value.trim() || null, description: f.description.value.trim() || null, links: links.value(), logo_path,
          is_venue: f.isVenue.checked, address: f.address.value.trim() || null, lat: pv.lat, lng: pv.lng }).eq('id', b.id);
        if (error) return fail(error); flash(t('common.saved'));
        myBizAt = 0; e.target.dispatchEvent(new Event('saved')); location.hash = '#/b/' + b.handle + '/manage';   // a new name shows in the menu at once
      } }, logo, field('biz.name', f.name), field('biz.description', f.description), links,
        h('h2', { i18n: 'biz.location' }),
        h('label', { class: 'ch' }, f.isVenue, h('span', { i18n: 'biz.is_venue' })),
        bizPlace, field('events.address', f.address), field('profile.city', f.city),
        h('div', { class: 'btns' }, h('button', { class: 'btn', i18n: 'common.save' }), h('a', { class: 'btn ghost', href: '#/b/' + b.handle + '/manage', i18n: 'common.cancel' })))),
      businessWireSection(b, fail, flash));
  }
  if (mode === 'new-event' && isAdmin) {
    return page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'events.new' }), h('p', { class: 'hint', text: b.name }),
      eventForm(null, async (row, form) => {
        const rep = row._repeat, until = row._until, m = row._media; delete row._repeat; delete row._until; delete row._media;
        const withMedia = async (prefix, id, table) => {
          try {
            const upd = { poster_path: await m.poster.commit(prefix, id), partners: await m.partners.commit(prefix, id) };
            if (upd.poster_path || upd.partners.length) { const { error } = await sb.from(table).update(upd).eq('id', id); if (error) throw error; }
          } catch (x) { fail(x); }
        };
        if (rep) {
          const st = new Date(row.starts_at), en = row.ends_at ? new Date(row.ends_at) : new Date(st.getTime() + 3 * 3600e3);
          const pad = n => String(n).padStart(2, '0');
          const { data: sr, error } = await sb.from('event_series').insert({ business_id: b.id, host_id: me.id, title: row.title, description: row.description,
            venue: row.venue, address: row.address, city: row.city, venue_business_id: row.venue_business_id, lat: row.lat, lng: row.lng, links: row.links, visibility: row.visibility, email_guests: row.email_guests, capacity: row.capacity, timezone: row.timezone,
            start_time: pad(st.getHours()) + ':' + pad(st.getMinutes()), duration_minutes: Math.min(1440, Math.max(15, Math.round((en - st) / 60000))),
            every_weeks: rep, starts_on: isoDay(st), ends_on: until, look: row.look, poster_line: row.poster_line }).select('id').single();
          if (error) return fail(error);
          await withMedia('s', sr.id, 'event_series'); form.dispatchEvent(new Event('saved'));
          const { data: first } = await sb.from('events').select('id').eq('series_id', sr.id).order('starts_at').limit(1);
          location.hash = first && first[0] ? '#/event/' + first[0].id : '#/b/' + b.handle; return;
        }

        const { data, error } = await sb.from('events').insert(Object.assign(row, { host_id: me.id, business_id: b.id })).select('id').single();
        if (error) return fail(error); track('event_create', data.id); await withMedia('e', data.id, 'events'); form.dispatchEvent(new Event('saved')); location.hash = '#/event/' + data.id; }, b),
      h('p', {}, h('a', { href: '#/b/' + b.handle + '/manage', i18n: 'common.cancel' }))));
  }

  // Follow and "what you hear from" (7c, canvas "Business page: pink star, menu closes outside"). Follow is one tap; the
  // Following button stays outlined with the star filled deep pink, and opens switches that save straight away, with
  // Stop following in red at the bottom. The menu closes on a tap outside and with Escape.
  const swRow = (key, on, onchange, hintKey) => { const box = h('input', { type: 'checkbox', role: 'switch', checked: !!on, onchange });
    return h('label', { class: 'switchrow' }, h('span', { class: 'swlabel' }, h('span', { i18n: key }), hintKey ? h('span', { class: 'hint', i18n: hintKey }) : null), box, h('span', { class: 'sw', 'aria-hidden': 'true' })); };
  const setCols = async (cols, box) => {
    box.disabled = true;
    const { error } = await sb.from('business_follows').update(cols).eq('business_id', b.id).eq('profile_id', me.id);
    box.disabled = false;
    if (error) { box.checked = !box.checked; return fail(error); }
    Object.assign(follow, cols); track('follow_business_change', b.handle); flash(t('common.saved'));
  };
  const followMenu = h('div', { class: 'menu-pop followmenu', role: 'menu' });
  let promosOn = null;
  const drawFollowMenu = () => followMenu.replaceChildren(
    h('p', { class: 'lbl', text: t('biz.hear_from_name', { name: b.name }) }),
    swRow('biz.sw_invites', follow.event_invites, e => setCols({ event_invites: e.target.checked }, e.target)),
    swRow('biz.sw_news', follow.news, e => setCols({ news: e.target.checked }, e.target)),
    promosOn === null ? null : swRow('biz.sw_promos', promosOn, async e => {
      const box = e.target; box.disabled = true;
      const { error } = await sb.rpc('wire_follow_set', { p_sender_kind: 'business', p_sender_id: b.id, p_setting: box.checked ? (follow.promos || 'everything') : 'off', p_business: null, p_source: 'business_page' });
      box.disabled = false;
      if (error) { box.checked = !box.checked; return fail(error); }
      promosOn = box.checked; track('wire_promos_business', box.checked ? 'on' : 'off'); flash(t('common.saved')); }, 'biz.sw_promos_hint'),
    swRow('biz.sw_jobs', follow.jobs || follow.creative, e => setCols({ jobs: e.target.checked, creative: e.target.checked }, e.target)),
    h('button', { type: 'button', class: 'link stopfollow', i18n: 'hear.stop_following', onclick: async () => {
      const { error } = await sb.from('business_follows').delete().eq('business_id', b.id).eq('profile_id', me.id);
      if (error) return fail(error); track('unfollow_business', b.handle); nav.run(() => businessView(handle)); } }));
  const loadPromos = async () => {
    if (promosOn !== null) return;
    const { data } = await sb.rpc('my_wire_following');
    const row = ((data && data.businesses) || []).find(x => x.id === b.id);
    promosOn = !(row && row.muted); drawFollowMenu();
  };
  let followCtl;
  if (follow) {
    drawFollowMenu();
    followCtl = dropdown(h('button', { type: 'button', class: 'btn small ghost withicon followbtn' }, star(true, 16), h('span', { i18n: 'biz.following_short' }), icon('down', 14)), followMenu, loadPromos);
  } else {
    followCtl = h('button', { type: 'button', class: 'btn small ghost withicon followbtn', onclick: async e => {
      e.currentTarget.disabled = true;
      const { error } = await sb.from('business_follows').upsert({ business_id: b.id, profile_id: me.id, event_invites: true, news: false, jobs: false, creative: false });
      if (error) { e.currentTarget.disabled = false; return fail(error); }
      track('follow_business', b.handle); flash(t('biz.followed_now', { name: b.name }), 'ok'); nav.run(() => businessView(handle));
    } }, star(false, 16), h('span', { i18n: 'biz.follow' }));
  }

  // The team, as anyone sees it; changing it is on the Team screen (businessTeamView)
  const teamList = h('ul', { class: 'plain' }, (team || []).slice().sort((x, y) => (x.role === 'admin' ? -1 : 1)).map(m => {
    const p = people[m.profile_id]; if (!p) return null;
    return h('li', { class: 'person' }, avatar(p), h('a', { href: memberHref(p) }, h('strong', { text: fullName(p) })), m.title ? h('span', { class: 'hint', text: m.profile_id === me.id ? ownRole(m.role_id, m.title) : m.title }) : null,
      m.role === 'admin' ? h('span', { class: 'pill', i18n: 'biz.admin' }) : null);
  }));
  // A business page is a static profile (Tim, 5 Dec): who they are, then links out to what they're up to.
  const nowIso = new Date(Date.now() - 12 * 3600e3).toISOString();
  const coming = collapseSeries((evs || []).filter(e => e.starts_at >= nowIso && !e.cancelled));
  const wentTo = (evs || []).filter(e => e.starts_at < nowIso && myRsvps.has(e.id)).length;
  const linkedLines = [
    follow ? t('biz.linked_follow') : null,
    myRole ? t(myRole.role === 'admin' ? 'biz.linked_admin' : 'biz.linked_team') : null,
    wentTo ? t('biz.linked_went', { count: wentTo }) : null].filter(Boolean);

  page(backLink('#/contacts/businesses', t('nav.businesses')), h('section', { class: 'card pinned' },
    parent ? h('nav', { class: 'crumbs', 'aria-label': t('biz.office_of') }, h('a', { href: '#/b/' + parent.handle, text: parent.name }), h('span', { 'aria-hidden': 'true', text: ' › ' }), h('span', { text: b.name })) : null,
    h('div', { class: 'headrow bizhead' }, h('div', { class: 'who' }, logoBox(b.logo_path || (parent && parent.logo_path), b.name, 'lg'), h('div', {}, h('h1', { text: b.name }), parent ? h('span', { class: 'pill', i18n: 'biz.office' }) : null)),
      h('div', { class: 'actions' }, followCtl,
        h('a', { class: 'btn small ghost withicon', href: '#/b/' + b.handle + '/card' }, icon('share', 16), h('span', { i18n: 'common.share' })),
        myRole ? h('a', { class: 'btn small withicon', href: '#/b/' + b.handle + '/manage' }, icon('settings', 16), h('span', { i18n: 'biz.manage' })) : null)),
    h('p', { class: 'hint', text: ['@' + b.handle, b.city, t('biz.followers', { count: followers || 0 })].filter(Boolean).join(' · ') }),
    b.description ? h('p', { class: 'pre', text: b.description }) : null,
    linksList(b.links),

    h('h2', { i18n: 'biz.on_the_go' }),
    h('ul', { class: 'plain golinks' },
      h('li', {}, evsErr ? h('span', { class: 'hint', i18n: 'biz.events_failed' }) : coming.length
        ? h('a', { class: 'iconlink', href: '#/events/by/' + b.handle }, icon('events', 16), h('span', { text: t('biz.events_coming', { count: coming.length }) }))
        : h('span', { class: 'hint' }, h('span', { i18n: 'biz.no_events_coming' }), (evs || []).length ? [' · ', h('a', { href: '#/events/by/' + b.handle, i18n: 'biz.see_past' })] : null)),
      (bizBoards || []).map(bd => h('li', {}, h('a', { class: 'iconlink', href: '#/boards/' + bd.id }, icon('boards', 16), h('span', { text: bd.name })),
        h('span', { class: 'hint', text: ' · ' + t(bd.members === 1 ? 'boards.n_members_one' : 'boards.n_members', { count: bd.members }) }))),
      // News wire (W4): its promos that reach you this month, and the latest
      onWire && onWire.count ? h('li', {}, h('a', { class: 'iconlink', href: '#/wire/b/' + b.id }, icon('wire', 16), h('span', { i18n: 'biz.on_wire' })),
        h('span', { class: 'hint', text: ' · ' + t(onWire.count === 1 ? 'biz.wire_month_one' : 'biz.wire_month', { count: onWire.count })
          + (onWire.latest ? ' · ' + t('biz.wire_latest', { title: onWire.latest.title || t('wire.untitled') }) : '') })) : null),

    (offices || []).length ? [h('h2', { text: t(offices.length === 1 ? 'biz.offices_one' : 'biz.offices_count', { count: offices.length }) }), officeList(b, offices)] : null,
    // Familiar Strangers admins who aren't on the team could always reach a business's promos and stats from here
    appAdmin() && !myRole ? h('p', { class: 'btns appadmin-tools' },
      h('a', { class: 'btn small ghost withicon', href: '#/b/' + b.handle + '/promos' }, icon('pen', 16), h('span', { i18n: 'wedit.your_promos' })),
      h('a', { class: 'btn small ghost withicon', href: '#/b/' + b.handle + '/stats' }, icon('wire', 16), h('span', { i18n: 'sstats.heading' }))) : null,
    h('h2', { i18n: 'biz.team' }), teamList,

    h('h2', { i18n: 'biz.how_linked' }),
    linkedLines.length ? h('ul', { class: 'plain' }, linkedLines.map(x => h('li', { class: 'status' }, icon('check', 16), h('span', { text: x })))) : h('p', { class: 'hint', i18n: 'biz.linked_none' })));
}

const officeList = (b, offices) => h('ul', { class: 'plain' }, offices.map(o => h('li', { class: 'office' }, h('div', { class: 'bizrow' }, logoBox(o.logo_path || b.logo_path, o.name),
  h('div', { class: 'bizname' }, h('a', { href: '#/b/' + o.handle }, h('strong', { text: o.name })), o.city ? h('span', { class: 'hint', text: o.city }) : null)))));

// A business's dashboard (ticket 10), #/b/<handle>/manage: for its admins and team. One tile per section they may use
// (bizSections, the same list as the menu), each opening the existing screen. Only admins get Inbox, Team and Edit page.
async function businessDashboardView(b, role, team, evs) {
  const nav = here(), { page } = nav;
  const admin = role === 'admin', at = '#/b/' + b.handle;
  const { data: inbox, error: inboxErr } = admin ? await sb.rpc('business_inbox_page', { p_business: b.id, p_status: 'open', p_limit: 1 }) : { data: null, error: null };
  if (inboxErr) console.error(inboxErr);
  const nowIso = new Date(Date.now() - 12 * 3600e3).toISOString();
  const coming = evs ? collapseSeries(evs.filter(e => e.starts_at >= nowIso && !e.cancelled)).length : null;   // null: couldn't load them
  const open = inbox && inbox.counts ? inbox.counts.open : null;   // null: couldn't tell, so it says nothing about how many
  const go = (href, ic, key) => h('a', { class: 'btn small ghost withicon', href }, icon(ic, 16), h('span', { i18n: key }));
  const tile = (s, hint, ...links) => h('section', { class: 'dash-tile', 'data-section': s.key }, h('h2', { i18n: s.label }),
    hint ? h('p', { class: 'hint', text: hint }) : null, h('p', { class: 'btns' }, ...links.filter(Boolean)));
  const tiles = {
    events: s => tile(s, coming == null ? null : coming ? t(coming === 1 ? 'biz.events_coming_one' : 'biz.events_coming', { count: coming }) : t('biz.no_events_coming'),
      go(s.href, 'events', 'dash.see_events'), admin ? go(at + '/new-event', 'plus', 'events.new') : null),
    promos: s => tile(s, t('dash.promos_hint'), go(at + '/promos', 'pen', 'wedit.your_promos'), go(at + '/stats', 'wire', 'sstats.heading')),
    lists: s => tile(s, t('lists.owner_biz_hint'), go(s.href, 'lists', 'dash.see_lists')),
    // no count: the list is worked out on demand, so asking for a number would cost a whole read of it
    contacts: s => tile(s, t('dash.contacts_hint'), go(s.href, 'contacts', 'dash.see_contacts')),
    inbox: s => tile(s, open == null ? null : open ? t('biz.inbox_new', { count: open }) : t('dash.inbox_clear'), go(s.href, 'bell', 'dash.open_inbox')),
    team: s => tile(s, t(team.length === 1 ? 'dash.team_one' : 'dash.team_n', { count: team.length }), go(s.href, 'contacts', 'dash.see_team')),
    edit: s => tile(s, t('dash.edit_hint'), go(s.href, 'pen', 'dash.edit_link')) };
  page(h('section', { class: 'card pinned wide' },
    h('div', { class: 'headrow bizhead' }, h('div', { class: 'who' }, logoBox(b.logo_path, b.name, 'lg'),
        h('div', {}, h('h1', { text: b.name }), h('p', { class: 'hint', text: t(admin ? 'biz.linked_admin' : 'biz.linked_team') + ' · ' + t('dash.only_team') }))),
      h('div', { class: 'actions' }, h('a', { class: 'btn small ghost withicon', href: at }, icon('profile', 16), h('span', { i18n: 'dash.see_public' })),
        h('button', { type: 'button', class: 'btn small ghost teamleave', i18n: 'team.leave', onclick: e => leaveTeam(b, e.currentTarget) }))),
    h('div', { class: 'dash' }, bizSections(Object.assign({}, b, { role })).map(s => tiles[s.key](s)))));
}

// Ticket 12: take yourself off a business's team (team_leave), after a confirm. Its last admin is told to make someone
// else admin first; the dialog stays open with that line.
async function leaveTeam(b, from) {
  const left = await appDialog({ title: t('team.leave_q', { business: b.name }), body: h('p', { text: t('team.leave_body', { business: b.name }) }),
    ok: t('team.leave'), danger: true, cls: 'leaveteam', returnTo: () => from,
    submit: async () => {
      const { data, error } = await sb.rpc('team_leave', { p_business: b.id });
      if (error) { console.error(error); return 'common.error'; }
      const st = (data || {}).status;
      if (st === 'last_admin') return 'team.leave_last_admin';
      return true; } });
  if (!left) return;
  track('team_left'); myBizAt = 0; myBiz = undefined;
  flash(t('team.left', { business: b.name }), 'ok');
  location.hash = '#/b/' + b.handle;
}

// Business contacts (ticket 12), #/b/<handle>/contacts: everyone the business has a link to (followers, guests at its
// events, people a teammate added, people not on the app), for its admins and team. One database call,
// business_contacts_table() (contract: the header of supabase/migrations/20261209021134_business_contacts_notes.sql), gives the chips'
// counts, the filters' choices and one page of rows; search, filters, sort and paging all happen there. It decides who
// each member of the team may see, so admins and the rest of the team use the same screen. Someone it refuses (42501:
// not on the team) goes to the public page; any other failure says so with Try again, never an empty list.
// Emails: exactly what a row carries, nothing fetched any other way.
const BIZC_LINKS = ['follower', 'guest', 'added', 'not_on_app'];
function bizcLinkText(l) {
  if (l.type === 'follower') return t('bizc.link_follower');
  if (l.type === 'guest') return l.last_event && l.events ? t('bizc.link_guest', { count: l.events, title: titleOf(l.last_event) }) : t('bizc.link_guest_none');
  // who added them and when: it stays after they're taken out of the list, and after the adder leaves
  if (l.type === 'added') return (l.by_name ? t('bizc.link_added', { name: l.by_name }) : t('bizc.link_added_gone')) + (l.at ? ' · ' + dayOf(l.at) : '')
    + (l.how === 'import' ? ' · ' + (l.import && l.import.file_name ? t('bimp.link_from_file', { file: l.import.file_name }) : t('bimp.link_by_hand')) : '');   // ticket 21
  if (l.type === 'not_on_app') return t('bizc.link_not_on_app');
  if (l.type === 'no_longer_on_app') return t('ct.kind_no_longer');   // ticket 29: they deleted their account
  return null;
}
const bizcLinks = r => h('ul', { class: 'plain bizc-links' }, (r.links || []).map(l => {
  const txt = bizcLinkText(l); return txt ? h('li', { 'data-link': l.type, text: txt }) : null;
}).filter(Boolean));
async function bizcRead(args) {
  let r = await sb.rpc('business_contacts_table', args);
  if (r.error && r.error.code !== '42501') { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('business_contacts_table', args); }
  return r;
}
// Business notes (ticket 14): what a business's team writes about one of its contacts, for its admins and team only.
// An app dialog from the person's row: their notes newest first (date, text, writer), one line on who can read them, and
// an add box (text, a date that starts at today and can be set back). It stays open after Save and after Delete, and
// changed() reloads the table's rows so the count follows. `person` is the row's id when it opened: for a guest known
// only through an invite, the first note gives the row a new id, but the database still finds them by the old one, so
// the dialog keeps working, and the table never holds on to it (it reloads). Note text is never tracked, put in the URL
// or kept on the device.
async function bizNotesDialog(b, r, { changed, returnTo }) {
  track('biz_notes_open');
  const person = r.id, today = isoDay(new Date());
  const list = h('div', { class: 'bizn-list', 'aria-live': 'polite' });
  const ta = r.left ? null : h('textarea', { rows: 4, maxlength: 2000 });
  const day = r.left ? null : h('input', { type: 'date', value: today, max: today });
  let ui = null;
  const closeBtn = h('button', { type: 'button', class: 'btn small ghost bizn-close', i18n: 'common.close',
    onclick: e => { if (!(ui && ui.busy())) e.currentTarget.closest('dialog').close(); } });
  const del = async n => {
    const ok = await appDialog({ title: t('bizn.delete_q'), body: h('p', { i18n: 'bizn.delete_body' }), ok: t('common.delete'), danger: true, cls: 'bizndel',
      returnTo: () => ta || closeBtn,
      submit: async () => {
        const { error } = await sb.rpc('business_note_delete', { p_note: n.id });
        if (error) { console.error(error); return error.code === '42501' ? 'bizn.delete_not_allowed' : 'bizn.delete_failed'; }
        return true;
      } });
    if (!ok) return;
    track('biz_note_delete');
    await load(); await changed();
  };
  // a failed load says so with Try again; "No notes yet" only after a load that worked
  async function load() {
    let { data, error } = await sb.rpc('business_notes_list', { p_business: b.id, p_person: person });
    if (error && error.code !== '42501') { await new Promise(ok => setTimeout(ok, 1200)); ({ data, error } = await sb.rpc('business_notes_list', { p_business: b.id, p_person: person })); }
    if (error) {
      console.error(error);
      const refused = error.code === '42501';
      list.replaceChildren(h('div', { class: 'bizn-failed', role: 'alert' }, h('p', { class: 'typed', i18n: refused ? 'bizn.not_allowed' : 'bizn.load_failed' }),
        refused ? null : h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: load })));
      return;
    }
    const notes = data || [];
    list.replaceChildren(notes.length ? h('ul', { class: 'plain bizn-items' }, notes.map(n => h('li', { class: 'bizn-item' },
      h('p', { class: 'hint bizn-head' }, h('span', { text: dayOf(n.noted_on + 'T12:00:00') + ' · ' + (n.author_name || t('bizn.former_member')) }),
        n.can_delete ? h('button', { type: 'button', class: 'link bizn-del', i18n: 'common.delete', onclick: () => del(n) }) : null),
      h('div', { class: 'bizn-body', text: n.body })))) : h('p', { class: 'hint bizn-none', i18n: 'bizn.none' }));
  }
  list.append(h('p', { class: 'hint', i18n: 'common.loading' }));
  const add = r.left ? h('p', { class: 'typed bizn-leftline', text: t('bizn.left', { business: b.name }) })
    : h('div', { class: 'bizn-add' }, field('bizn.note', ta), field('bizn.date', day));
  await appDialog({ title: t('bizn.title', { name: contactName(r) }), cls: 'biznotes' + (r.left ? ' bizn-isleft' : ''), returnTo,
    body: [h('p', { class: 'hint bizn-who', text: t('bizn.who', { business: b.name }) }), list, add],
    ok: t(r.left ? 'common.close' : 'bizn.save'), cancel: false, buttons: r.left ? [] : [closeBtn],
    opened: x => { ui = x; load(); },
    submit: async () => {
      if (r.left) return true;
      const body = ta.value.trim();
      if (!body) { ta.focus(); return 'bizn.empty'; }
      if ([...body].length > 2000) return 'bizn.length';
      if (day.value && day.value > isoDay(new Date())) { day.focus(); return 'bizn.date_future'; }   // the form is novalidate: max alone stops nothing
      const { error } = await sb.rpc('business_note_add', { p_business: b.id, p_person: person, p_body: body, p_noted_on: day.value || null });
      if (error) {
        console.error(error);
        // 22023 is both 'note length' and 'note date': told apart by the message
        if (error.code === '22023') return /date/.test(error.message || '') ? 'bizn.date_future' : 'bizn.length';
        return { P0002: 'bizn.not_on_list', P0001: 'bizn.left_error', 42501: 'bizn.not_allowed' }[error.code] || 'bizn.save_failed';
      }
      track('biz_note_add'); ta.form.dispatchEvent(new Event('saved'));   // the pop-up stays open
      ta.value = ''; ta.dispatchEvent(new Event('input')); day.value = today;
      await load(); await changed();
      ta.focus();
      return null;   // stays open, for another note
    } });
}

// role: 'admin' or 'team'. Only admins can take people off the list (ticket 13), and only they are told who stopped the
// business's emails or took themselves out (new-look 114 part 1): for the rest of the team the database gives a count of
// who stopped and says nothing on a row, so everyone ticked is sent and it leaves out who it must.
async function businessContactsView(b, role) {
  const nav = here(), { page } = nav;
  const at = '#/b/' + b.handle;
  track('biz_contacts_open');
  const title = h('h1', { i18n: 'dash.contacts', tabindex: '-1' });
  // Whether there's an event or a board of this business to invite people to: asked now, the table doesn't wait
  const eventsAsk = invitableEvents(b.id), boardsAsk = businessBoardsIModerate(b.id);
  let table = null, events, modBoards, seen = null;

  const tells = role === 'admin';   // this person may read who stopped and who left
  const addable = r => r.kind === 'member' && (!tells || r.can_add);
  // Add to a list: only this business's lists, or a new one it owns. People who can't go in (they took themselves
  // out, their switch is off, or they're not on the app) are skipped, and the message says how many without saying who
  // or which reason. Anyone the row already shows in the chosen list isn't sent, and the message says how many were
  // already in it (the same as People).
  const addToList = async allRows => {
    if (!allRows.some(addable)) { flash(t('bizc.none_can_add'), 'bad'); return 'cancel'; }
    let g = await pickListDialog({ business: b });
    if (g === '__new') g = await newListDialog({ business: b });
    if (!g) return 'cancel';
    const fresh = notYetInList(allRows, g);
    if (!fresh) return;
    const { rows, alreadyLine } = fresh, can = rows.filter(addable);
    let n = 0;
    if (can.length) {
      const res = await sb.rpc('list_add', { p_list: g.id, p_ids: can.map(r => r.id) });
      if (res.error) { fail(res.error); return 'cancel'; }
      n = res.data;
      track('biz_contacts_add_list', String(can.length));
    }
    // what the database did decides the message: whoever it didn't put in counts as couldn't be added
    const added = typeof n === 'number' ? n : can.length, skipped = rows.length - added;
    flash([can.length ? t('ct.added_to_list', { count: added, name: g.name }) : '', alreadyLine,
      skipped > 0 ? t('ct.couldnt_add', { count: skipped }) : ''].filter(Boolean).join(' '), 'ok');
  };
  // Invites reach members in the app the list marks invitable (20261209153442_directory_no_spam.sql: the invite rules would let them
  // through), never someone who took themselves out or stopped its emails. Invite is offered only when someone ticked
  // can be invited; the rest of the selection is counted before sending ("Stopped emails" apart from any other
  // reason) and in the message after, never named and never with a reason the list doesn't show. People not on the
  // app aren't invited from here (the row doesn't carry the id of the contact an invite would go to) and get their own
  // line. Invite is only offered when someone ticked can be invited, so `rows` is never empty.
  // Someone on the team who isn't an admin sends every member ticked: only the database knows, and says how many it left out.
  const invitable = r => r.kind === 'member' && (!tells || !r.left && !r.stopped && r.invitable !== false);
  const inviteSome = open => (rows, picked) => {
    const rest = (picked || rows).filter(r => !invitable(r));
    const stopped = tells ? rest.filter(r => r.stopped).length : 0, offApp = rest.filter(r => !(tells && r.stopped) && r.kind === 'not_on_app').length;
    return open(rows.filter(invitable).map(r => r.id), { stopped, not_on_app: offApp, unavailable: rest.length - stopped - offApp });
  };
  const listAct = { key: 'list', label: () => t('ct.add_to_list'), run: addToList };
  const inviteAct = { key: 'invite', label: () => t('ct.invite_event'), applies: invitable,
    run: inviteSome((ids, known) => inviteToEventDialog({ events, bizId: b.id, ids, known, business: b.name, returnTo: () => title })) };
  // Invite to a board: only this business's boards that you moderate (no such board, no button; couldn't check, the
  // dialog says so and checks again)
  const boardAct = { key: 'board', label: () => t('lists.to_board'), applies: invitable,
    run: inviteSome((ids, known) => inviteToBoardDialog({ ids, known, business: b.name, boards: modBoards, load: () => businessBoardsIModerate(b.id), returnTo: () => title })) };
  // Take off the list (admins, ticket 13): one person or several, after a dialog that says what it does. One call per
  // person with the row's id. Someone still linked another way stays on the list ("removed" false), and the
  // message says so rather than claiming they came off. A failure part way keeps the dialog open; pressing again
  // carries on with who's left. Answers 'cancel' when nobody was done.
  const takeOff = async rows => {
    const done = new Map();   // row id -> whether a stored row came off
    const ok = await appDialog({ title: rows.length === 1 ? t('bizc.remove_q', { name: rows[0].name }) : t('bizc.remove_q_many', { count: rows.length }),
      body: h('p', { text: t('bizc.remove_body', { business: b.name }) }), ok: t('bizc.remove'), danger: true, cls: 'bizcremove', returnTo: () => title,
      submit: async () => {
        for (const r of rows) {
          if (done.has(r.id)) continue;
          const { data, error } = await sb.rpc('business_contact_remove', { p_business: b.id, p_person: r.id });
          if (error) { console.error(error); return error.code === '42501' ? 'bizc.remove_not_admin' : 'bizc.remove_failed'; }
          done.set(r.id, !!(data && data.removed));
        }
        return true;
      } });
    if (!done.size) return 'cancel';
    track('biz_contact_remove');
    const off = [...done.values()].filter(Boolean).length, still = done.size - off, left = rows.length - done.size;
    if (rows.length === 1) flash(t(off ? 'bizc.removed' : 'bizc.still_linked', { name: rows[0].name }), 'ok');
    else flash([off ? t('bizc.removed_n', { count: off }) : '', still ? t('bizc.still_linked_n', { count: still }) : '', left ? t('bizc.remove_not_done', { count: left }) : '']
      .filter(Boolean).join(' '), ok ? 'ok' : 'bad');
  };
  // offered where it does something: a teammate added them (a stored row), or they're in one of its lists
  const removable = r => (r.links || []).some(l => l.type === 'added') || !!listsOf(r).length;
  const removeAct = { key: 'remove', label: () => t('bizc.remove'), applies: removable, run: takeOff };
  const offer = list => list === null || !!(list && list.length);   // null: couldn't check, so offered and the dialog says so
  const bulk = [];
  const setBulk = () => {
    bulk.splice(0, bulk.length, listAct, ...(offer(events) ? [inviteAct] : []), ...(offer(modBoards) ? [boardAct] : []), ...(role === 'admin' ? [removeAct] : []));
    if (table) table.bulkChanged();
  };
  setBulk();

  const nameCell = r => h('span', { class: 'ct-name' }, avatar(r.kind === 'member' ? r : { name: r.name }),
    h('span', { class: 'ct-who' },
      r.kind === 'member' && (r.handle || r.id) ? h('a', { href: memberHref(r) }, h('strong', { text: r.name || '—' })) : h('strong', { text: contactName(r) }),
      noLongerPill(r),
      tells && r.left ? h('span', { class: 'pill small quiet bizc-left', i18n: 'bizc.left' }) : null,
      tells && r.stopped ? h('span', { class: 'pill small quiet bizc-stopped', i18n: 'skip.mark_stopped' }) : null,
      h('span', { class: 'sub hint', text: [r.roles, r.business].filter(Boolean).join(' · ') })));
  // Business notes (ticket 14): the count opens them, and so does the Notes row action (the way in on a phone, and
  // for a first note). Afterwards focus goes back to the same button on that row, or the heading if the row's id changed.
  const openNotes = (r, cls) => bizNotesDialog(b, r, { changed: () => table.reload(),
    returnTo: () => { const row = [...table.querySelectorAll('[data-id]')].find(x => x.getAttribute('data-id') === r.id); return (row && row.querySelector('.' + cls)) || title; } });
  const notesLabel = r => t('bizn.title', { name: contactName(r) }) + ' (' + (r.notes || 0) + ')';
  const notesCell = r => h('button', { type: 'button', class: 'link bizc-notes', 'aria-label': notesLabel(r), text: String(r.notes || 0), onclick: () => openNotes(r, 'bizc-notes') });
  // Row actions: Notes, and Take off the list (admins only). Nothing on the list can be edited: the records are the
  // database's.
  const rowActions = (r, ctx) => [
    h('button', { type: 'button', class: 'btn small ghost bizc-notesbtn', 'aria-label': notesLabel(r), onclick: () => openNotes(r, 'bizc-notesbtn') },
      h('span', { i18n: 'bizc.col_notes' }), h('span', { class: 'num', text: ' ' + (r.notes || 0) })),
    role === 'admin' && removable(r) ? h('button', { type: 'button', class: 'btn small ghost bizc-remove', i18n: 'bizc.remove',
      onclick: async () => { if (await takeOff([r]) !== 'cancel') ctx.reload(); } }) : null];
  table = dataTable({
    id: 'bizcontacts-' + b.id, user: me.id,   // its own search and filters per business
    // "Stopped emails" is a chip like the links, but it asks for { stopped: true } (20261209153442_directory_no_spam.sql).
    // For someone who isn't an admin it only says how many: nothing to press
    statuses: [{ key: 'all', label: t('ct.chip_all') }, ...BIZC_LINKS.map(k => ({ key: k, label: t('bizc.chip_' + k) })), { key: 'stopped', label: t('skip.chip_stopped'), still: !tells }],
    filters: [
      { key: 'city', label: t('ct.f_city'), options: d => ((d.facets || {}).cities || []).map(c => [c, c]) },
      { key: 'role', label: t('ct.f_role'), options: d => ((d.facets || {}).roles || []).map(r => [r, r]) },
      { key: 'list', label: t('ct.f_list'), options: d => listsOf(d.facets || {}).map(g => [g.id, g.name]) }],
    searchLabel: t('bizc.search'),
    columns: [
      { key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: nameCell },
      { key: 'role', label: t('ct.col_role'), sort: 'role', cell: r => r.roles || '—' },
      { key: 'city', label: t('ct.col_city'), sort: 'city', cell: r => r.city || '—' },
      { key: 'how', label: t('bizc.col_how'), cell: bizcLinks },
      // the column's key stays `groups`: members' saved column choices (shown, order, width) name it
      { key: 'groups', label: t('ct.col_lists'), cell: r => listsOf(r).length ? h('span', { class: 'pills' }, listsOf(r).map(g => h('a', { class: 'pill small listpill', href: listHref(g), text: g.name }))) : '—' },
      { key: 'email', label: t('ct.col_email'), cell: r => r.email ? h('a', { href: 'mailto:' + r.email, text: r.email }) : '—' },
      { key: 'notes', label: t('bizc.col_notes'), sort: 'notes', dir: 'desc', cell: notesCell },
      { key: 'since', label: t('bizc.col_since'), hidden: true, sort: 'since', dir: 'desc', cell: r => r.since ? dayOf(r.since) : '—' }],
    sort: { key: 'name', dir: 'asc' }, reorder: true, resize: true,
    rowName: contactName,
    phone: r => h('div', { class: 'bizc-phone' }, h('p', { class: 'hint', text: [...(r.links || []).map(bizcLinkText), r.city].filter(Boolean).join(' · ') }),
      r.email ? h('p', {}, h('a', { href: 'mailto:' + r.email, text: r.email })) : null,
      listsOf(r).length ? h('span', { class: 'pills' }, listsOf(r).map(g => h('a', { class: 'pill small listpill', href: listHref(g), text: g.name }))) : null),
    actions: rowActions || undefined,
    bulk,
    fetch: async s => {
      const filters = Object.assign({}, s.filters, s.status === 'stopped' ? { stopped: true } : s.status && s.status !== 'all' ? { link: s.status } : {});
      const { data, error } = await bizcRead({ p_business: b.id, p_q: s.q || null, p_filters: filters, p_sort: s.sort, p_dir: s.dir, p_limit: s.limit, p_offset: s.offset });
      if (error && error.code === '42501') { nav.swap(at); return null; }   // not on the team (any more): the public page
      if (error) console.error(error);
      // a database from before "Stopped emails" ignores that filter and has no count for it: nobody to show, rather
      // than everyone under a "Stopped emails" chip
      if (!error && data && s.status === 'stopped' && (data.counts || {}).stopped === undefined) return Object.assign({}, data, { total: 0, rows: [] });
      return error ? null : data;
    },
    failed: retry => h('div', { class: 'listsfailed bizcfailed', role: 'alert' }, h('p', { class: 'typed', i18n: 'bizc.load_failed' }),
      h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: retry })),
    empty: s => s.q || Object.keys(s.filters || {}).length || s.status !== 'all' ? t('bizc.none_match') : t('bizc.empty'),
    onData: () => {
      const s = table && table.state; if (!s) return;
      const now = JSON.stringify([s.status, s.filters]);
      if (seen !== null && now !== seen) track('biz_contacts_filter', s.status);
      seen = now;
    }
  });
  page(backLink(at + '/manage', b.name), h('section', { class: 'card pinned wide bizcontacts' },
    h('div', { class: 'pagehead' }, title,
      // Add people (ticket 21): admins only, one person or a CSV file (bizimport.js)
      role === 'admin' ? addPeopleButton(b, { flash, reload: () => table.reload(), returnTo: () => title }) : null),
    h('p', { class: 'hint', text: t('bizc.intro', { name: b.name }) }),
    table));
  eventsAsk.then(x => x, () => null).then(x => { events = x; setBulk(); });
  boardsAsk.then(x => x, () => null).then(x => { modBoards = x; setBulk(); });
}

// A business's team (admins only, from its dashboard): who's on it, Make admin, Remove and Add a person, and its offices
// with Add an office. These used to sit on the public page.
function businessTeamView(b, team, people, offices, handle) {
  const nav = here(), { page } = nav;
  const again = () => nav.run(() => businessView(handle, 'team'));
  const teamList = h('ul', { class: 'plain' }, team.slice().sort((x, y) => (x.role === 'admin' ? -1 : 1)).map(m => {
    const p = people[m.profile_id]; if (!p) return null;
    return h('li', { class: 'person' }, avatar(p), h('a', { href: memberHref(p) }, h('strong', { text: fullName(p) })), m.title ? h('span', { class: 'hint', text: m.profile_id === me.id ? ownRole(m.role_id, m.title) : m.title }) : null,
      m.role === 'admin' ? h('span', { class: 'pill', i18n: 'biz.admin' }) : null,
      m.profile_id !== me.id ? [
        h('button', { class: 'link', i18n: m.role === 'admin' ? 'biz.make_team' : 'biz.make_admin', onclick: async () => {
          const { error } = await sb.from('business_members').update({ role: m.role === 'admin' ? 'team' : 'admin' }).eq('business_id', b.id).eq('profile_id', m.profile_id);
          if (error) return fail(error); again(); } }),
        h('button', { class: 'link', i18n: 'common.remove', onclick: async () => {
          const ok = await appDialog({ title: t('biz.remove_q', { name: fullName(p) }), body: h('p', { text: t('biz.remove_body', { name: fullName(p), business: b.name }) }),
            ok: t('common.remove'), danger: true, cls: 'removeteam',
            submit: async () => {
              const { error } = await sb.rpc('team_remove', { p_business: b.id, p_profile: m.profile_id });   // ticket 12: never a direct delete
              if (error) { console.error(error); return 'common.error'; }
              return true; } });
          if (ok) again(); } })] : null);
  }));
  // Ticket 12: nobody goes on the team without saying yes. The admin invites with a proposed role; the member answers in
  // Updates. Invites still waiting are listed with Withdraw invite.
  const th = h('input', { placeholder: '@handle', maxlength: 31 }), tt = h('input', { maxlength: 120, placeholder: t('biz.title') });
  let adding = false;   // one invite at a time
  const said = { invited: ['team.invite_sent', 'ok'], waiting: ['team.invite_already', 'bad'], on_team: ['team.invite_on_team', 'bad'],
    daily_limit: ['team.invite_daily_limit', 'bad'], unavailable: ['team.invite_unavailable', 'bad'] };
  const teamAdd = panel(h('form', { class: 'teaminvite', onsubmit: async e => {
    e.preventDefault(); if (adding) return;
    const btn = e.target.querySelector('button.btn'); adding = true; btn.disabled = true;
    const done = () => { adding = false; btn.disabled = false; };
    const p = await profileByHandle(th.value); if (!p) { done(); return flash(t('contacts.no_match'), 'bad'); }
    const { data, error } = await sb.rpc('team_invite', { p_business: b.id, p_profile: p.id, p_title: tt.value.trim() || null });
    if (error) { done(); return fail(error); }
    const [key, tone] = said[(data || {}).status] || said.unavailable;
    flash(t(key, { name: fullName(p) }), tone);
    if ((data || {}).status === 'invited') return again();   // the screen is drawn again, so the form stays shut until then
    done();
  } }, h('div', { class: 'row' }, field('team.invite_who', th), field('biz.title', tt)), h('button', { class: 'btn small', i18n: 'team.invite_send' })));
  // Invites still waiting; a failed read says so with Try again, never an empty list
  const waitingList = h('ul', { class: 'plain teamwaiting' }), waitingBox = h('div', {}, waitingList);
  const loadWaiting = async () => {
    let r = await sb.rpc('team_invites_waiting', { p_business: b.id });
    if (r.error && r.error.code !== '42501') { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('team_invites_waiting', { p_business: b.id }); }
    if (r.error) {
      console.error(r.error);
      return waitingBox.replaceChildren(h('div', { class: 'listsfailed teamwaitingfailed', role: 'alert' }, h('p', { class: 'typed', i18n: 'team.waiting_failed' }),
        h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { waitingBox.replaceChildren(waitingList); loadWaiting(); } })));
    }
    waitingList.replaceChildren(...(r.data || []).map(w => h('li', { class: 'person' }, avatar(w),
      h('span', { text: t('team.waiting', { name: fullName(w) }) }), w.title ? h('span', { class: 'hint', text: w.title }) : null,
      h('button', { type: 'button', class: 'link teamwithdraw', i18n: 'team.withdraw', onclick: async e => {
        e.currentTarget.disabled = true;
        const { error } = await sb.rpc('team_invite_withdraw', { p_invite: w.id });
        if (error) return fail(error);
        again(); } }))));
  };
  loadWaiting();
  let officeAdd = null;
  if (!b.parent_id) {
    const on = h('input', { required: true, maxlength: 120, value: b.name + ' ' }), oh = h('input', { required: true, maxlength: 31 }), oc = h('input', { maxlength: 120 });
    // No "a business is anything you do under a name" line here, on purpose: to the member an office is part of this
    // business, not a new one.
    officeAdd = panel(h('form', { onsubmit: async e => {
      e.preventDefault(); const hd = cleanHandle(oh.value);
      const { error } = await sb.from('businesses').insert({ name: on.value.trim(), handle: hd, city: oc.value.trim() || null, parent_id: b.id, created_by: me.id });
      if (error) { if (error.code === '23505') return flash(t('profile.handle_taken'), 'bad'); return fail(error); }
      myBizAt = 0; location.hash = '#/b/' + hd;
    } }, field('biz.name', on), h('div', { class: 'row' }, field('profile.handle', oh), field('profile.city', oc)), h('button', { class: 'btn small', i18n: 'biz.add_office' })));
  }
  page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned' },
    h('div', { class: 'headrow' }, h('h1', { i18n: 'dash.team' }), h('button', { type: 'button', class: 'btn small ghost', i18n: 'team.invite', onclick: toggle(teamAdd) })),
    teamAdd, teamList, waitingBox,
    offices.length || officeAdd ? [
      h('div', { class: 'headrow' }, h('h2', { text: offices.length ? t(offices.length === 1 ? 'biz.offices_one' : 'biz.offices_count', { count: offices.length }) : t('biz.offices_none_h') }),
        officeAdd ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'biz.add_office', onclick: toggle(officeAdd) }) : null),
      officeAdd, offices.length ? officeList(b, offices) : null] : null));
}

// Wording with links inside it: t() with element values, returned as a list of text and elements
function tParts(key, vars) {
  const marks = {}, plain = {};
  Object.entries(vars).forEach(([k, v], i) => { if (v && typeof v === 'object') { marks['\u0000' + i + '\u0000'] = v; plain[k] = '\u0000' + i + '\u0000'; } else plain[k] = v; });
  return t(key, plain).split(/(\u0000\d+\u0000)/).filter(Boolean).map(x => marks[x] || x);
}

// A business's inbox (admins only): mentions on boards, and from the News wire (W5a) Say more notes and claims.
// Whatever one admin does shows for all of them, with their name and when (Tim, 6 Dec). Open / Done (Tim, 6 Dec).
// A table since 7c PR 4 (canvas "Approvals as tables"): paged, sorted and searched in the database
// (business_inbox_page). Done runs in bulk and can be undone (Reopen); a claim that still needs an answer is answered
// in its panel, never in bulk.
const INBOX_KINDS = ['wire_note', 'wire_claim', 'board_mention'];
const claimWaiting = it => it.kind === 'wire_claim' && it.claim && !it.claim.consent && ['waiting', 'needs_admin'].includes(it.claim.status);
async function inboxHandle(items, on) {
  for (const it of items) { const { error } = await sb.rpc('business_inbox_handle', { p_item: it.id, p_on: on }); if (error) { fail(error); return false; } }
  if (on) { track('biz_inbox_handled', items.length === 1 ? items[0].kind : String(items.length)); document.dispatchEvent(new Event('saved')); }
  return true;
}
function businessInboxView(b) {
  const nav = here(), { page } = nav;
  // a former member (their account deleted): said so, no link
  const fromName = it => it.from && isFormer(it.from) ? t('net.former_member') : (it.from && it.from.name) || t('boards.someone');
  const who = it => it.from && isFormer(it.from) ? h('span', { text: t('net.former_member') })
    : it.from && it.from.handle ? h('a', { href: '#/m/' + it.from.handle, text: it.from.name }) : h('span', { text: (it.from && it.from.name) || t('boards.someone') });
  const person = it => it.from && (it.from.roles || it.from.company || it.from.city)
    ? h('p', { class: 'hint', text: [it.from.roles, it.from.company, it.from.city].filter(Boolean).join(' · ') }) : null;
  const notesAndDone = (it, again) => [
    (it.notes || []).length ? h('ul', { class: 'plain inboxnotes' }, it.notes.map(n => h('li', {},
      h('span', { class: 'hint', text: [n.by, shortWhen(n.created_at)].filter(Boolean).join(' · ') }), h('div', { text: n.body })))) : null,
    (() => { const noteIn = h('input', { type: 'text', maxlength: 2000, placeholder: t('biz.inbox_note_ph'), 'aria-label': t('biz.inbox_note_ph') });
      return h('form', { class: 'inlineedit inboxadd', onsubmit: async e => {
        e.preventDefault(); const v = noteIn.value.trim(); if (!v) return noteIn.focus();
        const { error } = await sb.rpc('business_inbox_note', { p_item: it.id, p_body: v });
        if (error) return fail(error); track('biz_inbox_note'); again(); } },
        noteIn, h('button', { class: 'btn small ghost', i18n: 'biz.inbox_add_note' })); })(),
    it.handled_at
      ? h('p', { class: 'status' }, icon('check', 16), h('span', { text: t('biz.inbox_handled_by', { name: (it.handled_by && (isFormer(it.handled_by) ? t('net.former_member') : it.handled_by.name)) || '', date: shortWhen(it.handled_at) }) }), ' ',
          h('button', { type: 'button', class: 'link', i18n: 'biz.inbox_unhandle', onclick: async () => { if (await inboxHandle([it], false)) again(); } }))
      : claimWaiting(it) ? null : h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small ghost withicon', onclick: async () => { if (await inboxHandle([it], true)) again(); } },
          icon('check', 16), h('span', { i18n: 'biz.inbox_mark_handled' })))];
  const when = it => h('span', { class: 'hint', text: ' · ' + shortWhen(it.created_at) });
  const mention = it => [
    h('p', { class: 'inboxhead' }, ...tParts('biz.inbox_mention', { name: who(it), board: it.board_id ? h('a', { href: '#/boards/' + it.board_id, text: it.board || '' }) : (it.board || '') }), when(it)),
    it.excerpt ? h('blockquote', { class: 'excerpt', text: formerText(it.excerpt) }) : null,
    it.can_open ? h('p', {}, h('a', { class: 'iconlink', href: '#/post/' + it.post_id + (it.reply_id ? '/' + it.reply_id : '') }, icon('reply', 16), h('span', { i18n: 'biz.inbox_open' })))
      : h('p', { class: 'hint', i18n: 'biz.inbox_not_on_board' })];
  // Say more: the note, which promo (and track), and whether they were into it too
  const sayMore = it => { const n = it.note || {}, pr = it.promo || {};
    const promoLink = pr.id ? h('a', { href: '#/b/' + b.handle + '/stats/' + pr.id, text: pr.title || t('wire.untitled') }) : h('span', { text: t('wire.untitled') });
    return [
      h('p', { class: 'inboxhead' }, avatar(it.from || {}), ' ', ...tParts('biz.inbox_saymore', { name: who(it), promo: promoLink }), when(it)),
      person(it),
      h('div', { class: 'wirepills' },
        n.track ? h('span', { class: 'pill', text: t('biz.inbox_about_track', { track: n.track_label || t('wire.track_n', { n: n.track }) }) }) : null,
        n.also_into_it ? h('span', { class: 'pill wirepill good', i18n: 'biz.inbox_also_into' }) : null),
      n.hidden ? h('p', { class: 'hint', i18n: 'biz.inbox_note_hidden' }) : h('blockquote', { class: 'excerpt pre', text: n.body || it.excerpt || '' })]; };
  // A claim: someone says the sender's address belongs to this business. Admins answer once; the answer marks it done.
  const claimState = c => c.status === 'approved' ? 'biz.claim_state_approved' : c.status === 'turned_down' ? 'biz.claim_state_turned_down' : c.status === 'withdrawn' ? 'biz.claim_state_withdrawn'
    : c.consent === 'yes' ? (c.inbox_proven ? 'biz.claim_state_with_fs' : 'biz.claim_state_yes_waiting') : 'biz.claim_state_needs_you';
  const claim = (it, again) => { const c = it.claim || {};
    const open = ['waiting', 'needs_admin'].includes(c.status);
    const answer = yes => async ev => {
      if (!yes && !confirm(t('biz.claim_not_ours_confirm'))) return;
      ev.target.disabled = true;
      const { data: st, error } = await sb.rpc('wire_claim_answer', { p_claim: c.id, p_yes: yes });
      if (error) { ev.target.disabled = false; return fail(error); }
      track('biz_claim_answer', yes ? 'yes' : 'no'); flash(t(st === 'approved' ? 'biz.claim_now_yours' : yes ? 'biz.claim_thanks' : 'biz.claim_refused')); again(); };
    return [
      h('p', { class: 'inboxhead' }, avatar(it.from || {}), ' ', ...tParts('biz.inbox_claim', { name: who(it), address: h('code', { text: c.address || '' }) }), when(it)),
      person(it),
      h('p', { text: t(c.promos === 1 ? 'biz.claim_promos_one' : 'biz.claim_promos', { count: c.promos || 0 }) }),
      h('p', { class: 'status' }, icon(c.inbox_proven ? 'check' : 'bell', 16), h('span', { i18n: c.inbox_proven ? 'biz.claim_confirmed' : 'biz.claim_unconfirmed' })),
      h('p', { class: 'hint', i18n: claimState(c) }),
      open && !c.consent ? [h('p', { class: 'hint', i18n: 'biz.claim_ask' }),
        // "Not ours" can't be undone, so it's a red outline (7b rule)
        h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'biz.claim_yes', onclick: answer(true) }),
          h('button', { type: 'button', class: 'btn small danger', i18n: 'biz.claim_no', onclick: answer(false) }))] : null]; };
  // The table's cells
  const about = it => it.kind === 'wire_claim' ? h('code', { text: (it.claim && it.claim.address) || '' })
    : it.kind === 'wire_note' ? ((it.promo && it.promo.title) || t('wire.untitled')) : (it.board || '—');
  const says = it => it.kind === 'wire_claim' ? h('span', { class: 'hint', i18n: claimState(it.claim || {}) })
    : it.kind === 'wire_note' && it.note && it.note.hidden ? h('span', { class: 'hint', i18n: 'biz.inbox_note_hidden' })
    : h('span', { class: 'clip', text: (it.kind === 'wire_note' && it.note && it.note.body) || formerText(it.excerpt) });
  const pill = it => statusPill(it.handled_at ? 'done' : 'open', t('biz.inbox_st_' + (it.handled_at ? 'done' : 'open')), !it.handled_at);
  const statusCell = it => h('div', {}, pill(it), it.handled_at ? decidedLine(it.handled_by && (isFormer(it.handled_by) ? t('net.former_member') : it.handled_by.name), it.handled_at) : null);
  const table = dataTable({
    id: 'biz_inbox:' + b.id, user: session && session.user.id,
    statuses: ['open', 'done', 'all'].map(k => ({ key: k, label: t(k === 'all' ? 'admin.all' : 'biz.inbox_st_' + k) })),
    filters: [{ key: 'kind', label: t('biz.inbox_col_kind'), options: d => INBOX_KINDS.filter(k => (d.kinds || {})[k]).map(k => [k, t('biz.inbox_kind_' + k) + ' (' + d.kinds[k] + ')']) }],
    searchLabel: t('biz.inbox_search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'from', label: t('biz.inbox_col_from'), sort: 'from', always: true, cell: it => h('span', { class: 'withpic' }, avatar(it.from || {}), h('strong', { text: fromName(it) })) },
      { key: 'kind', label: t('biz.inbox_col_kind'), sort: 'kind', cell: it => t('biz.inbox_k_' + it.kind) },
      { key: 'about', label: t('biz.inbox_col_about'), cell: about },
      { key: 'says', label: t('biz.inbox_col_says'), cell: says },
      { key: 'received', label: t('biz.inbox_col_received'), sort: 'created_at', dir: 'desc', cell: it => shortDay(it.created_at) },
      { key: 'status', label: t('table.status'), sort: 'status', cell: statusCell }],
    fetch: async q => {
      const { data, error } = await sb.rpc('business_inbox_page', { p_business: b.id, p_status: q.status, p_kind: q.filters.kind || null, p_q: q.q || null,
        p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return data; },
    rowName: fromName,
    bulk: [{ key: 'done', primary: true, label: n => t('biz.inbox_done_n', { count: n }), applies: it => !it.handled_at && !claimWaiting(it), run: rs => inboxHandle(rs, true) }],
    actions: (it, ctx) => it.handled_at
      ? h('button', { type: 'button', class: 'linkbtn', i18n: 'biz.inbox_unhandle', onclick: async e => { e.stopPropagation(); e.target.disabled = true; if (await inboxHandle([it], false)) ctx.reload(); else e.target.disabled = false; } })
      : claimWaiting(it) ? h('button', { type: 'button', class: 'btn small', i18n: 'biz.inbox_answer', onclick: e => { e.stopPropagation(); ctx.open(); } })
      : h('button', { type: 'button', class: 'btn small ghost', i18n: 'biz.inbox_mark_handled', onclick: async e => { e.stopPropagation(); e.target.disabled = true; if (await inboxHandle([it], true)) ctx.reload(); else e.target.disabled = false; } }),
    phone: it => h('div', {}, h('div', { class: 'hint', text: [t('biz.inbox_k_' + it.kind), shortDay(it.created_at)].join(' · ') }), h('div', { class: 'small' }, about(it)),
      it.handled_at ? statusCell(it) : null),
    panel: (it, ctx) => h('article', { class: 'inboxitem kind-' + it.kind + (it.handled_at ? ' handled' : '') }, pill(it),
      it.kind === 'wire_note' ? sayMore(it) : it.kind === 'wire_claim' ? claim(it, ctx.reload) : mention(it),
      notesAndDone(it, ctx.reload)),
    empty: q => t(q.q ? 'table.none_match' : q.status === 'open' ? (q.filters.kind ? 'biz.inbox_empty_kind' : 'biz.inbox_empty') : q.status === 'done' ? 'biz.inbox_none_handled' : 'table.empty') });
  page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned wide bizinbox' },
    h('div', { class: 'headrow' }, h('h1', { i18n: 'biz.inbox' }), h('a', { class: 'btn small ghost withicon', href: '#/b/' + b.handle + '/stats' }, icon('wire', 16), h('span', { i18n: 'sstats.heading' }))),
    h('p', { class: 'hint', i18n: 'biz.inbox_hint' }), table));
}

// ---------- admin: the screens themselves are in admin.js (ticket 10), loaded when Admin opens ----------
const shortDay = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' }).format(new Date(d));
// "by Tim · 4 Dec" under a done row's status
const decidedLine = (by, at) => at ? h('div', { class: 'hint small', text: [by ? t('table.by', { name: by }) : null, shortDay(at)].filter(Boolean).join(' · ') }) : null;

// ---------- a contact's card, passed on; connections in common ----------
async function profileFor(x) {
  const q = sb.from('profiles').select('id,handle,first_name,last_name,aka,city,roles,avatar_path');
  for (let i = 0; i < 3; i++) {
    const { data, error } = await (isUuid(x) ? q.eq('id', x) : q.ilike('handle', x)).limit(1);
    if (!error) return (data || [])[0] || null;
    await new Promise(r => setTimeout(r, 700 * (i + 1)));
  }
  return null;
}
async function passCardView(x) {
  const nav = here();
  const instead = (who, ...kids) => nav.instead(t('member.showing_card', { name: who }), ...kids);
  const p = await profileFor(x);
  if (!p) return instead(decodeOr(x) || '', h('section', { class: 'card pinned' }, h('p', { i18n: 'member.not_found' })));
  const name = p.first_name || p.handle, back = '#/m/' + encodeURIComponent(p.handle);
  let pass = null;
  for (let i = 0; i < 3; i++) {
    const { data, error } = await sb.rpc('pass_on_card', { p_other: p.id });
    if (!error) { pass = data; break; }
    await new Promise(r => setTimeout(r, 700 * (i + 1)));
  }
  if (!pass) return instead(name, h('section', { class: 'card pinned' }, h('p', { class: 'typed', text: t('member.no_pass', { name }) }), h('p', {}, h('a', { href: back, i18n: 'common.back' }))));
  const card = { id: pass.card_id, code: pass.code };
  // Each show, send and copy gets its own tag, so whoever connects through it sees you introduced them
  const link = method => ownLink(pass.handle, card, 'pass_' + method);
  const url = link('show').use(); track('share_show', 'pass');
  const canvas = qrCanvas(url, 240);
  nav.show(back, t('member.showing_card', { name }),
    h('section', { class: 'card pinned center showcard' },
      h('div', { class: 'mycard-head' }, avatar(p, 'lg'),
        h('div', { class: 'mycard-id' }, h('h1', { class: 'profname', text: fullName(p) }),
          p.aka ? h('p', { class: 'aka', text: t('profile.aka_line', { name: p.aka }) }) : null,
          h('p', { class: 'handle', text: '@' + p.handle }),
          p.roles ? h('p', { class: 'typed', text: p.roles }) : null)),
      canvas,
      h('p', { class: 'scanline', text: t('member.pass_scan', { name, me: me.first_name || me.handle }) })),
    shareTools(url, fullName(p), canvas, p.handle + '-card.png', 'card.print', link, ['send'], 'pass'),
    h('p', { class: 'hint center', text: t('member.pass_note', { name }) }));
}
async function commonView(x) {
  const nav = here(), { page } = nav;
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const p = await profileFor(x);
  if (!p) return page(h('section', { class: 'card pinned' }, h('p', { i18n: 'member.not_found' })));
  const { data, error } = await sb.rpc('common_connections', { p_other: p.id, p_lim: 500 });
  if (error) return fail(error);
  const people = (data && data.people) || [];
  page(h('section', { class: 'card pinned' },
    h('nav', { class: 'crumbs' }, h('a', { href: '#/m/' + encodeURIComponent(p.handle), text: fullName(p) }), h('span', { text: ' › ' }), h('span', { i18n: 'member.common_heading' })),
    h('h1', { i18n: 'member.common_heading' }),
    h('p', { class: 'hint', text: t('member.common_with', { name: p.first_name || p.handle }) }),
    people.length ? h('ul', { class: 'plain people' }, people.map(c => h('li', { class: 'withpic' }, avatar(c, 'sm'),
      h('div', {}, h('a', { href: '#/m/' + encodeURIComponent(c.handle) }, h('strong', { text: fullName(c) })),
        c.roles || c.city ? h('div', { class: 'hint', text: [c.roles, c.city].filter(Boolean).join(' · ') }) : null))))
      : h('p', { class: 'typed', i18n: 'member.common_none' })));
}

// ---------- help, in the app ----------
// Articles come from the database (synced from Obsidian), in the app's language, falling back to English.
const HELP_SECTIONS = ['start', 'meeting', 'events', 'you', 'trust'];
let helpCache = null;
async function loadHelp() {
  const loc = locale();
  if (helpCache && helpCache.loc === loc && helpCache.signedIn === !!session) return helpCache.list;
  let rows = null;
  for (let i = 0; i < 3 && !rows; i++) {
    const { data, error } = await sb.from('help_articles').select('slug,locale,title,section,position,body_md,try_href,try_label,public,draft,updated_at').in('locale', [loc, 'en']);
    if (!error) rows = data || []; else await new Promise(r => setTimeout(r, 700 * (i + 1)));
  }
  if (!rows) return null;
  const by = {};
  for (const a of rows) if (!by[a.slug] || a.locale === loc) by[a.slug] = a;
  const list = Object.values(by).sort((a, b) => HELP_SECTIONS.indexOf(a.section) - HELP_SECTIONS.indexOf(b.section) || a.position - b.position);
  list.forEach(a => { a.text = helpText(a.body_md); });
  helpCache = { loc, signedIn: !!session, list };
  return list;
}
const foldText = s => String(s || '').normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();
function helpMatches(list, q) {
  const words = foldText(q).split(/\s+/).filter(w => w.length > 1);
  if (!words.length) return [];
  return list.map(a => {
    const title = foldText(a.title), body = foldText(a.text);
    if (!words.every(w => title.includes(w) || body.includes(w))) return null;
    return { a, score: words.filter(w => title.includes(w)).length * 10 + words.reduce((n, w) => n + body.split(w).length - 1, 0) };
  }).filter(Boolean).sort((x, y) => y.score - x.score).map(x => x.a);
}
const helpPage = nav => (...kids) => me ? nav.page(...kids) : nav.run(() => { closeDrawer(); return nav.whole(header(), h('main', { class: 'wrap' }, ...kids)); });

async function helpHomeView() {
  const nav = here(), page = helpPage(nav);
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const articles = await loadHelp();
  if (!articles) return page(h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'help.load_failed' }), h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => nav.run(helpHomeView) })));
  const list = me ? [...articles, iconsRow()] : articles;   // signed out, Help lists only what opens signed out
  const results = h('div');
  let missedFor = '', timer = null;
  const input = h('input', { type: 'search', placeholder: t('help.search_ph'), 'aria-label': t('help.search'), oninput: () => {
    const q = input.value.trim(); clearTimeout(timer);
    if (q.length < 2) { results.replaceChildren(); sections.hidden = false; return; }
    const found = helpMatches(list, q);
    sections.hidden = true;
    results.replaceChildren(found.length ? h('ul', { class: 'plain helplist' }, found.map(a => h('li', {}, h('a', { class: 'helprow', href: '#/help/' + a.slug }, h('span', { text: a.title }), h('span', { 'aria-hidden': 'true', text: '›' })))))
      : h('p', { class: 'typed', text: t('help.no_results', { q }) }));
    // help searches that find nothing are counted, without a name, so we know what's missing
    if (!found.length) timer = setTimeout(() => { if (q !== missedFor) { missedFor = q; sb.rpc('help_missed', { p_q: q }); } }, 1500);
  } });
  const sections = h('div', {}, HELP_SECTIONS.map(sec => {
    const here = list.filter(a => a.section === sec);
    return here.length ? [h('h2', { class: 'helpsec', i18n: 'help.sec_' + sec }),
      here.map(a => h('a', { class: 'helprow', href: '#/help/' + a.slug }, h('span', { text: a.title }), h('span', { 'aria-hidden': 'true', text: '›' })))] : null;
  }));
  const card = list.find(a => a.slug === 'your-card');
  page(h('section', { class: 'card pinned help' },
    h('h1', { i18n: 'help.heading' }),
    h('label', { class: 'helpsearch' }, icon('search', 18), input),
    results,
    me && card ? h('a', { class: 'helpnew', href: '#/help/your-card' }, h('strong', { i18n: 'help.new_here' }), h('span', { class: 'hint', i18n: 'help.new_here_sub' })) : null,
    sections,
    me ? null : h('p', { class: 'hint' }, t('help.members_more') + ' ', h('a', { href: '#/', i18n: 'signin.heading' })),
    h('p', { class: 'hint' }, t('help.still_stuck') + ' ', h('a', { href: 'mailto:support@familiarstrangers.org', text: 'support@familiarstrangers.org' }))));
  input.focus();
}

// What the icons mean (icons.js). Members only, as most articles are: signed out, it asks for sign-in and comes back
function iconsView() {
  const nav = here();
  if (!me) { rememberReturn(); return nav.run(signInView); }
  if (helpPage(nav)(h('div', { class: 'iconspage' }, backLink('#/help', t('help.heading')), iconsCard(speakerIcon)))) window.scrollTo(0, 0);
}

async function helpArticleView(slug, anchor) {
  const nav = here(), page = helpPage(nav);
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const list = await loadHelp();
  if (!list) return page(h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'help.load_failed' }), h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => nav.run(() => helpArticleView(slug, anchor)) })));
  const a = list.find(x => x.slug === slug);
  if (!a) {
    if (!me) { if (!nav.live()) return; rememberReturn(); return nav.run(signInView); }   // members-only article: sign in, then come back here
    return page(h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'help.not_found' }), h('p', {}, h('a', { href: '#/help', i18n: 'help.heading' }))));
  }
  if (me) track('help_read', a.slug); else sb.rpc('help_anon_read', { p_slug: a.slug });
  const day = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(d));
  const voted = h('p', { class: 'hint', role: 'status' });
  const vote = yes => () => { track(yes ? 'help_helpful' : 'help_not_helpful', a.slug); yn.hidden = true; voted.textContent = t('help.thanks'); };
  const yn = h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'help.yes', onclick: vote(true) }), h('button', { type: 'button', class: 'btn small ghost', i18n: 'help.no', onclick: vote(false) }));
  const fb = me ? feedbackForm('help:' + a.slug) : null;
  if (fb) fb.hidden = true;
  const related = list.filter(x => x.section === a.section && x.slug !== a.slug);
  const drawn = page(h('section', { class: 'card pinned help' },
    h('nav', { class: 'crumbs' }, h('a', { href: '#/help', i18n: 'help.heading' }), h('span', { text: ' › ' }), h('span', { i18n: 'help.sec_' + a.section })),
    h('h1', { text: a.title }),
    h('p', { class: 'hint small', text: t('help.updated', { date: day(a.updated_at) }) }),
    a.draft ? h('p', { class: 'hint draftnote', i18n: 'help.draft_note' }) : null,
    h('div', { class: 'helpbody' }, renderHelp(a.body_md)),
    me && a.try_href ? h('a', { class: 'btn block trybtn', href: a.try_href, onclick: () => track('help_try', a.slug) }, h('span', { text: t('help.try', { what: a.try_label || '' }) })) : null,
    me ? h('div', { class: 'helpvote' }, h('p', { class: 'strong', i18n: 'help.helpful' }), yn, voted,
      h('button', { type: 'button', class: 'link', i18n: 'help.send_feedback', onclick: () => { fb.hidden = !fb.hidden; if (!fb.hidden) fb.querySelector('textarea').focus(); } }), fb) : null,
    related.length ? h('div', { class: 'related' }, h('p', { class: 'label', i18n: 'help.related' }), related.map(x => h('p', {}, h('a', { href: '#/help/' + x.slug, text: x.title })))) : null,
    me ? null : h('p', { class: 'hint' }, t('help.members_more') + ' ', h('a', { href: '#/', i18n: 'signin.heading' }))));
  if (!drawn) return;
  if (anchor) { const el = document.getElementById(anchor); if (el) el.scrollIntoView(); } else window.scrollTo(0, 0);
}

// ---------- feedback: members send it, Tim reads it. Not a chat: replies go by email. ----------
let fbNotice = null;   // read-by-Tim notices still to show, loaded once per visit
async function loadFeedbackNotice() {
  const { data } = await read(s => sb.rpc('feedback_notices').abortSignal(s), { tries: 1, limitMs: 3000 });   // the first screen waits for it
  fbNotice = data && data.length ? data : null;
}
function feedbackBanner() {
  if (!fbNotice) return null;
  const about = fbNotice.map(n => n.about).join(', ');
  const bar = h('div', { class: 'fbnotice', role: 'status' },
    h('p', {}, t('feedback.notice', { about }) + ' ', h('a', { href: '#/feedback', i18n: 'feedback.see_yours' })),
    h('button', { type: 'button', class: 'iconbtn bare', 'aria-label': t('common.close'), onclick: () => { seenFeedback(); bar.remove(); } }, icon('x', 16)));
  return bar;
}
function seenFeedback() { if (!fbNotice) return; fbNotice = null; sb.rpc('feedback_notices_seen'); document.querySelectorAll('.navdot').forEach(d => d.remove()); }
function feedbackForm(where, done) {
  const box = h('textarea', { rows: 3, maxlength: 4000, 'aria-label': t('feedback.prompt') });
  const note = h('p', { class: 'hint', role: 'status' });
  const send = h('button', { type: 'submit', class: 'btn small', i18n: 'feedback.send' });
  return h('form', { class: 'fbform', onsubmit: async e => {
    e.preventDefault(); note.textContent = '';
    const body = box.value.trim(); if (!body) return;
    send.disabled = true;
    const { error } = await sb.rpc('send_feedback', { p_body: body, p_page: where, p_locale: locale() });
    send.disabled = false;
    if (error) { note.textContent = /too many/.test(error.message || '') ? t('feedback.too_many') : t('common.error'); return; }
    box.value = ''; note.textContent = t('feedback.sent'); track('feedback_send', where);
    if (done) done();
  } }, h('label', { class: 'f' }, h('span', { i18n: 'feedback.prompt' }), box), h('p', { class: 'hint', i18n: 'feedback.goes_to' }), send, note);
}
async function yourFeedbackView(justSent) {
  const nav = here(), { page } = nav;
  seenFeedback();
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data, error } = await sb.rpc('my_feedback');
  if (error) return fail(error);
  const day = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' }).format(new Date(d));
  page(h('section', { class: 'card pinned' },
    h('h1', { i18n: 'nav.feedback' }),
    (() => { const f = feedbackForm('menu', () => nav.run(() => yourFeedbackView(true))); if (justSent) f.querySelector('[role=status]').textContent = t('feedback.sent'); return f; })()),
    h('section', { class: 'card' }, h('h2', { class: 'first', i18n: 'feedback.yours' }),
    (data || []).length ? (data || []).map(f => h('div', { class: 'fbitem' },
      h('div', { class: 'headrow' }, f.about ? h('strong', { text: f.about }) : h('span'), h('span', { class: 'hint', text: day(f.created_at) })),
      h('p', { class: 'pre', text: f.body }),
      f.read_at ? h('p', { class: 'hint read' }, icon('check', 14), ' ', [t('feedback.read_by', { date: day(f.read_at) }),
        f.others ? t(f.others === 1 ? 'feedback.others_one' : 'feedback.others', { count: f.others }) : null,
        f.replied_at ? t('feedback.replied', { date: day(f.replied_at) }) : null].filter(Boolean).join(' · ')) : null))
      : h('p', { class: 'typed', i18n: 'feedback.none_yet' })));
}

// ---------- a work email's confirmation link (ticket 51) ----------
// Opened signed in (signed out, the sign-in comes first and brings you back here). Confirms at once; a link that
// doesn't work for any reason says only that. A connection that fails is tried again and never looks like a dead link.
async function workEmailConfirmView(token) {
  const nav = here(), { page } = nav, still = sameMember();   // still: opened as this member, never tried again as another
  page(h('section', { class: 'card pinned' }, h('p', { class: 'typed', i18n: 'work_confirm.checking' })));
  let res = null;
  for (let i = 0; i < 3 && !res; i++) {
    const { data, error } = /^[0-9a-f-]{36}$/i.test(token || '') ? await sb.rpc('work_email_confirm', { p_token: token }) : { data: { status: 'dead' }, error: null };
    if (!still()) return;
    if (!error && data) res = data; else await new Promise(r => setTimeout(r, 700 * (i + 1)));
    if (!still()) return;
  }
  if (!res) return page(h('section', { class: 'card pinned', role: 'alert' }, h('h1', { i18n: 'app.load_failed' }),
    h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(() => workEmailConfirmView(token)) }))));
  if (res.status === 'confirmed') {
    track('work_email_confirmed'); myCards = null; await loadMyWork();
    pickAgain(still() && myWork.find(w => w.id === res.id), still);   // nothing waits for it
    return page(h('section', { class: 'card pinned workconfirm' }, h('h1', { i18n: 'work_confirm.done_heading' }),
      h('p', { class: 'typed', text: t('work_confirm.done_body', { email: res.email || '' }) }),
      h('p', { class: 'btns' }, h('a', { class: 'btn small', href: '#/profile', i18n: 'work_confirm.to_profile' }))));
  }
  page(h('section', { class: 'card pinned workconfirm' }, h('h1', { i18n: 'work_confirm.dead_heading' }),
    h('p', { class: 'typed', i18n: 'work_confirm.dead_body' }),
    h('p', { class: 'btns' }, h('a', { class: 'btn small', href: '#/profile', i18n: 'work_confirm.to_profile' }))));
}

// ---------- settings: account, privacy, card links, delete ----------
// Sounds (new-look 104 part 3): the switch, one setting with the speaker in the menu, and the three kinds. The button beside
// each plays it, with sound on or off.
function soundsBlock() {
  const [box, row] = switchParts(t('settings.sounds_play'), false, t('settings.sounds_hint'));
  const radios = SOUND_KINDS.map(k => h('input', { type: 'radio', name: 'sound_kind', value: k }));
  const draw = () => { const s = sounds(); box.checked = s.on; radios.forEach(r => { r.checked = r.value === s.kind; }); };
  const play = () => { const i = icon('play', 12); i.firstChild.setAttribute('d', 'M5 3l16 9-16 9z'); return i; };
  const kinds = h('div', { role: 'radiogroup', 'aria-label': t('settings.sounds_kind') }, SOUND_KINDS.map((k, i) => h('div', { class: 'soundkind' },
    h('label', { class: 'ch' }, radios[i], h('span', {}, h('span', { i18n: 'sounds.' + k }), h('span', { class: 'hint', i18n: 'sounds.' + k + '_like' }))),
    h('button', { type: 'button', class: 'btn small ghost', 'aria-label': t('sounds.hear', { kind: t('sounds.' + k) }), onclick: () => hear(k) }, play(), h('span', { i18n: 'sounds.hear_it' })))));
  const all = [box, ...radios], flipped = savesItself(row, all, draw), picked = savesItself(kinds, all, draw);
  box.addEventListener('change', async () => { const on = box.checked; if (await flipped(box, () => keepSounds({ on }))) track('setting_sounds' + (on ? '_on' : '_off')); });
  radios.forEach(r => r.addEventListener('change', async () => { if (await picked(r, () => keepSounds({ kind: r.value }))) track('setting_sound_kind', r.value); }));
  draw();
  const el = h('div', { class: 'soundctl' }, row, h('h3', { class: 'label', i18n: 'settings.sounds_kind' }), kinds);
  el.draw = draw;
  return el;
}

async function settingsView() {
  const nav = here(), { page } = nav;
  readSounds();   // changed on another device since the app opened: the switch follows when it answers
  const saveCol = async (col, on) => {
    const { error } = await sb.from('profiles').update({ [col]: on }).eq('id', me.id);
    if (error) return notKept(error);
    me[col] = on; track('setting_' + col + (on ? '_on' : '_off')); return true;
  };
  // Your birthday (new-look 104): off until you switch it on. Only this one is sent, so the rest of the row stays as it is
  const saveBirthdayShown = async on => {
    if (!(await privReady())) return notKept(new Error('private details not loaded'));
    const { error } = await sb.from('profile_private').upsert({ id: me.id, birthday_shown: on });
    if (error) return notKept(error);
    priv = Object.assign(priv || {}, { birthday_shown: on }); track('setting_birthday_shown' + (on ? '_on' : '_off')); return true;
  };
  // With no birthday saved (and only when that's known) the line says so, with the way to add one
  const birthdayHint = [t('settings.birthday_shown_hint')];
  if (privLoaded && !(priv && priv.birth_day && priv.birth_month)) {
    birthdayHint.push(sentenceGap(), ...withLink('settings.birthday_none', h('a', { href: '#/profile/birthday', i18n: 'settings.birthday_add' })));
  }
  // Account: sign-in email (Supabase sends a confirmation link) and language
  const email = (session.user && session.user.email) || '';
  const emailNote = h('p', { class: 'hint', role: 'status' });
  const emailRow = h('div', { class: 'setrow' }, h('div', {}, h('span', { class: 'label', i18n: 'settings.email' }), h('div', { class: 'setval', text: email })),
    h('button', { type: 'button', class: 'btn small ghost', i18n: 'settings.email_change', onclick: async () => {
      const to = await changeEmailDialog(email);
      if (to) emailNote.textContent = t('settings.email_sent', { email: to }); } }));
  const langNow = h('div', { class: 'setval', text: (LOCALES.find(l => l.code === locale()) || {}).label || '' });
  const langRow = h('div', { class: 'setrow' }, h('div', {}, h('span', { class: 'label', id: 'setlang', i18n: 'lang.label' }), langNow),
    h('button', { type: 'button', class: 'btn small ghost', id: 'setlangbtn', 'aria-labelledby': 'setlangbtn setlang', i18n: 'settings.change', onclick: e => {
      const sel = langPicker(async code => {   // saved first: when it can't be, the page stays in the language it was in
        langNote.clear(); sel.disabled = true;
        const { error } = await sb.from('profiles').update({ locale: code }).eq('id', me.id);
        sel.disabled = false;
        if (!error) return changeLang(code, true);
        sel.value = locale(); if (notKept(error) !== null) langNote.show(sel); sel.focus();
      });
      langNow.replaceChildren(sel); e.currentTarget.remove(); sel.focus(); } }));
  const langNote = notSavedNote(langRow);

  // Your plan, only when an FS app owner set one by hand (new-look 81). Asked for with the page's other reads and put in
  // when it answers, so nothing waits for it; no answer, or no plan, leaves the page as it is.
  let planRow = null;
  read(s => sb.rpc('my_plan').abortSignal(s)).then(r => {
    if (r.state !== 'answered' || !r.data) return;
    const until = planUntil(r.data);
    planRow = h('div', { class: 'setrow', id: 'setplan' }, h('div', {}, h('span', { class: 'label', i18n: 'plan.yours' }),
      h('div', { class: 'setval', text: planLine(r.data) }), until ? h('div', { class: 'hint', text: until }) : null));
    if (emailRow.isConnected) emailRow.before(planRow);
  });

  // Card links: new codes for one card, several or all
  const links = h('div', { class: 'setact' });
  const drawLinks = cards => {
    if (!cards) { links.replaceChildren(h('p', { class: 'typed', i18n: 'card.load_failed' }), h('button', { class: 'btn small', i18n: 'common.try_again', onclick: async () => drawLinks(await loadMyCards(true)) })); return; }
    links.replaceChildren(h('p', { class: 'hint', i18n: 'settings.links_hint' }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'settings.make_codes_open', onclick: async () => {
        if (await newCodesDialog(myCards)) flash(t('settings.codes_done'), 'ok'); } }));
  };
  drawLinks(await loadMyCards(true));

  const label = key => h('h3', { class: 'label', i18n: key });
  page(
    h('section', { class: 'card pinned settings' },
      h('h1', { i18n: 'settings.heading' }),
      h('div', { class: 'settwo' },
        h('div', {},
          h('h2', { i18n: 'settings.account' }), emailRow, emailNote, langRow,
          h('h2', { id: 'privacy', i18n: 'settings.privacy' }),
          label('profile.find_heading'), findControl(me, { save: saveFind }),
          switchRow(t('profile.auto_accept'), me.auto_accept, on => saveCol('auto_accept', on), t('profile.auto_accept_hint')),
          label('settings.your_card'),
          switchRow(t('settings.pass_on'), me.pass_on, on => saveCol('pass_on', on)),
          switchRow(t('settings.card_photo'), me.card_photo, on => saveCol('card_photo', on), me.avatar_path ? null : t('settings.no_photo_yet')),
          label('settings.your_birthday'),
          switchRow(t('settings.birthday_shown'), priv && priv.birthday_shown, saveBirthdayShown, birthdayHint),
          label('bizlinks.heading'), await listSettingsBlock(),
          h('a', { class: 'setlink', href: '#/contacts/blocked/settings' }, h('span', { i18n: 'block.list' }), icon('next', 16))),
        h('div', { id: 'emails' }, h('h2', { i18n: 'settings.emails' }), await hearFromBlock(email),
          h('h2', { i18n: 'settings.sounds' }), soundsBlock())),
      h('div', { class: 'settwo' },
        h('div', {}, h('h2', { i18n: 'settings.links' }), links),
        h('div', {}, h('h2', { i18n: 'settings.delete_heading' }),
          h('div', { class: 'setact' }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'settings.delete_button', onclick: async e => {
            const btn = e.currentTarget; btn.disabled = true;
            const { data: chk } = await sb.rpc('my_delete_check');
            btn.disabled = false;
            if (nav.live()) deleteAccountDialog(chk); } }))))));
  if (planRow) emailRow.before(planRow);
}

// Change email: Save is off until the box holds another email address. Answers the new address once Supabase has sent its
// link, or null.
const EMAIL_LIKE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
async function changeEmailDialog(email) {
  const box = h('input', { type: 'email', autocomplete: 'email' });
  const typed = () => { const v = box.value.trim(); return EMAIL_LIKE.test(v) && v.toLowerCase() !== email.toLowerCase() ? v : null; };
  let sent = null;
  await settingsDialog({ title: t('settings.email_title'), cls: 'emaildlg', ok: t('common.save'),
    body: [h('p', { text: t('settings.email_body', { email }) }), field('settings.email_new', box)],
    opened: ({ ok }) => { ok.disabled = true; box.oninput = () => { ok.disabled = !typed(); }; },
    submit: async () => {
      const v = typed();
      if (!v) return false;
      const { error } = await sb.auth.updateUser({ email: v }, { emailRedirectTo: location.origin + location.pathname });
      if (error) return /already|registered|exists/i.test(error.message || '') ? 'settings.email_taken' : dialogError(error);
      sent = v; track('email_change'); return true;
    } });
  return sent;
}

// The names as a list the usual way for the language. English is en-NZ: plain en puts a comma before the last "and".
const andList = names => {
  try { return new Intl.ListFormat(locale() === 'en' ? 'en-NZ' : locale(), { type: 'conjunction' }).format(names); }
  catch (e) { return names.join(', '); }   // an old browser without Intl.ListFormat
};

// New codes for one card, several or all. The pop-up is the only confirm, so its button names what will change, and is
// greyed out until a card is picked.
function newCodesDialog(cards) {
  const work = c => (myWork.find(w => w.id === c.work_email_id) || {}).email || t('settings.work_card');
  const name = c => c.kind === 'personal' ? t('card.face_personal') : c.business || work(c);
  const line = c => c.kind === 'personal' ? t('settings.card_personal') : c.business ? t('settings.card_of', { name: c.business }) : work(c);
  const rows = cards.map(c => ({ c, box: h('input', { type: 'checkbox', value: c.id }) }));
  const all = h('input', { type: 'checkbox', class: 'allcards' });
  const chosen = () => rows.filter(r => r.box.checked).map(r => r.c);
  let okBtn = null, say = null;
  const relabel = () => {
    const list = chosen();
    say();   // what a failed save said goes once the picks change
    okBtn.disabled = !list.length;
    okBtn.textContent = !list.length ? t('settings.make_codes') : list.length === 1 ? t('settings.codes_for_one', { name: name(list[0]) })
      : list.length === rows.length ? t('settings.codes_for_all') : t('settings.codes_for_some', { cards: andList(list.map(name)) });
  };
  all.onchange = () => { rows.forEach(r => { r.box.checked = all.checked; }); relabel(); };
  rows.forEach(r => { r.box.onchange = () => { all.checked = rows.every(x => x.box.checked); relabel(); }; });
  return settingsDialog({ title: t('settings.make_codes'), cls: 'codesdlg', ok: t('settings.make_codes'), danger: true,
    body: [h('p', { i18n: 'settings.codes_body' }),
      rows.length > 1 ? h('label', { class: 'ch' }, all, h('span', { i18n: 'settings.all_cards' })) : null,
      rows.map(r => h('label', { class: 'ch' }, r.box, h('span', {}, line(r.c),
        r.c.code_changed_at ? h('span', { class: 'hint', text: ' · ' + t('settings.code_changed', { date: dayMonth(r.c.code_changed_at) }) }) : null)))],
    opened: o => { okBtn = o.ok; say = o.say; relabel(); },
    submit: async () => {
      const list = chosen();
      if (!list.length) return false;   // the button is off with nothing picked; this is the second guard
      const { data, error } = await sb.rpc('new_card_codes', { p_cards: list.map(c => c.id) });
      if (error) return dialogError(error);
      myCards = data; track('new_codes', String(list.length));
      return true;
    } });
}

// Delete: hide for 30 days (picked to start), or delete now. chk is my_delete_check's answer.
async function deleteAccountDialog(chk) {
  const option = (v, key, hint) => { const box = h('input', { type: 'radio', name: 'how', value: v, checked: v === 'hide' });
    return [box, h('label', { class: 'setopt' }, box, h('span', {}, h('strong', { i18n: key }), h('span', { class: 'hint', i18n: hint })))]; };
  const [hide, hideRow] = option('hide', 'settings.delete_hide', 'settings.delete_hide_hint');
  const [, nowRow] = option('now', 'settings.delete_now', 'settings.delete_now_hint');
  const admins = (chk && chk.only_admin) || [], lost = (chk && chk.events_lost) || 0;
  let hiddenAt = null;
  const ok = await settingsDialog({ title: t('settings.delete_heading'), cls: 'deletedlg', ok: t('settings.delete_confirm'), danger: true, cancel: false,
    buttons: shut => [h('button', { type: 'button', class: 'btn small ghost', i18n: 'settings.delete_keep', onclick: shut })],
    body: [h('p', { i18n: 'settings.delete_goes' }),
      h('ul', {}, ['settings.delete_history', 'settings.delete_lists', 'settings.delete_saved', 'settings.delete_fresh'].map(k => h('li', { i18n: k }))),
      admins.length || lost ? h('div', { class: 'confirmbox' },
        // with one office account, a sole admin's business goes to it (ticket 30); otherwise it's left with no admin
        admins.length ? h('p', { text: t(chk.office ? 'settings.delete_only_admin' : 'settings.delete_only_admin_none', { names: admins.map(b => b.name).join(', ') }) }) : null,
        lost ? h('p', { text: t('settings.delete_events', { count: lost }) }) : null) : null,
      h('div', { class: 'setopts', role: 'radiogroup', 'aria-label': t('settings.delete_heading') }, hideRow, nowRow)],
    submit: async () => {
      if (!hide.checked) { const error = await deleteAccountNow(); if (error) askHold(); return error ? dialogError(error) : true; }
      const { data, error } = await sb.rpc('set_account_deleting', { p_on: true });
      if (error) return dialogError(error);
      hiddenAt = data || new Date().toISOString(); return true;
    } });
  if (!ok) return;
  if (!hiddenAt) return accountDeleted();
  me.deleting_at = hiddenAt; track('account_hide'); flush(); render();
  askHold();
}

// Answers what went wrong, or null once the account is deleted. Then accountDeleted() says so and signs out.
async function deleteAccountNow() {
  const { data, error } = await sb.functions.invoke('account-delete', { body: { confirm: 'delete' } });
  return error || (data && data.deleted ? null : new Error('delete failed'));
}
async function accountDeleted() {
  flash(t('settings.deleted'));
  try { ['fs_face', 'fs_return'].forEach(k => localStorage.removeItem(k)); dropPendingCard(); dropSearches(); dropDetour(); } catch (e) {}
  await sb.auth.signOut();
}

// Shown instead of everything else while an account is hidden and waiting to be deleted
function deletingView() {
  const nav = here();
  closeDrawer();
  // it only opens the question, so it's plain; the yes inside the question is the red one
  const now = h('button', { type: 'button', class: 'btn ghost', i18n: 'settings.delete_now_button', onclick: () => { sure.hidden = false; yes.focus(); } });
  const yes = h('button', { type: 'button', class: 'btn danger', i18n: 'settings.delete_sure_yes', onclick: async () => {
    yes.disabled = true;
    const error = await deleteAccountNow();
    if (error) { yes.disabled = false; askHold(); return fail(error); }
    accountDeleted(); } });
  const keep = h('button', { type: 'button', class: 'btn withsax', onclick: async () => {
    keep.disabled = true;
    const { error } = await sb.rpc('set_account_deleting', { p_on: false });
    if (error) { keep.disabled = false; return fail(error); }
    me.deleting_at = null; track('account_keep'); flash(t('settings.kept'), 'ok'); location.hash = '#/profile'; render(); } }, icon('sax', 18), h('span', { i18n: 'settings.keep' }));
  const sure = h('div', { class: 'confirmbox', hidden: true }, h('strong', { i18n: 'settings.delete_sure' }), h('p', { i18n: 'settings.delete_sure_body' }),
    h('div', { class: 'btns' }, yes, h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => { sure.hidden = true; now.focus(); } })));
  nav.whole(header(), h('main', { class: 'wrap' }, h('section', { class: 'card pinned centred newform deleting' },
    h('h1', { i18n: 'settings.deleting_heading' }),
    h('p', { class: 'typed' }, withNode('settings.deleting_body', 'date', h('strong', { text: deletedOn(me.deleting_at) }))),
    h('div', { class: 'btns' },
      keep, now),
    h('p', { class: 'hint', i18n: 'settings.deleting_hint' }), sure)));
}

// ---------- an account on hold (new-look 58 part 4) ----------
// Someone whose account is on hold stays signed in and sees one page, whatever the address: this one. The database refuses
// everything else they ask for (isOnHold), and that refusal, on any answer, turns an open app to it. my_hold() is read
// beside the first reads too, and nothing waits for it there: with no answer, or a database without it, the app goes on.
// Off hold, the next load is the app again.
let held = false;      // the database says this account is on hold
// my_hold's answer, once it's read: { on_hold, deleting_at, until, kept_months }. until: when the hold ends by itself, for an
// account that joined with the email of one deleted on hold. kept_months: how long the hold is kept once this account is
// deleted. Both null, or missing, when there's nothing to say
let hold = null;
let holdAsked = null;  // that read, while it's on its way
const myHold = () => read(s => sb.rpc('my_hold').abortSignal(s));
const notHeld = () => { held = holdTurned = false; hold = holdAsked = holdUp = holdSays = null; document.title = appTitle; };   // whoever was signed in has gone
function putOnHold(answer) {
  if (held || !session) return;
  holdTurned = listening;
  held = true; hold = answer || null; stopTracking(); leaveGuard = null;
  document.querySelectorAll('dialog[open]').forEach(d => d.close());
  if (listening) render();   // before that, the app is still opening, and draws it at the end
}
// Asked where nothing would be refused: beside the first reads, and once an account is being deleted
async function askHold(asked = myHold()) {
  const mine = sameMember(), r = await asked;
  if (!mine()) return;
  if (holdAsked === asked) holdAsked = null;   // a hold made later is asked about again
  if (r.state === 'answered' && r.data && r.data.on_hold) putOnHold(r.data);
}
const WRITE_TO_US = 'mailto:support@familiarstrangers.org';
const REFUSED = 'bimp.save_failed';   // the database said no: nothing changed, and it wasn't the connection
const lineWith = (key, name, value) => withNode(key, name, h('strong', { text: value }));

// The hold page that is up now: { live, draw, say }. An answer that comes late goes to this one, whichever page asked for it
// (a new language or another address draws the page again), and what it shows is how the account stands.
let holdUp = null, holdSays = null;   // holdSays: what the last press couldn't do, until the next press
const holdPage = () => holdUp && holdUp.live() ? holdUp : null;
// What a press came to: true, and the page is drawn as things stand; or what to say on it
function holdTell(r, pressed) {
  if (!r) return;
  holdSays = r === true ? null : r;
  const pg = holdPage();
  if (pg) { if (r === true) pg.draw(pressed); else pg.say(); }
}
const appTitle = document.title;
let holdTurned = false;   // an open app has just turned to this page: the focus goes to its heading, so it's read out
function headFocus() {
  if (!holdTurned) return;
  holdTurned = false;
  const head = document.querySelector('main h1'); if (head) { head.tabIndex = -1; head.focus({ preventScroll: true }); scrollTo(0, 0); }
}

async function holdView() {
  const nav = here();
  closeDrawer();
  if (!hold) {
    nav.whole(h('p', { class: 'boot' }, '…'));
    const asked = holdAsked || myHold(); holdAsked = null;
    const [r, letIn] = await Promise.all([asked, read(s => sb.rpc('am_i_approved').abortSignal(s))]);
    if (!nav.live()) return;
    if (letIn.state === 'answered' && !letIn.data) { nav.run(() => waitingView()); return headFocus(); }   // being let in comes first
    // not read, or off hold since the refusal: loading again settles both
    if (letIn.state !== 'answered' || r.state !== 'answered' || !r.data || !r.data.on_hold) {
      nav.whole(pubHeader(changeLang), h('main', { class: 'wrap pubwrap' }, loadFailedCard(() => location.reload())));
      return headFocus();
    }
    hold = r.data;
  }
  const main = h('main', { class: 'wrap pubwrap' });
  const said = h('p', { class: 'warn', role: 'alert', hidden: true });
  const say = () => { said.hidden = !holdSays; said.textContent = holdSays ? t(holdSays) : ''; };
  // one press at a time, and what it couldn't do is said under it
  const press = run => async e => {
    const b = e.currentTarget;
    if (b.hasAttribute('aria-busy')) return;
    b.setAttribute('aria-busy', 'true'); holdSays = null; say();
    const r = await run();
    b.removeAttribute('aria-busy');
    holdTell(r, b);
  };
  const draw = pressed => {
    const going = !!hold.deleting_at;
    const foot = going ? h('div', { class: 'saybox holdgoing', role: 'status', tabindex: '-1' }, h('strong', { text: t('hold.deleted_on', { date: deletedOn(hold.deleting_at) }) }),
      h('p', { i18n: 'hold.changed_mind' }), h('button', { type: 'button', class: 'btn ghost', i18n: 'settings.keep', onclick: press(() => setDeleting(false)) }))
      : h('button', { type: 'button', class: 'holddel', i18n: 'settings.delete_heading', onclick: press(askDelete) });
    main.replaceChildren(h('section', { class: 'card holdcard' }, h('h1', { i18n: 'hold.title' }),
      ...(hold.until ? [h('p', {}, lineWith('hold.until', 'date', fullDay(hold.until))), h('p', { i18n: 'hold.again_write' })]
        : [h('p', { text: t(going ? 'hold.cant_use' : 'hold.cant_use_kept') }), h('p', { i18n: hold.email_failed ? 'hold.why_unsent' : 'hold.why' })]),
      h('div', { class: 'btns' }, h('a', { class: 'btn', href: WRITE_TO_US, i18n: 'hold.write' }), h('button', { type: 'button', class: 'btn ghost', i18n: 'nav.signout', onclick: signOut })),
      foot, going ? null : said));
    if (going) foot.append(said);
    say();
    if (pressed) { skipDoubleTap(main); land(foot, pressed); }
  };
  holdUp = { live: nav.live, draw, say };
  document.title = t('hold.title') + ' · ' + t('app.title');
  nav.whole(pubHeader(changeLang), main);
  draw(); headFocus();
}
// "Delete my account": the only admin of a business can't yet; anyone else is asked first. Answers what to say if it couldn't
async function askDelete() {
  const chk = await read(s => sb.rpc('my_delete_check').abortSignal(s));
  if (!holdPage() || hold.deleting_at || document.querySelector('dialog.holddlg')) return;   // a press on a page drawn since got here first
  if (chk.state !== 'answered' || !chk.data) { console.error(chk.error); return chk.state === 'failed' ? 'hold.not_checked' : REFUSED; }
  const names = (chk.data.only_admin || []).map(b => b.name);
  if (names.length) { ownerFirst(names); return; }
  let done = false, shut = false;
  const months = { count: hold.kept_months };
  const after = hold.until ? [h('p', { text: t('hold.still_ends', { date: fullDay(hold.until) }) })]   // what's kept, and for how long: only when it will be
    : hold.kept_months ? [h('p', { text: t('hold.lasts', months) }), h('p', { class: 'hint', text: t('hold.we_keep', months) })] : [];
  appDialog({ title: t('hold.sure'), cls: 'setdlg persondlg holddlg', ok: t('settings.delete_confirm'), danger: true, okLast: true,
    body: [h('p', {}, lineWith('hold.sure_body', 'date', deletedOn(Date.now()))), ...after],
    submit: async () => {
      const r = await setDeleting(true);
      done = r === true;
      if (shut) holdTell(r);
      return r;
    } }).then(() => { shut = true; if (done) holdTell(true, document.activeElement); });
}
// "Owns" is being the only admin, until a business has an owner (new-look 113 part 4)
function ownerFirst(names) {
  const many = names.length > 1, list = andList(names);
  const shut = e => e.currentTarget.closest('dialog').close();
  appDialog({ title: names.length > 2 ? t('hold.owner_count', { count: names.length }) : t(many ? 'hold.owner_two' : 'hold.owner_one', { names: list }),
    cls: 'setdlg persondlg holddlg owner', ok: t('hold.write'), cancel: false, okLast: true,
    body: [h('p', { text: names.length > 2 ? t('hold.owner_body_count', { names: list }) : t(many ? 'hold.owner_body_two' : 'hold.owner_body_one') }), h('p', { i18n: 'hold.owner_write' })],
    buttons: [h('button', { type: 'button', class: 'btn ghost', i18n: 'hold.not_now', onclick: shut })],
    submit: () => { location.href = WRITE_TO_US; return true; } });
}
// Starts the 30 days, or keeps the account. Twice leaves what once does, so a try with no answer is made again; when there's
// still none, how it stands says whether it landed. Answers true, or what to say
let deletePress = 0, deleteMoved = 0;   // moved: a press was made or one was saved, so a look at how it stands that left before is old
async function setDeleting(on) {
  const press = ++deletePress, mine = sameMember();
  deleteMoved++;
  const r = await sendSame(s => sb.rpc('set_account_deleting', { p_on: on }).abortSignal(s));
  if (!mine()) return false;
  const saved = r.state === 'answered' && (!on || r.data);
  if (press === deletePress && saved) { deleteMoved++; hold = { ...hold, deleting_at: on ? r.data : null }; return true; }
  if (saved) deleteMoved++; else console.error(r.error);
  if (press === deletePress && r.state !== 'failed') return REFUSED;
  // no answer, or pressed again since on a page drawn after this one: only the database knows how it stands. A look that
  // is old by the time it's back says nothing: what came after it has spoken, or will
  const at = deleteMoved, now = await myHold();
  if (!mine() || at !== deleteMoved) return false;
  const seen = now.state === 'answered' && now.data;
  if (seen && (press !== deletePress || !!now.data.deleting_at === on)) { hold = { ...hold, deleting_at: now.data.deleting_at }; return true; }
  return press !== deletePress ? false : on ? 'hold.not_deleting' : 'hold.not_kept';
}

// ---------- an account the app owner closed (new-look 58 part 4) ----------
// The database refuses this sign-in's every call, as for a deleted account, and says it was closed. This device forgets the
// sign-in, and this page stands where the sign-in page would be until the app is loaded again. Nothing is kept here. A card,
// an event or a help page still opens, as for anyone signed out.
let closed = false;
function letGoClosed() {
  memberLeft(); notHeld(); dropSignedInPendingCard();
  session = me = priv = null; privLoaded = false; moreReads = null;
}
// A sign-in whose account has gone, wherever the refusal turned up
async function signInGone(error) {
  if (!isClosed(error)) { await forgetGoneSession(); location.reload(); return; }
  if (closed) return;
  closed = true; stopTracking(); leaveGuard = null;
  document.querySelectorAll('dialog[open]').forEach(d => d.close());
  await forgetGoneSession();
  if (!listening) return;   // the app is still opening, and draws it at the end
  if (session) letGoClosed();
  holdTurned = true; render();
}
function closedView() {
  closeDrawer();
  document.title = t('closed.title') + ' · ' + t('app.title');
  here().whole(pubHeader(changeLang), h('main', { class: 'wrap pubwrap' }, h('section', { class: 'card holdcard' }, h('h1', { i18n: 'closed.title' }),
    h('p', { i18n: 'closed.mistake' }), h('div', { class: 'btns' }, h('a', { class: 'btn', href: WRITE_TO_US, i18n: 'hold.write' })))));
  headFocus();
}

// ---------- boot ----------
// Your profile and your private details, through db.js (ticket 38): tried again, with a time limit. Only an answer with
// no profile means "no profile yet". A read that fails or is refused replaces nothing: me and priv keep the last good
// copy, and saves of private details wait until they're read again (privLoaded false; privReady). It throws an error
// marked fsFailed when there's nothing to go on: at boot and sign-in (no copy yet: "Couldn't connect" with Try again,
// firstReads), or with no profile copy at all (as a failed profile read always did).
let moreReads = null;   // admin_status and your work emails, while they're still being read
async function loadMe() {
  const uid = session.user.id, hadCopy = privLoaded || !!me, asked = holdAsked = myHold();
  const [r1, r2] = await Promise.all([
    read(s => sb.from('profiles').select(PROFILE_COLS).eq('id', uid).maybeSingle().abortSignal(s)),
    read(s => sb.from('profile_private').select('*').eq('id', uid).maybeSingle().abortSignal(s))]);
  // a sign-in left from a deleted account: forget it on this device and carry on signed out (before any failure)
  if (isClosed(r1.error) || isClosed(r2.error)) closed = true;
  if (isGone(r1.error) || isGone(r2.error)) { await forgetGoneSession(); session = null; me = priv = null; privLoaded = false; return; }
  if (isOnHold(r1.error) || isOnHold(r2.error)) { putOnHold(); return; }
  askHold(asked);
  const ok1 = r1.state === 'answered', ok2 = r2.state === 'answered';
  if (!ok2) privLoaded = false;
  if (!(ok1 && ok2) && (!hadCopy || (!ok1 && !me))) throw Object.assign(new Error('first reads: ' + ((r1.error || r2.error || {}).message || 'failed')), { fsFailed: true });
  if (ok1) me = r1.data;
  if (ok2) { priv = r2.data; privLoaded = true; }
  myCards = null; myBiz = undefined; myBizAt = 0;
  if (!me) return;
  readSounds();   // nothing waits for it: until it answers, and if it can't, sound is off
  const rest = moreReads = Promise.all([adminStatus(), loadMyWork()]).then(([a]) => { if (moreReads !== rest) return; moreReads = null; adm = a; isAdmin = !!a.unlocked; });
  if (!cardNext()) return rest;
  // a card is opening and needs neither: it isn't held up. If this turns out to be the office account, the card is drawn
  // again as it shows there; any other screen waits for them (render)
  adm = NOT_ADMIN; isAdmin = false;
  rest.then(() => { if (adm.backoffice && onCard()) render(); });
}

// loadMe for boot and sign-in: true once it has read, false (the failure screen) if it couldn't.
async function firstReads() {
  try { await loadMe(); return true; } catch (e) { if (e && e.fsFailed) { console.error(e); return false; } throw e; }
}
// The failure screen for the first reads: under the header (Sign out, the language), never the profile form.
const readsShow = card => card ? here().page(card) : here().whole(h('p', { class: 'boot' }, '…'));

// Private details may be written only once they've been read. Usually they have (loadMe); after a read that failed,
// they're read again here, and a save that still can't read them is refused (the caller shows the error flash).
async function privReady() {
  if (privLoaded) return true;
  if (!session) return false;
  const uid = session.user.id;
  const r = await read(s => sb.from('profile_private').select('*').eq('id', uid).maybeSingle().abortSignal(s));
  if (r.state !== 'answered' || !session || session.user.id !== uid) return false;
  priv = r.data; privLoaded = true;
  return true;
}

// Where the app goes when it opens, or someone signs in, with no address of its own: the newest of the card they opened
// before they could connect (signed out, or with no profile yet; lib.js keeps it) and the way back to a link opened
// signed out. An address of its own always stays. The one not opened now is kept for the next time.
// A kept card opens with its share tag, and nobody is asked by it: Connect is there to press. It's let go once it has been
// on screen (scanView), so a load that fails keeps it. Someone with no profile yet is brought to it once: from then it's
// theirs (`by`), and waits for the profile to be saved.
const ownAddress = () => !/^#?\/?$|^#[^/]*(access_token|error)/.test(location.hash);
function keptCard() {
  if (!session || onCard() || (me && me.deleting_at)) return null;
  const kept = pendingCard(session.user.id);   // too old, or kept by someone else: dropped
  if (!kept || (!me && kept.by)) return null;
  const p = cardAt(kept.h || '-', kept.k, kept.f, kept.t);
  if (!p.ok) { dropPendingCard(); return null; }
  return { to: cardHash(p), at: kept.at };
}
function nextStop() {
  if (ownAddress()) return null;
  const card = keptCard(), back = savedReturn();
  if (card && !(back && back.at > card.at)) return card.to;
  return me && back ? back.to : null;   // no profile yet: the profile form first
}
// Answers true when it moved the address: the move draws that screen (hashchange), so the caller mustn't draw it as
// well, or the screen would load twice and count two views (review-fixes 39).
function goNext() {
  const back = savedReturn(), to = nextStop();
  if (me && back && back.to === (to || location.hash)) { try { localStorage.removeItem('fs_return'); } catch (e) {} }   // there now
  return !!to && goTo(to);
}
const toKeptCard = () => { const c = keptCard(); return !!c && goTo(c.to); };   // the profile is saved: back to the card
// a card is what's opening: nothing else is waited for (its own address, or a kept one)
const cardNext = () => !!onCard() || /^#\/scan\//.test(nextStop() || '');
// The card a link or a scanned code opened, for someone signed in (scan.js draws it)
function scanView(x) {
  const nav = here(), { page } = nav, uid = session.user.id, p = cardAt(decodeOr(x.h), x.k, x.f, x.t);
  const isKept = () => { const c = pendingCard(uid); return c && c.k === p.token ? c : null; };
  const letGo = () => { if (isKept()) dropPendingCard(); };   // only the card: a way back to something else stays
  const theirs = () => { const c = isKept(); if (c && !c.by) savePendingCard(p.handle, p.token, p.face, p.tag, uid); };
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  return scanCard({ p, inApp: true, who: !me ? 'new' : adm.backoffice || me.deleting_at ? 'office' : 'member',   // a hidden account can't ask either
    // an answer to a press replaces the card alone: the rest of the page, and what's being typed there, stays
    draw: node => { const old = nav.live() && document.querySelector('main > .scancard'); if (old) old.replaceWith(node); else page(node); }, live: nav.live,
    again: () => nav.run(() => scanView(x)), gone: letGo, held: () => { if (me) letGo(); else theirs(); }, asked: () => track('connect_scan'),
    limited: () => track('request_limit_hit'),
    shown: () => { if (me) letGo(); else theirs(); },
    addName: () => { savePendingCard(p.handle, p.token, p.face, p.tag, uid); nav.go('#/profile'); },
    note: person => conversationsBlock({ kind: 'member', id: person.id }, true),
    introduce: async person => { const box = await introducePanel(person.id, () => box.remove()); box.hidden = false; return box; } });
}
// The address, when it's a card's: { h, k, f, t }
const onCard = () => { const hit = matchRoute(route()); return hit && hit.row.card ? hit.p : null; };
// The card page draws it instead: signed out, or the app can't load who's signed in. The link still opens the card (rule 1).
function toCardPage(x) { location.replace(cardPage(cardAt(decodeOr(x.h), x.k, x.f, x.t))); return true; }

// A link opened while signed out (an event, a person) opens again once you're in
function rememberReturn() {
  if (/^#\/contacts\/blocked\/[0-9a-f-]{36}$/i.test(location.hash)) history.replaceState(null, '', '#/contacts/blocked');   // whom you've blocked isn't kept for whoever signs in next
  if (/^#\/search\/./.test(location.hash)) history.replaceState(null, '', '#/search');   // nor is what was searched for: it may be somebody's email
  if (ownAddress()) { try { localStorage.setItem('fs_return', JSON.stringify({ to: location.hash, at: Date.now() })); } catch (e) {} }
}
// The way back, { to, at }, if there's one and it's no more than a week old
function savedReturn() {
  let r = null; try { r = JSON.parse(localStorage.getItem('fs_return') || 'null'); } catch (e) {}
  return r && r.to && Date.now() - r.at < 7 * 864e5 ? r : null;
}
// Sets the address; true if that changed it (a hashchange, and so a render, follows)
function goTo(to) {
  const was = location.hash;
  location.hash = to;
  return location.hash !== was;
}

// The menu's count of unseen notes. Checked on each page, never blocking it; at most once every 30 seconds.
let noteCheckedAt = 0;
async function refreshNoteCount() {
  if (Date.now() - noteCheckedAt < 30000) return;
  noteCheckedAt = Date.now();
  let { data, error } = await sb.rpc('my_notification_count', { p_all: true });   // p_all: holiday_over notes too
  if (noSuchFn(error)) ({ data, error } = await sb.rpc('my_notification_count'));   // a database from before them
  if (error || data === unseenNotes) return;
  setNoteCount(data || 0);
}
function setNoteCount(n) {
  unseenNotes = n;
  const side = document.getElementById('side');
  if (side) side.querySelectorAll('a[href="#/notes"] .navcount').forEach(x => x.remove());
  const a = side && side.querySelector('a[href="#/notes"]');
  if (a && n) a.append(h('span', { class: 'navcount', text: String(n), 'aria-label': t('notes_page.unseen', { count: n }) }));
}
initBoards({ here, fail, flash, me: () => me, isAdmin: () => isAdmin, noteCount: n => { noteCheckedAt = Date.now(); setNoteCount(n); } });
initWire({ here, fail, flash, me: () => me, newPromo: () => startButton('promo') });
initWireSender({ here, fail, flash, me: () => me });
initWireEditor({ here, fail, flash, me: () => me });
initSounds({ member: () => session && me && !held ? session.user.id : null, read: () => read(s => sb.rpc('my_sounds').abortSignal(s)),
  save: (on, kind) => sb.rpc('my_sounds_save', { p_on: on, p_kind: kind }),
  changed: () => document.querySelectorAll('.speaker, .soundctl').forEach(el => el.draw()) });
// Their own roles (roles.js). An answer goes into the copies here: the profile's, and the work emails' at each business, where
// one that has a role of its own keeps it unless it's the business whose role was just set
initRoles({ here, flash, sb: () => sb, member: () => session && me && !held ? session.user.id : null, main: () => ({ id: me && me.role_id, words: me && me.roles }),
  logo: b => navLogo(b, 'sm'), names: andList, failed: notKept,
  got: (s, business) => {
    me.roles = s.main ? s.main.name : null; me.role_id = s.main ? s.main.role : null;
    if (workOf === me.id) myWork.forEach(w => { const b = w.business_id && s.businesses.find(x => x.id === w.business_id); if (b && b.at && (!w.title || b.id === business)) Object.assign(w, { title: b.at.name, role_id: b.at.role }); });
    if (business) myCards = null;
  } });
const appAdmin = () => isAdmin;   // businessView has its own isAdmin (admin of that business)

// ---------- the route table (ticket 10) ----------
// Every address the app knows, one row each. render() tries the rows in order and the first that fits draws the screen;
// an address no row fits says so (notFoundView). A path is matched part by part: a word must be there as written,
// `:name` takes whatever is there and can't be empty, `:name?` may be missing or empty, and anything after the path's
// last part is left over and ignored. view(p) gets the parts it took as p.name.
// What a row needs: every row needs a signed-in member with a profile, unless it says
//   open: true        it also works signed out (help)
//   signedOut(p)      signed out, or signed in with no profile yet, it does this instead of asking to sign in (or
//                     showing the profile form) when it answers true (a real event link goes to the public event
//                     page, CLAUDE.md rule 1)
//   admin: true       Admin: on the admin list, with the authenticator code entered in the last 30 minutes
//   card: true        a card: it opens for anyone signed in, with no profile yet too, before any other screen
//   office: true      the office account may open it (it's sent to Admin from anywhere else)
// Old addresses stay as rows that send you on with location.replace (rule 1: links never fail).
const decodeOr = s => { try { return s ? decodeURIComponent(s) : null; } catch (e) { return null; } };
const isEventId = id => /^[0-9a-f-]{36}$/i.test(id || '');
const ROUTES = [
  // Contacts and its views (8 Dec): People (with a status: connected, on_app, not_on_app), Businesses, Lists, Web, Birthdays
  { path: 'contacts/list/:id?', view: p => listPageView(p.id) },
  { path: 'contacts/lists/of/:owner?', view: p => listsTableView(false, p.owner) },   // one business's lists (its dashboard)
  { path: 'contacts/lists', view: () => listsTableView() },
  // 18 Dec: Lists got their name. Each of their old addresses lands on its list address, keeping the id and whatever follows.
  { path: 'contacts/group/:id?', view: p => location.replace('#/contacts/list' + (p.id ? '/' + p.id : '')) },
  { path: 'contacts/groups/of/:owner?', view: p => location.replace('#/contacts/lists/of' + (p.owner ? '/' + p.owner : '')) },
  // the older screen's addresses (#/contacts/groups/<me or business>[/<id>]): an owner alone lands on the Lists
  // table, an id on its list's page
  { path: 'contacts/groups/:owner/:id?', view: p => location.replace(p.id ? '#/contacts/list/' + p.id : '#/contacts/lists') },
  { path: 'contacts/groups', view: () => location.replace('#/contacts/lists') },
  { path: 'contacts/businesses/:sub?', view: p => businessesView(p.sub) },
  { path: 'contacts/web/:sub?', view: () => location.replace('#/contacts') },   // the Web view is hidden for now (dec-design 01)
  { path: 'contacts/blocked/:sub?', view: p => blockedView(p.sub) },
  { path: 'contacts/dates/:sub?', view: p => contactDatesView(p.sub) },
  { path: 'contacts/:status?', view: p => contactsView(p.status) },
  // 8 Dec: Lists and Businesses are views of Contacts; old links (a business's lists, Following, Yours) land on them
  { path: 'groups/:owner?/:id?', view: p => location.replace(p.id ? '#/contacts/list/' + p.id : '#/contacts/lists') },
  { path: 'businesses/:sub?', view: p => location.replace('#/contacts/businesses' + (p.sub ? '/' + p.sub : '')) },
  { path: 'boards/new', view: () => boardFormView(null) },
  { path: 'boards/library', view: () => boardLibraryView() },
  { path: 'boards/:id/mod', view: p => boardModView(p.id) },
  { path: 'boards/:id/edit', view: p => boardFormView(p.id) },
  { path: 'boards/:id/members', view: p => boardMembersView(p.id) },
  { path: 'boards/:id/new', view: p => boardNewPostView(p.id) },
  { path: 'boards/:id/:post?', view: p => boardView(p.id, p.post) },
  { path: 'boards', view: () => boardsView() },
  { path: 'post/:id/:reply?', view: p => boardPostView(p.id, p.reply) },
  { path: 'notes', view: () => notesView() },
  { path: 'wire/edit/:a?/:b?', view: p => wireEditView(p.a, p.b) },
  { path: 'wire/claim/:a?/:b?', view: p => wireClaimView(p.a, p.b) },
  { path: 'wire/p/:a?/:b?/:c?', view: p => wirePromoView(p.a, p.b, p.c) },
  { path: 'wire/b/:handle?/:sub?', view: p => wireBusinessView(p.handle, p.sub) },
  { path: 'wire/everything/:sub?', view: p => wireFeedView(p.sub) },
  { path: 'wire/week/:week?', view: p => wireIssueView(p.week) },
  { path: 'wire', view: () => wireIssueView(null) },
  { path: 'm/:handle/card', view: p => passCardView(p.handle) },
  { path: 'm/:handle/common', view: p => commonView(p.handle) },
  { path: 'm/:handle', view: p => memberView(p.handle) },
  // 7c: businesses you follow live in Businesses; members are contacts (On the app); Network is Contacts' Web view
  { path: 'following/businesses', view: () => location.replace('#/contacts/businesses/following') },
  { path: 'following', view: () => location.replace('#/contacts/on_app') },
  { path: 'network', view: () => location.replace('#/contacts') },
  { path: 'search/:q?/:kind?/:filters?', view: p => searchView(p.q, p.kind, p.filters) },
  { path: 'series/:id', view: p => seriesView(p.id) },
  { path: 'events/calendar/:month?', view: p => eventsCalendarView(p.month) },
  { path: 'events/map', view: () => eventsMapView() },
  { path: 'events/by/:handle', view: p => eventsByView(p.handle) },
  { path: 'events', view: () => eventsView() },
  { path: 'event/:id/:sub?', view: p => eventView(p.id, p.sub), signedOut: p => isEventId(p.id) && (location.replace('event.html?id=' + p.id.toLowerCase()), true),
    held: p => isEventId(p.id) && (location.replace('event.html?id=' + p.id.toLowerCase() + '&stay=1'), true) },
  { path: 'log/:id', view: p => logView(p.id) },
  { path: 'person/:id', view: p => personView(p.id) },
  { path: 'b/:handle/network', view: p => location.replace('#/b/' + encodeURIComponent(p.handle)) },   // hidden for now (dec-design 01)
  // signed out, a business is a door (ticket 45, doors.js); then the sign-in as before
  { path: 'b/:handle/:sub?', view: p => businessView(p.handle, p.sub),
    signedOut: p => { if (!session) noteDoor({ b: (decodeOr(p.handle) || '').replace(/^@/, '') }); return false; },
    held: p => !p.sub && (location.replace('business.html?h=' + encodeURIComponent((decodeOr(p.handle) || '').replace(/^@/, ''))), true) },
  { path: 'profile/edit', view: () => location.replace('#/profile') },   // the long form's old address
  { path: 'profile/name', view: () => profileNameView() },
  { path: 'profile/work', view: () => profileWorkView() },
  { path: 'profile/cities/:sub?', view: p => profileCitiesView(p.sub === 'add') },
  { path: 'profile/roles', view: () => profileRolesView() },
  { path: 'profile/:sub?', view: p => profileReadView(p.sub) },   // birthday opens that section
  // Admin: the screens in admin.js and wire_admin.js load only now, after the code check (laterScreen)
  { path: 'admin/feedback', admin: true, office: true, view: () => adminScreen('feedbackInboxView') },
  { path: 'admin/reports', admin: true, office: true, view: () => laterScreen('areports', 'reportsView') },   // the office account only, as Private events
  { path: 'admin/stats', admin: true, office: true, view: () => adminScreen('statsView') },
  { path: 'admin/roles', admin: true, office: true, view: () => adminScreen('adminRolesView') },
  { path: 'admin/blocked', admin: true, office: true, view: () => adminScreen('adminBlockedView') },
  { path: 'admin/flags', admin: true, office: true, view: () => adminScreen('adminFlagsView') },
  { path: 'admin/jobs', admin: true, office: true, view: () => adminScreen('adminJobsView') },
  { path: 'admin/private', admin: true, office: true, view: () => adminScreen('adminPrivateView') },   // the office account only: the view sends any other admin back
  { path: 'admin/wire/item/:id?', admin: true, office: true, view: p => wireAdminScreen('wireItemView', p.id) },
  { path: 'admin/wire/claims/:id?', admin: true, office: true, view: p => wireAdminScreen('wireClaimsView', p.id) },
  { path: 'admin/wire/cover/:id?', admin: true, office: true, view: p => wireAdminScreen('wireCoverView', p.id) },
  { path: 'admin/wire/covers', admin: true, office: true, view: () => wireAdminScreen('wireCoversPastView') },
  { path: 'admin/wire/tastemakers/:a?/:b?', admin: true, office: true, view: p => wireAdminScreen('tasteMakersView', p.a, p.b) },
  { path: 'admin/wire/:tab?/:q?', admin: true, office: true, view: p => wireAdminScreen('wirePenView', p.tab, decodeOr(p.q)) },
  { path: 'admin/:status?', admin: true, office: true, view: p => adminScreen('adminView', p.status) },   // the join list
  { path: 'card', view: () => cardView() },
  { path: 'scan/:h/:k/:f?/:t?', card: true, office: true, view: p => scanView(p), signedOut: p => !session && toCardPage(p) },
  { path: 'work-email/:token', view: p => workEmailConfirmView(p.token) },
  { path: 'feedback', view: () => yourFeedbackView() },
  { path: 'settings/feedback', view: () => yourFeedbackView() },
  { path: 'settings/:sub?', view: p => { const nav = here(); return settingsView().then(() => { if (['emails', 'privacy'].includes(p.sub) && nav.live()) { const el = document.getElementById(p.sub); if (el) el.scrollIntoView(); } }); } },
  { path: 'help/:slug?/:anchor?', open: true, office: true, view: p => p.slug === 'icons' ? iconsView() : p.slug ? helpArticleView(p.slug, p.anchor) : helpHomeView() },
];
function matchRoute(parts) {
  for (const row of ROUTES) {
    const p = {};
    const fits = row.path.split('/').every((part, i) => {
      if (part[0] !== ':') return parts[i] === part;
      p[part.slice(1).replace(/\?$/, '')] = parts[i];
      return part.endsWith('?') || !!parts[i];
    });
    if (fits) return { row, p };
  }
  return null;
}

// Files loaded later (ticket 10): the admin screens, fetched the first time an admin opens one, after the code check, so
// a member who isn't an admin never downloads them. tools/stamp.py tags these imports like the others. Each file's
// first import is release.js, which refuses to run a file from another release (a tab left open across a release):
// then the page reloads into the new one, once; if it's still mixed after that, or the download fails, the screen says
// it couldn't connect, with Try again. Try again reloads the page: a browser remembers a module that failed to download
// for as long as the page is open, so asking again in place would fail again without trying.
// The admin files get their database calls here, never from lib.js: each one asks adminAwake first (review-fixes 67).
// Idle for 30 minutes: the lock, as a page change gives, and nothing is sent. Otherwise the call counts as use.
const adminAwake = async () => { if (await adminIdle()) { render(); return false; } adminTouched(); return true; };
const adminCalls = { sb: { rpc: askFirst(adminAwake, sb.rpc.bind(sb)), functions: { invoke: askFirst(adminAwake, (...a) => sb.functions.invoke(...a)) } },
  rpc: askFirst(adminAwake, rpcTwice) };
function rpcWithin(fn, args, signal) { return sb.rpc(fn, args).abortSignal(signal); }   // for db.js's read and sendSame, which end a slow try
const LATER = {
  admin: { load: () => import('./admin.js?v=20270101103146'), init: m => m.initAdmin({ ...adminCalls, here, fail, flash, isAdmin: () => isAdmin,
    isOffice: () => !!adm.backoffice, adminKind: () => adm.kind, user: () => session && session.user.id, shortDay, decidedLine, isoDay }) },
  wire_admin: { load: () => import('./wire_admin.js?v=20270101103146'), init: m => m.initWireAdmin({ ...adminCalls, here, fail, flash,
    isAdmin: () => isAdmin, user: () => session && session.user.id, adminKind: () => adm.kind }) },
  areports: { load: () => import('./areports.js?v=20270101103146'), init: m => m.initReports({ rpc: askFirst(adminAwake, rpcWithin), andList,
    here, flash, isAdmin: () => isAdmin, isOffice: () => !!adm.backoffice, openReports: setOpenReports, recount: readOpenReports, guard: (f, was) => { if (!was || leaveGuard === was) leaveGuard = f; } }) },
};
async function laterScreen(file, name, ...args) {
  const nav = here(), f = LATER[file];
  if (!f.ready) f.ready = f.load().then(m => { f.init(m); return m; });
  let m;
  try { m = await f.ready; } catch (e) {
    f.ready = null;
    let reloaded = null; try { reloaded = sessionStorage.getItem('fs_release_reload'); } catch (x) {}
    if (e && e.fsStale && reloaded !== STAMP) {   // reload once, and only if we can remember that we did: no storage, no automatic reload
      let kept = false; try { sessionStorage.setItem('fs_release_reload', STAMP); kept = sessionStorage.getItem('fs_release_reload') === STAMP; } catch (x) {}
      if (kept && nav.live()) { location.reload(); return; }
    }
    console.error(e);
    return nav.page(h('section', { class: 'card pinned', role: 'alert' }, h('h1', { i18n: 'app.load_failed' }),
      h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => location.reload() }))));
  }
  return nav.run(() => m[name](...args));
}
const adminScreen = (name, ...args) => laterScreen('admin', name, ...args);
const wireAdminScreen = (name, ...args) => laterScreen('wire_admin', name, ...args);

// An address the app doesn't know says so, with a way to your profile (it used to show the profile quietly)
function notFoundView() {
  const nav = here(), { page } = nav;
  page(h('section', { class: 'card pinned' }, h('h1', { i18n: 'app.not_found' }),
    h('p', { class: 'btns' }, h('a', { class: 'btn small', href: '#/profile', i18n: 'app.not_found_home' }))));
}

// Each call is a new navigation (a new address, boot, sign-in or sign-out, a redraw such as a new language): earlier
// ones go stale, and after each of its own awaits a render that has gone stale stops.
async function render() {
  const nav = startNav();
  if (nav.over && !nav.base) return nav.over.nav.resume();   // a card closing over its page
  if (SHOWS.test(location.hash)) { if (wideShow() && pageUnder()) nav.stay(0); }   // a card, over the page that's there
  else if (showing) { const back = pageAt === (location.hash || '#/profile'), from = showAt; closeShow(); if (back) nav.stay(window.scrollY, from); }
  const parts = partsOf(location.hash), [r, arg] = parts, hit = matchRoute(parts), row = hit ? hit.row : {};
  if (!session && row.open) return nav.run(() => row.view(hit.p));
  if (!session && row.signedOut && nav.run(() => row.signedOut(hit.p))) return;
  if (!session && closed) return nav.run(() => closedView());
  if (!session) { rememberReturn(); const n = window.__fsNotice; window.__fsNotice = null; return nav.run(() => signInView(n)); }
  // on hold: their one page, whatever the address. A card, an event and a business still open, on their public pages
  if (held) return row.card ? toCardPage(hit.p) : row.held && row.held(hit.p) || nav.run(() => holdView());
  // the first reads haven't worked (boot or sign-in shows this screen and waits on it; a redraw, say a new language,
  // shows it again, its Try again starting over): never the first-profile form (ticket 38)
  if (!me && !privLoaded) return row.card ? toCardPage(hit.p) : nav.page(loadFailedCard(() => location.reload()));
  if (!me && !row.card) {
    // signed in with no profile yet (loadMe read the row and found none; a failed read never gets here): an
    // event link opens the public page, so the event isn't lost behind the profile form. The public page sends people
    // back here only when the database says member: true, so this can't bounce.
    if (row.signedOut && nav.run(() => row.signedOut(hit.p))) return;
    const { data: ok } = await sb.rpc('am_i_approved');
    return nav.run(() => ok ? profileView() : waitingView());
  }
  if (me && moreReads && !row.card) { await moreReads; if (!nav.live()) return; }   // left over from opening on a card
  if (me && me.deleting_at && !row.card) return nav.run(() => deletingView());
  if (adm.backoffice && !row.office) { nav.go('#/admin'); return; }   // the office account is back office only
  if (row.admin) {   // Admin needs the authenticator code, and asks again after 30 minutes idle
    if (!adm.listed) { nav.go('#/profile'); return; }
    const locked = !adm.unlocked || await adminIdle();
    if (!nav.live()) return;
    if (locked) { setOpenReports(null); reportsAt = 0; }   // read again once it's open
    // a lock that can't load (no connection) never leaves the old Admin screen up: its blocked calls don't answer (askFirst)
    if (locked) return lockView(nav.page, async () => { adm = await adminStatus(); isAdmin = !!adm.unlocked; render(); })
      .catch(e => { console.error(e); nav.page(loadFailedCard(() => render())); });
    adminTouched();
    if (adm.backoffice && Date.now() - reportsAt > 30000) readOpenReports();
  }
  track('view', r === 'event' || r === 'b' ? arg : null);   // event and business pages say which; member pages never do
  if (me) refreshNoteCount();
  if (me && !adm.backoffice && (myBiz === null || Date.now() - myBizAt > 60000)) refreshMyBiz();   // My businesses in the menu, never blocking the page
  if (!(r === 'contacts' && arg === 'businesses')) dropDetour();   // left the make-a-business form: the way back to a new event or promo goes (ticket 11)
  return nav.run(() => hit ? row.view(hit.p) : notFoundView());
}

(async function boot() {
  // a sign-in from an account deleted elsewhere: any screen's refusal signs this device out and starts again
  // an account put on hold: the app turns to the page that says so
  onGoneRefusal(signInGone, () => putOnHold());
  await untilLoaded(() => loadLocale(pickLocale()), bareShow);
  let linkProblem = null, moved = false;   // moved: the address was changed here, and its hashchange draws the screen
  const urlInfo = new URLSearchParams(location.hash.replace(/^#/, '') || location.search.slice(1));
  if (urlInfo.get('error_description') || urlInfo.get('error')) {
    linkProblem = t('signin.link_expired');
    history.replaceState(null, '', location.pathname);
  }
  // A card or event link never waits on a sign-in that can't be renewed on this connection: its public page opens it
  const linked = () => { const m = location.hash.match(/^#\/event\/([^/?]+)\/?$/); return m && isEventId(m[1]) ? 'event.html?id=' + m[1].toLowerCase() + '&stay=1' : null; };
  if ((onCard() || linked()) && await sessionSoon(6000) === undefined) {
    if (onCard()) return toCardPage(onCard());
    if (linked()) return location.replace(linked());
  }
  const { data, error: unsure } = await sb.auth.getSession();
  session = data.session;
  if (!session && !unsure) dropSearches();   // the sign-in ran out, or ended on another page
  if (session) {
    const card = onCard();
    if (!card) await untilLoaded(firstReads, readsShow); else if (!await firstReads()) return toCardPage(card);
    if (me && me.locale && me.locale !== locale()) await untilLoaded(() => loadLocale(pickLocale(me.locale)), bareShow);
    if (me) { startTracking(); flushShares(); const notice = loadFeedbackNotice(); if (!cardNext()) await notice; syncTimezone(me.id); }
    moved = !held && !closed && goNext();
  }
  if (closed && session) letGoClosed();   // closed while the app was still opening
  listening = true;
  sb.auth.onAuthStateChange(async (event, s) => {
    if (session && !(s && s.user.id === session.user.id)) { memberLeft(); notHeld(); }
    if (event === 'TOKEN_REFRESHED') { session = s; return; }
    if (event === 'SIGNED_OUT') { dropSearches(); dropSignedInPendingCard(); }   // an expired session, another tab: a card kept signed out stays
    const was = !!session; session = s;
    if (s) closed = false;   // somebody has signed in here since
    if (dropOpen && !(s && me && s.user.id === me.id)) dropOpen();   // another member, or none: what the last one had open leaves the screen
    if (s) codeSentTo = null;   // signed in: whoever signs in here next starts at the email step
    if (s && !was) { await untilLoaded(firstReads, readsShow); if (held) return; if (me) { startTracking(); flushShares(); syncTimezone(me.id); } if (closed || !goNext()) render(); }
    if (!s && was) { stopTracking(); me = priv = null; privLoaded = false; moreReads = null; render(); }
  });
  let lastHash = location.hash;
  window.addEventListener('hashchange', e => {
    if (e.oldURL && !navNow.base) navNow.at = new URL(e.oldURL).hash || '#/profile';   // a page can have changed its own address
    const stays = !!beneath();   // a card opening over this page, or closing: nothing is left, so nothing is asked
    if (!stays && leaveGuard && leaveGuard() && !confirm(t('edit.leave'))) { history.replaceState(null, '', lastHash || '#/'); return; }
    const leftCard = lastHash.startsWith('#/scan/');   // no profile yet: from the card to the profile form, and back
    if (!stays) leaveGuard = null;
    lastHash = location.hash;
    if (!SHOWS.test(location.hash)) { document.body.classList.remove('showing'); keepAwake(false); }
    if ((session && me) || !session || held || leftCard || onCard()) render();   // signed out: help pages and sign-in
  });
  window.addEventListener('beforeunload', e => { if (leaveGuard && leaveGuard()) { e.preventDefault(); e.returnValue = ''; } });
  window.__fsNotice = linkProblem;
  if (!moved) render();
})().catch(fail);
