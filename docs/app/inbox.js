// The inbox (new-look 106): a member's messages in three tabs, and the number beside Inbox in the menu.
// Opening the page marks nothing; opening a message marks that one. Done and Put back show at once; one that doesn't save
// comes back and says so.
//
// A kind of message is one line in KINDS and its words (inbox.k_<kind>, notes_page.<kind>):
//   to(m)      the address it opens. A kind with none opens here instead: beside the list on a computer, over it on a phone
//   open(m)    what's in the opened message, under its label
//   action(m)  its one button in the row, or null
//   face(m)    the picture: a person's, or `square: true` for a business or a board
// A kind that isn't here (the database is newer than this page) is a plain row that opens to say so.
import { sb, h, icon, goneHandle, noSuchFn, backLink } from './lib.js?v=20270102170754';
import { t, locale, formatDate } from './i18n.js?v=20270102170754';
import { avatar, logoBox, mediaUrl } from './media.js?v=20270102170754';
import { read, sameMember } from './db.js?v=20270102170754';
import { track } from './activity.js?v=20270102170754';

let ctx = null;   // { here, flash, shown(n) } from app.js; shown draws the menu's number
export function initInbox(c) { ctx = c; }

// ---------- one member's ----------
// The number, and the tab and filter they were last on. Another person signing in on this browser starts again
let mine = null;
const own = () => mine && mine.still() ? mine : mine = { still: sameMember(), number: 0, countedAt: 0, tab: 'priority', types: [], open: null, busy: new Set(), answered: new Set() };   // busy, answered: invites with an answer being saved, and with one saved
export const inboxNumber = () => own().number;
function show(me, n) {
  if (!me.still()) return;
  me.number = Math.max(0, n || 0); ctx.shown(me.number);
  document.querySelectorAll('.inbox .msgbdg').forEach(b => badge(b, me.number));   // beside Priority, on the page
}
const badge = (b, n) => { b.textContent = String(n); b.hidden = !n; b.setAttribute('aria-label', t('inbox.unread', { count: n })); return b; };

// Presses go to the database one at a time, in the order they were made, whichever page they were made on. Until the last of
// them has answered, the number is the one worked out here: `by` is what a press takes off it or puts back.
// job answers { ok, unread }.
let last = Promise.resolve(), waiting = 0, presses = 0;
function press(me, by, job) {
  waiting++; presses++;
  if (by) show(me, me.number + by);
  const p = last.then(async () => {
    let r = { ok: false };
    try { if (me.still()) r = await job(); } catch (e) { console.error(e); }
    waiting--;
    if (!r.ok && by) show(me, me.number - by);
    if (r.ok && r.unread != null && !waiting) show(me, r.unread);
    return r.ok;
  });
  last = p;
  return p;
}
// A number the database gave with something else, unless a press has been made since it was asked
const heard = (me, at, n) => { if (at === presses && !waiting && n != null) { me.countedAt = Date.now(); show(me, n); } };

// Read as each page opens, at most twice a minute, and whenever they come back to the tab (now)
export async function countInbox(now) {
  const me = own(), at = presses;
  if (!now && Date.now() - me.countedAt < 30000) return;
  me.countedAt = Date.now();
  const r = await read(s => sb.rpc('inbox_count').abortSignal(s), null, me.still);
  if (r.state === 'answered' && r.data) heard(me, at, r.data.unread);
}

const markRead = (me, m) => press(me, m.place === 'priority' && !m.done ? -1 : 0, async () => {
  const r = await read(s => sb.rpc('inbox_read', { p_id: m.id }).abortSignal(s), null, me.still);   // sent twice it does what once does
  return { ok: r.state === 'answered', unread: r.data && r.data.unread };
});

// Done (on) or put back. Sent once. With no answer it's read back, and it's read first when an earlier press was left unsure.
const markDone = (me, m, on) => press(me, m.place === 'priority' && !m.read ? (on ? -1 : 1) : 0, async () => {
  // the message right after this place in the Done tab: this one, if it's there
  const isDone = async () => {
    const r = await read(s => sb.rpc('inbox_page', { p_tab: 'done', p_types: null, p_before: m.created_at, p_before_id: m.id + 1, p_limit: 1 }).abortSignal(s), null, me.still);
    return r.state !== 'answered' || !r.data ? null : { on: (r.data.rows || []).some(x => x.id === m.id), unread: r.data.unread };
  };
  if (m.unsure) {
    const now = await isDone();
    if (!now) return { ok: false };
    m.unsure = false;
    if (now.on === on) return { ok: true, unread: now.unread };
  }
  if (!me.still()) return { ok: false };
  const r = await read(s => sb.rpc('inbox_done', { p_id: m.id, p_on: on }).abortSignal(s), { tries: 1 }, me.still);
  if (r.state === 'answered') return { ok: true, unread: r.data && r.data.unread };
  if (r.state === 'refused') return { ok: false };
  const now = await isDone();
  m.unsure = !now;
  return now ? { ok: now.on === on, unread: now.unread } : { ok: false };
});

// ---------- the kinds ----------
const TYPES = ['mentions', 'events', 'boards', 'connections', 'wires', 'other'];
const business = m => (m.business || {}).name || '';
const board = m => (m.board || {}).name || '';
const post = m => '#/post/' + m.post.id + (m.reply_id ? '/' + m.reply_id : '');
const onBoard = m => m.post ? post(m) : m.board ? '#/boards/' + m.board.id : '#/boards';
const itsInbox = m => m.business && m.business.handle ? '#/b/' + m.business.handle + '/inbox' : onBoard(m);
const link = key => (m, l) => ({ key, href: l.to(m) });
const square = b => ({ square: true, name: (b || {}).name || t('app.title'), logo_path: (b || {}).logo_path });
const KINDS = {
  board_mention: { place: board, to: onBoard, action: link('inbox.a_reply') },
  board_reply: { place: board, to: onBoard },
  board_answer: { place: board, to: onBoard },
  board_approved: { place: board, to: onBoard, face: m => square(m.board) },
  board_invite: { to: () => '#/boards', invite: 'board', action: (m, l, v) => ({ key: 'boards.accept', saves: true, run: () => v.join(m) }) },
  board_request: { place: board, to: m => m.board ? '#/boards/' + m.board.id + '/mod' : '#/boards' },
  board_report: { place: board, to: onBoard, action: link('inbox.a_see') },
  team_invite: { place: business, invite: 'team', face: m => square(m.business), action: (m, l, v) => ({ key: 'inbox.a_see', run: () => v.open(m) }), open: (m, v) => teamInvite(m, v) },
  holiday_over: { to: m => m.business && m.business.handle ? '#/b/' + m.business.handle : '#/settings', face: m => square(m.business),
    action: (m, l) => m.business && m.business.handle ? { text: t('inbox.a_view', { name: business(m) }), href: l.to(m) } : null },
  wire_cover_due: { to: () => '#/admin/wire/cover', face: () => square(), action: link('inbox.a_pick') },
  business_mention: { place: business, to: itsInbox, badge: true, action: link('inbox.a_reply') },
  business_claim: { place: business, to: itsInbox, badge: true, action: link('inbox.a_see') },
};
const PLAIN = { face: m => m.from ? null : square(), open: m => [h('p', { i18n: 'inbox.plain_body' }), h('div', { class: 'btns' },
  h('button', { type: 'button', class: 'btn', i18n: 'common.reload', onclick: () => { history.replaceState(history.state, '', LIST + '/' + m.id); location.reload(); } }))] };   // the address is this message's, so it's open again after
const kindOf = m => Object.prototype.hasOwnProperty.call(KINDS, m.kind) ? KINDS[m.kind] : PLAIN;
const label = m => t(kindOf(m) === PLAIN ? 'inbox.k_plain' : 'inbox.k_' + m.kind);

function nameOf(m) {
  if (m.from && (m.from.former || goneHandle(m.from.handle))) return t('net.former_member');
  return (m.from && m.from.name) || t('boards.someone');
}
function line(m) {
  const d = m.detail || {}, v = { name: nameOf(m), board: board(m), post: (m.post || {}).title || '', count: m.count || 1, others: m.others || 0, business: business(m) };
  if (kindOf(m) === PLAIN) return t('inbox.plain');
  if (m.kind === 'holiday_over') {   // what they missed: only the kinds that happened
    const parts = [];
    if (d.events > 0) parts.push(t('bizlinks.n_events', { count: d.events }));
    if (d.promos > 0) parts.push(t('bizlinks.n_promos', { count: d.promos }));
    return parts.length === 2 ? t('bizlinks.missed_two', { business: v.business, a: parts[0], b: parts[1] })
      : parts.length ? t('bizlinks.missed_one', { business: v.business, a: parts[0] }) : t('bizlinks.missed_none', { business: v.business });
  }
  if (m.kind === 'team_invite') { const role = String(d.title || '').trim();
    return role ? t('notes_page.team_invite_as', { business: v.business, role }) : t('notes_page.team_invite', v); }
  if (m.kind === 'board_reply' && v.others) return t(v.others === 1 ? 'notes_page.board_reply_other' : 'notes_page.board_reply_others', v);   // picked by others, never by count (t() swaps _one on count)
  if (m.kind === 'board_reply' && v.count > 1) return t('notes_page.board_reply_many', v);
  return t('notes_page.' + m.kind, v);
}
function age(iso) {
  const at = new Date(iso), min = Math.floor((Date.now() - at) / 60000);
  const text = min < 1 ? t('inbox.now') : min < 60 ? t('inbox.minutes', { n: min }) : min < 1440 ? t('inbox.hours', { n: Math.floor(min / 60) }) : min < 10080 ? t('inbox.days', { n: Math.floor(min / 1440) })
    : new Intl.DateTimeFormat(locale() === 'en' ? 'en-GB' : locale(), { day: 'numeric', month: 'short', year: at.getFullYear() === new Date().getFullYear() ? undefined : 'numeric' }).format(at);
  return h('time', { datetime: iso, title: formatDate(iso), text });
}
const twoLetters = name => String(name || '?').trim().split(/\s+/).slice(0, 2).map(w => [...w][0] || '').join('').toUpperCase();
const squareEl = (b, cls) => mediaUrl(b.logo_path) ? logoBox(b.logo_path, b.name, cls) : h('span', { class: 'logo ' + cls, 'aria-hidden': 'true', text: twoLetters(b.name) });
function faceOf(m, big) {
  const k = kindOf(m), f = k.face && k.face(m);
  if (f && f.square) return h('span', { class: 'msgface' }, squareEl(f, big ? 'msgbig' : 'msgsq'));
  return h('span', { class: 'msgface' }, avatar({ name: nameOf(m), avatar_path: (m.from || {}).avatar_path }), k.badge && m.business ? squareEl(m.business, 'msgbadge') : null);
}

// A place on a team: its name, the line, Accept and Decline while it still waits
function teamInvite(m, v) {
  const inv = v.invite(m), b = m.business || {}, off = !!inv && v.me.busy.has(inv.id);
  const answer = accept => async () => {
    if (v.me.busy.has(inv.id)) return;
    v.me.busy.add(inv.id); m.said = null; v.redraw(m);
    const r = await answerTeam(v.me, inv.id, accept);
    v.me.busy.delete(inv.id);
    if (!v.me.still()) return;
    if (!r) return v.tell(m, t('settings.not_saved'));
    v.answered(m, inv.id, r === 'accepted' || r === 'declined');
    v.end(m, h('p', { class: 'typed small', role: 'status', text: r === 'accepted' ? t('team.accepted', { business: b.name }) : r === 'declined' ? t('team.declined') : t('team.gone') }));
    if (r === 'accepted' || r === 'declined') track('team_invite_' + r);
  };
  return [h('div', { class: 'msgwho' }, faceOf(m, true), h('h2', { tabindex: '-1' }, b.handle ? h('a', { href: '#/b/' + b.handle, text: b.name }) : b.name || label(m))),
    h('p', { text: line(m) }),
    inv ? [h('div', { class: 'btns' },
      h('button', { type: 'button', class: 'btn withsax', disabled: off, onclick: answer(true) }, icon('sax', 18), h('span', { i18n: 'team.accept' })),
      h('button', { type: 'button', class: 'btn ghost', i18n: 'team.decline', disabled: off, onclick: answer(false) }))]
      : inv === null ? h('p', { class: 'hint', i18n: 'team.gone' }) : null].flat();   // undefined: not known yet
}
// 'accepted', 'declined' or another word for one that's no longer open; null when it isn't saved. An answer is sent once. When
// none comes back the invites are read: still there, it wasn't saved; gone, sending it again changes nothing and says what became of it.
async function answerTeam(me, id, accept) {
  const send = () => read(s => sb.rpc('team_invite_answer', { p_invite: id, p_accept: accept }).abortSignal(s), { tries: 1 }, me.still);
  let r = await send();
  if (r.state === 'failed') {
    const now = await teamInvites(me);
    if (now && !now.has(id) && me.still()) r = await send();
  }
  if (r.state === 'answered') return (r.data || {}).status || 'gone';
  return r.error && r.error.code === 'P0002' ? 'gone' : null;
}
// The invites still waiting, by id; null when they couldn't be read
async function teamInvites(me) {
  const r = await read(s => sb.rpc('my_team_invites').abortSignal(s), null, me.still);
  return r.state === 'answered' ? new Map((r.data || []).map(i => [i.id, i])) : noSuchFn(r.error) ? new Map() : null;
}
async function boardInvites(me) {
  const r = await read(s => sb.rpc('my_boards').abortSignal(s), null, me.still), d = r.data || {};
  return r.state === 'answered' ? Object.assign(new Map((d.invites || []).map(i => [i.id, i])), { on: new Set((d.mine || []).map(b => b.id)) }) : null;
}

// ---------- the page ----------
const wide = () => matchMedia('(min-width:900px)').matches;
const HOCKEY = '<svg class="hky" viewBox="0 0 560 240" aria-hidden="true"><rect class="hkw" x="2" y="2" width="556" height="236" rx="24"/><path class="hkg" d="M558 76a44 44 0 0 0 0 88z"/>'
  + '<path class="hkn" d="M280 2V238M2 76a44 44 0 0 1 0 88M558 76a44 44 0 0 0 0 88"/><circle class="hkn" cx="280" cy="120" r="40"/><path class="hkn hkt" d="M4 76V164M556 76V164"/>'
  + '<g class="hkp"><circle class="hkd" r="12"/></g><g class="hkl"><circle class="hkm" r="22"/><circle class="hkw" r="10"/></g><g class="hkr"><circle class="hkk" r="22"/><circle class="hkw" r="10"/></g></svg>';

// An opened message has an address, #/notes/<id>. On a phone, where it takes the whole page, opening one is a step in the
// browser's history, so Back returns to the list as it was; app.js asks inboxAt first when the address changes.
const LIST = '#/notes', idAt = hash => (/^#\/notes\/(\d+)$/.exec(hash) || [])[1] || null;
let onScreen = null, redraw = null;   // the inbox that's on the page: takes an address, and draws itself again
export const inboxAt = hash => !!onScreen && (hash === LIST || !!idAt(hash)) && onScreen(idAt(hash));

export async function inboxView(id) {
  const nav = ctx.here(), me = own(), on = () => me.still() && nav.live();
  const was = document.querySelector('main .inbox') ? me.open : null;   // this page being read again: what was open stays open
  me.open = null;
  nav.page(h('p', { class: 'hint', i18n: 'common.loading' }));

  let rows = [], next = null, total = 0, types = {}, opened = null, turn = 0, problem = false, moreProblem = false, loading = true, fetching = false, paneSays = null;
  let want = null, lost = false, placeY = null, leaving = null;   // want: the message the address asks for; lost: it isn't there; placeY: where the list was when one was opened
  let wait = {}, waitFailed = false;   // wait.team, wait.board: the invites still waiting, once read
  const list = h('ul', { class: 'plain msglist' }), note = h('div', { class: 'msgnote' }), under = h('div', { class: 'msgunder' }), chips = h('div', { class: 'msgchips', hidden: true }), tabs = h('div', { class: 'seg msgtabs', role: 'group', 'aria-label': t('inbox.heading') });
  const pane = h('section', { class: 'msgpane', hidden: true }), panel = h('aside', { class: 'msgfilter', 'aria-label': t('inbox.filter'), hidden: true });
  const sheet = h('dialog', { class: 'msgsheet', 'aria-label': t('inbox.filter'), onclose: () => drawFilter(false), onclick: e => { if (e.target === sheet) sheet.close(); } });
  const funnel = h('button', { type: 'button', class: 'iconbtn sq', 'aria-label': t('inbox.filter'), 'aria-expanded': 'false', onclick: () => filter(funnel.getAttribute('aria-expanded') !== 'true') }, icon('filter'));
  const head = h('div', { class: 'msghead' }, h('div', { class: 'msgtop' }, h('h1', { tabindex: '-1', i18n: 'inbox.heading' }), funnel), tabs);
  const root = h('div', { class: 'inbox' }, h('section', { class: 'card msgbox' }, h('div', { class: 'msgcol' }, head, chips, note, list, under), pane), panel, sheet);
  const shown = () => rows.filter(m => !m.moving);

  const ask = (kinds, from, n, tab) => read(s => sb.rpc('inbox_page', { p_tab: tab || me.tab, p_types: kinds.length ? kinds : null,
    p_before: from ? from.p_before : null, p_before_id: from ? from.p_before_id : null, p_limit: n }).abortSignal(s), null, on);

  // ----- reading -----
  async function load(id, looked) {   // looked: that message, when it's already been found further down
    want = id || null; lost = false;
    const at = ++turn, mineNow = () => at === turn && on();
    loading = true; problem = moreProblem = waitFailed = fetching = false; rows = []; next = null; wait = {};
    shut(); draw();
    await last;   // a press still being saved comes first, or its message would show where it no longer is
    if (!mineNow()) return;
    const asked = presses, r = await ask(me.types, null, 30);
    if (!mineNow()) return;
    const failed = () => { loading = false; problem = true; rows = []; draw(); };
    if (r.state !== 'answered' || !r.data) { console.error(r.error); return failed(); }
    rows = r.data.rows || [];
    if (want && !rows.some(m => String(m.id) === want)) {
      const m = looked || await look(want, mineNow);
      if (!mineNow()) return;
      if (m === undefined) return failed();
      if (m) {   // it goes in the list, at the top, so all a message can do works for it; first the tab and filter that have it
        const tab = m.done ? 'done' : me.tab === 'done' || (me.tab === 'priority' && m.place !== 'priority') ? 'everything' : me.tab, hid = me.types.length && !me.types.includes(m.type);
        if (tab !== me.tab || hid) { me.tab = tab; if (hid) me.types = []; return load(want, m); }
        rows.unshift(m);
      } else lost = true;
    }
    loading = false; ({ next, total, types } = r.data);
    heard(me, asked, r.data.unread);
    draw();
    invites(mineNow, true);
  }
  // A message that isn't on the first page: null when it's nowhere, undefined when that couldn't be read
  async function look(id, mineNow) {
    for (const tab of ['everything', 'done']) for (let from = null, i = 0; i < 10; i++) {
      const r = await ask([], from, 100, tab);
      if (!mineNow()) return null;
      if (r.state !== 'answered' || !r.data) { console.error(r.error); return undefined; }
      const m = r.data.rows.find(x => String(x.id) === id);
      if (m) return m;
      if (!(from = r.data.next)) break;
    }
    return null;
  }
  // Opens what the address asked for, once the list is on the page
  function arrive() {
    if (!want || problem || !on()) return;
    const m = rows.find(x => String(x.id) === want), k = m && kindOf(m), to = k && k.to && k.to(m);
    want = null;
    if (to) { seen(m); return nav.swap(to); }
    if (m) openHere(m, true); else nav.address(LIST);
  }
  async function more(btn) {
    const at = turn;
    if (fetching) return;
    fetching = true; if (btn) btn.disabled = true;
    const r = await ask(me.types, next, 30);
    if (at !== turn || !on()) return;
    fetching = false;
    moreProblem = r.state !== 'answered' || !r.data;
    const before = rows.length;
    if (!moreProblem) { const have = new Set(rows.map(m => m.id)); rows.push(...(r.data.rows || []).filter(m => !have.has(m.id))); next = r.data.next; }
    draw();
    if (btn && rows[before] && rows[before].el) rows[before].el.querySelector('.msgline').focus({ preventScroll: true });
    invites(() => at === turn && on());
  }
  // Which invites still wait: an answered one has no buttons, wherever its message is. On a first page, one that waits but
  // whose message is further down is looked for and shown at the top.
  async function invites(mineNow, first) {
    const has = kind => rows.some(m => m.kind === kind), front = me.tab !== 'done', all = me.tab === 'everything', picked = type => !me.types.length || me.types.includes(type);
    waitFailed = false;
    const get = async (key, needed, from) => { if (needed && !wait[key]) { const got = await from(me); if (got) wait[key] = got; else waitFailed = true; } };
    await Promise.all([get('team', has('team_invite') || (front && next && picked('other')), teamInvites), get('board', has('board_invite') || (all && next && picked('boards')), boardInvites)]);
    if (!mineNow()) return;
    draw();
    if (!first) return;
    for (const [key, type, kind] of [['team', 'other', 'team_invite'], ['board', 'boards', 'board_invite']]) {
      if (!front || !wait[key] || !picked(type) || (key === 'board' && !all)) continue;
      const missing = () => [...wait[key].values()].filter(i => !rows.some(m => m.kind === kind && inviteOf(m) === i));
      for (let from = next, i = 0; from && missing().length && i < 5; i++) {
        const r = await ask([type], from, 100);
        if (!mineNow()) return;
        if (r.state !== 'answered' || !r.data) { waitFailed = true; break; }
        const left = missing(), have = new Set(rows.map(m => m.id));
        rows.unshift(...(r.data.rows || []).filter(m => m.kind === kind && !have.has(m.id) && left.includes(inviteOf(m))));
        from = r.data.next;
      }
    }
    draw();
  }
  // Its invite while that waits, null once it doesn't, undefined until that's known
  function inviteOf(m) {
    const key = kindOf(m).invite, all = wait[key], id = (m.points || {}).id || (m.detail || {}).invite;
    if (m.gone) return null;
    const i = !all ? undefined : all.get(id) || (key === 'board' && !id && m.board && [...all.values()].find(i => i.board_id === m.board.id)) || null;
    return i && me.answered.has(i.id) ? null : i;
  }

  // ----- drawing -----
  function draw() {
    if (!on()) return;
    drawTabs(); drawChips(); drawFilter();
    const here = shown(), at = document.activeElement, m = here.find(x => x.el && x.el.contains(at)), cls = m && ['msgline', 'msgact', 'msgdone'].find(c => at.classList.contains(c));
    rows.forEach(x => { if (x.moving && x.el) x.el.hidden = true; else x.el = rowEl(x); });   // a row on its way out stays as it was, unseen, until it's saved
    list.replaceChildren(...rows.map(x => x.el));
    if (cls) (m.el.querySelector('.' + cls) || m.el.querySelector('.msgline')).focus({ preventScroll: true });
    if (opened && !opened.settled && paneSays !== inviteSays(opened)) drawPane();
    note.replaceChildren(...(loading || problem ? [] : [lost ? h('div', { class: 'searchbox', role: 'status' }, h('strong', { i18n: 'inbox.lost' }), h('p', { i18n: 'inbox.lost_body' })) : null,
      waitFailed ? trouble(againInvites, 'inbox.invites_failed') : null].filter(Boolean)));
    const none = !here.length && !loading && !problem;
    under.replaceChildren(...(loading || (none && next && !moreProblem) ? [h('p', { class: 'hint', i18n: 'common.loading' })]
      : problem ? [trouble(() => load(want).then(arrive))]
      : moreProblem ? [trouble(() => more())]
      : none ? [empty()]
      : next ? [h('button', { type: 'button', class: 'btn small ghost more', i18n: 'common.show_more', onclick: e => more(e.currentTarget) })] : []));
    if (none && next && !moreProblem) more();   // all that was here is Done, and there's more
  }
  const againInvites = () => { const at = turn; return invites(() => at === turn && on(), true); };
  const inviteSays = m => { const i = kindOf(m).invite ? inviteOf(m) : null; return i !== undefined ? i : waitFailed ? 'failed' : 'reading'; };
  // The app's words for something that didn't load; `key`, when only a part of the page didn't, says which
  function trouble(again, key) {
    return h('div', { class: 'searchbox', role: 'alert' }, h('strong', { i18n: key || 'search.failed' }), h('p', { i18n: 'search.failed_body' }),
      h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: e => { e.currentTarget.disabled = true; again(); } }));
  }
  function empty() {
    const filtered = me.types.length > 0, box = h('div', { class: 'msgempty' }, h('p', { role: 'status', i18n: filtered ? 'inbox.none_filtered' : me.tab === 'done' ? 'inbox.none_done' : 'inbox.none' }));
    if (!filtered) box.insertAdjacentHTML('beforeend', HOCKEY);   // the game is for an empty tab; a filter has its Clear beside its chips
    return box;
  }
  function drawTabs() {
    const at = tabs.contains(document.activeElement) && document.activeElement.dataset.tab;
    tabs.replaceChildren(...[['priority', 'inbox.priority'], ['everything', 'inbox.everything'], ['done', 'common.done']].map(([id, key]) =>
      h('button', { type: 'button', class: 'segbtn' + (me.tab === id ? ' on' : ''), 'data-tab': id, 'aria-pressed': String(me.tab === id), onclick: () => { if (me.tab !== id) { me.tab = id; leave(); load(); } } },
        id === 'done' ? icon('sax', 16) : null, h('span', { i18n: key }), id === 'priority' ? badge(h('span', { class: 'msgbdg' }), me.number) : null)));
    if (at) tabs.querySelector(`[data-tab=${at}]`).focus({ preventScroll: true });
  }
  function drawChips() {
    chips.hidden = !me.types.length;
    chips.replaceChildren(...(me.types.length ? [h('div', { class: 'msgpicks' }, TYPES.filter(x => me.types.includes(x)).map(x => { const name = t('inbox.t_' + x);
      return h('button', { type: 'button', class: 'fchip msgpick', 'aria-label': t('inbox.take_off', { name }), onclick: () => pick(x, false) }, h('span', { text: name }), icon('x', 12)); }),
      h('button', { type: 'button', class: 'link', i18n: 'common.clear', onclick: clear })),
      h('span', { class: 'hint msgtotal', role: 'status', text: loading || problem ? '' : t('inbox.n', { count: total }) })] : []));
  }
  function rowEl(m) {
    const k = kindOf(m), to = k.to && k.to(m), v = { open: openHere, join }, inv = k.invite ? inviteOf(m) : true, a = !m.gone && inv && !m.settled && k.action ? k.action(m, k, v) : null, place = k.place && k.place(m);
    const words = [h('span', { text: line(m) }), m.read ? null : h('span', { class: 'sr', text: ' · ' + t('inbox.not_read') })];
    return h('li', { class: 'msg' + (m.read ? '' : ' new') + (opened === m ? ' open' : ''), 'data-id': String(m.id), 'data-kind': m.kind, 'aria-current': opened === m ? 'true' : null, hidden: !!m.moving }, faceOf(m),
      h('div', { class: 'msgbody' },
        h('p', { class: 'msglabel' }, h('b', { text: label(m) }), place ? ' · ' + place : null, ' · ', age(m.created_at), me.tab === 'done' && k.invite && inv && !m.settled ? ' · ' + t('inbox.not_answered') : null),
        to ? h('a', { class: 'msgline', href: to, onclick: () => seen(m) }, words) : h('button', { type: 'button', class: 'msgline', onclick: () => openHere(m) }, words),
        m.said && m !== opened ? h('p', { class: 'warn', role: 'alert', text: m.said }) : null,
        h('div', { class: 'msgbtns' },
          a ? a.href ? h('a', { class: 'btn small ghost msgact', href: a.href, text: a.text || t(a.key), onclick: () => seen(m) }) : h('button', { type: 'button', class: 'btn small ghost msgact', i18n: a.key, disabled: !!a.saves && me.busy.has(inv.id), onclick: () => a.run() }) : null,
          doneBtn(m, 'msgdone'))));
  }
  const doneBtn = (m, cls, size) => h('button', { type: 'button', class: (size || 'btn small ghost withicon ') + cls, onclick: () => move(m) }, icon('sax', 16), h('span', { i18n: me.tab === 'done' ? 'inbox.put_back' : 'common.done' }));

  // ----- pressing -----
  function seen(m) {
    if (m.read) return;
    const went = markRead(me, m);
    m.read = true; draw();
    went.then(ok => { if (!ok) { m.read = false; draw(); } });
  }
  function openHere(m, there) {   // there: its address is already in the bar
    if (leaving) { leaving.then = m; return; }   // the step back to the list comes first
    filter(false);
    if (!there) {
      placeY = window.scrollY;
      if (idAt(location.hash)) nav.address(LIST + '/' + m.id);
      else if (!wide()) history.pushState({ list: true }, '', LIST + '/' + m.id);
    }
    if (opened && opened !== m && opened.leaves) drop(opened);
    lost = false; m.said = null; opened = m; me.open = m.id;
    drawPane(); draw(); seen(m);
    pane.querySelector('h2').focus({ preventScroll: true });
    if (!wide()) window.scrollTo(0, 0);
  }
  function drawPane() {
    const held = pane.contains(document.activeElement), m = opened, k = kindOf(m), place = k.place && k !== KINDS.team_invite && k.place(m);   // the business is the heading
    paneSays = inviteSays(m);
    const v = { me, invite: inviteOf, tell, redraw: x => { if (same(x) === opened) drawPane(); draw(); },
      answered: (x, id, done) => { x = same(x); me.answered.add(id); x.settled = true; x.leaves = done && me.tab !== 'done'; countInbox(true); if (x.leaves && x !== opened) drop(x); if (on()) draw(); else if (redraw) redraw(); },
      end: (x, el) => { if (!on() || same(x) !== opened) return; const b = pane.querySelector('.msgin'); b.querySelectorAll('.btns .btn:not(.msgdone),.warn').forEach(y => y.remove()); b.querySelector('.btns').before(el); } };
    const inside = k.open(m, v), btns = inside.find(x => x && x.classList && x.classList.contains('btns')) || h('div', { class: 'btns' });
    btns.append(doneBtn(m, 'msgdone onwide', 'btn ghost withicon '));
    const back = backLink('#/notes', t('inbox.heading'));
    back.addEventListener('click', e => { if (e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); shut(true); leave(); });
    pane.replaceChildren(h('div', { class: 'msgback' }, back, doneBtn(m, 'msgdone')),
      h('div', { class: 'msgin' }, h('p', { class: 'msglabel' }, h('b', { text: label(m) }), place ? ' · ' + place : null, ' · ', age(m.created_at)),
        k === PLAIN ? h('h2', { tabindex: '-1', text: line(m) }) : null, ...inside.filter(x => x !== btns), m.said ? h('p', { class: 'warn', role: 'alert', text: m.said }) : null,
        paneSays === 'failed' ? trouble(againInvites, 'inbox.invites_failed') : paneSays === 'reading' ? h('p', { class: 'hint', i18n: 'common.loading' }) : null, btns));
    pane.hidden = false; root.classList.add('opened');
    if (held) pane.querySelector('h2').focus({ preventScroll: true });
  }
  // An answer can come after the list was read again, or another message opened: the message as it is here now
  const same = m => rows.find(x => x.id === m.id) || m;
  function drop(m) {
    if (!rows.includes(m)) return;
    rows = rows.filter(x => x !== m); total--; if (types[m.type]) types[m.type]--;
  }
  // An answer that didn't save: said in the message if it's open, on its row if not, and wherever they are if neither's there
  function tell(m, words) {
    m = same(m);
    if (!on() || !rows.includes(m)) { ctx.flash(words, 'bad', 8000); if (redraw) redraw(); return; }
    m.said = words; if (m === opened) drawPane();
    draw();
  }
  // The address goes back to the list's: a step back when the list is behind it, in place when the message was opened from a link
  function leave() {
    if (leaving || !idAt(location.hash) || !on()) return;
    if (history.state && history.state.list) { leaving = {}; history.back(); } else nav.address(LIST);
  }
  // Closed, the list takes the whole width again. An invite that was answered while it was open leaves with it
  function shut(focus) {
    const m = opened;
    opened = null; me.open = null; pane.hidden = true; root.classList.remove('opened');
    if (!m) return;
    if (!wide() && placeY != null) window.scrollTo(0, placeY);
    if (m.leaves) drop(m);
    if (focus) { draw(); (m.el && m.el.isConnected && m.el.querySelector('.msgline') || head.querySelector('h1')).focus({ preventScroll: true }); if (m.el && m.el.isConnected) m.el.scrollIntoView({ block: 'nearest' }); }
  }
  async function move(m) {
    if (m.moving) return;
    const to = me.tab !== 'done', at = turn, here = shown(), after = here[here.indexOf(m) + 1] || here[here.indexOf(m) - 1];
    const saved = markDone(me, m, to), count = by => { total += by; if (types[m.type] != null) types[m.type] += by; };
    m.moving = true; m.said = null; m.leaves = false; count(-1);
    if (opened === m) { shut(); leave(); }
    draw();
    (after && after.el ? after.el.querySelector('.msgline') : head.querySelector('h1')).focus({ preventScroll: true });
    const ok = await saved;
    m.moving = false;
    if (ok) { root.dispatchEvent(new Event('saved')); if (at === turn) { rows = rows.filter(x => x !== m); draw(); } return; }   // 'saved': the Done button's sound
    if (!me.still()) return;
    const words = t(to ? 'inbox.done_failed' : 'inbox.back_failed');
    if (at !== turn || !on()) return ctx.flash(words, 'bad', 8000);
    m.said = words; count(1); draw();
  }
  // Joining from the row is the same call as on the boards page. No answer: read, then say how it stands
  async function join(m) {
    const inv = inviteOf(m);
    if (!inv || me.busy.has(inv.id)) return;
    me.busy.add(inv.id); m.said = null; draw();
    const r = await read(s => sb.rpc('board_invite_answer', { p_invite: inv.id, p_accept: true }).abortSignal(s), { tries: 1 }, me.still);
    let to = r.state === 'answered' ? r.data : null, gone = r.state === 'answered' && !r.data;
    if (r.state === 'failed') { const now = await boardInvites(me); if (now && !now.has(inv.id)) { if (now.on.has(inv.board_id)) to = inv.board_id; else gone = true; } }
    me.busy.delete(inv.id);
    if (!me.still()) return;
    if (to || gone) me.answered.add(inv.id);
    if (to) { track('board_join', 'invite'); countInbox(true); if (nav.live()) nav.go('#/boards/' + to); else if (redraw) redraw(); return; }
    tell(m, t(gone ? 'inbox.invite_gone' : 'settings.not_saved'));
  }

  // ----- the filter -----
  function pick(type, yes) { me.types = TYPES.filter(x => x === type ? yes : me.types.includes(x)); leave(); load(); }
  function clear() { me.types = []; leave(); load(); }
  function filter(open) {
    if (!open) { if (sheet.open) sheet.close(); return drawFilter(false); }
    if (opened) { shut(); leave(); }
    draw();
    const box = wide() ? panel : sheet;
    const finish = () => { root.dispatchEvent(new Event('saved')); filter(false); funnel.focus({ preventScroll: true }); };
    box.replaceChildren(h('div', { class: 'msgftop' }, h('h2', { i18n: 'inbox.filter' }), h('button', { type: 'button', class: 'iconbtn sq', 'aria-label': t('common.close'), onclick: () => { filter(false); funnel.focus({ preventScroll: true }); } }, icon('x'))),
      h('fieldset', {}, h('legend', { i18n: 'inbox.type' }), TYPES.map(x => h('label', { class: 'msgcheck' }, h('input', { type: 'checkbox', 'data-type': x, onchange: e => pick(x, e.target.checked) }), h('span', { i18n: 'inbox.t_' + x }), h('span', { class: 'hint', 'data-n': x })))),
      h('div', { class: 'msgfend' }, h('button', { type: 'button', class: 'link', i18n: 'common.clear', onclick: clear }), h('button', { type: 'button', class: 'btn', i18n: 'common.done', onclick: finish })));
    if (box === panel) panel.hidden = false; else sheet.showModal();
    funnel.setAttribute('aria-expanded', 'true'); drawFilter();
    box.querySelector('.iconbtn').focus({ preventScroll: true });
  }
  function drawFilter(open) {
    if (open === false) { panel.hidden = true; funnel.setAttribute('aria-expanded', 'false'); return; }
    [panel, sheet].forEach(b => {
      b.querySelectorAll('input[data-type]').forEach(x => { x.checked = me.types.includes(x.dataset.type); });
      b.querySelectorAll('[data-n]').forEach(x => { x.textContent = loading || problem ? '' : String(types[x.dataset.n] || 0); });
    });
  }

  // Until the first read is in, the page says it's loading, or stays as it was if it's being read again
  await load(id);
  if (!nav.page(root)) return;
  redraw = () => { if (opened && !opened.settled) drawPane(); draw(); };
  onScreen = id => {   // the address changed while the inbox is what's on the screen: true when that's drawn here
    if (!on() || !root.isConnected) return false;
    const was = leaving; leaving = null;
    if (!id && was) { if (was.then) openHere(was.then); return true; }
    if (problem || loading) return false;
    if (!id) { if (opened) shut(true); return true; }
    const m = rows.find(x => String(x.id) === id);
    if (!m || kindOf(m).to) return false;
    if (opened !== m) { placeY = window.scrollY; openHere(m, true); }
    return true;
  };
  const m = !want && was != null && rows.find(x => x.id === was);
  if (m && !kindOf(m).to) openHere(m, true); else { draw(); arrive(); }
}
