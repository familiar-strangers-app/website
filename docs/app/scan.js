// A scan asks (new-look 120): the card a card link or a scanned code opens, in every state, and the few parts the app's
// other screens share with it (the pale box, the badge on a picture, what to say when a request couldn't be sent).
// Two pages draw a card with scanCard(): card.js (signed out, under the public header) and app.js (signed in, inside
// the app's frame, at #/scan/<handle>/<code>/<face or ->/<share tag or ->). Both people say yes: a press asks, and
// nobody is asked by opening a card.
import { sb, h, CHANNELS, channelLink, fullName, downloadVcard, safeUrl, icon, ICONS, appDialog, land, noSuchFn } from './lib.js?v=20270101160852';
import { t, locale } from './i18n.js?v=20270101160852';
import { avatar } from './media.js?v=20270101160852';
import { read, sendSame, sameMember } from './db.js?v=20270101160852';
import { dayMonth } from './pubhead.js?v=20270101160852';

ICONS.asked = 'M9 7H7a5 5 0 0 0 0 10h2M15 7h2a5 5 0 0 1 0 10h-2';
const UUID = /^[0-9a-f-]{36}$/i;
// Which card a link is for. The code alone finds it; `tag` says which share the link came from and is never needed.
export const cardAt = (handle, token, face, tag) => ({ handle: handle || '', token: token || '', face: UUID.test(face || '') ? face : null,
  tag: /^[a-z0-9]{8,16}$/.test(tag || '') ? tag : null, ok: !!handle && UUID.test(token || '') });
export const cardHash = p => '#/scan/' + [encodeURIComponent(p.handle), p.token, p.face || '-', p.tag || '-'].join('/');
// The app and the card page send a card to each other by who's signed in. When the app can't take it (signed out, its first
// reads can't load, or it isn't running at all: cardguard.js) the address says stay=1, and the card page draws the card
// itself, for as long as that address is open. So the two never go in circles, whatever this browser remembers.
export const cardPage = p => 'card.html?' + new URLSearchParams(Object.entries({ h: p.handle, k: p.token, f: p.face, t: p.tag, stay: '1' }).filter(([, v]) => v));

// "3 February", as a date you can ask again from is said
export function longDay(iso) {
  const f = new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'long' }), d = new Date(iso);
  if (locale() !== 'en') return f.format(d);
  const p = Object.fromEntries(f.formatToParts(d).map(x => [x.type, x.value]));
  return p.day + ' ' + p.month;
}
const callName = p => p.first_name || fullName(p) || p.handle || '';

// ---------- the shared parts ----------
// The box a state is said in: pale, or 'white' or 'grey'. big: its first line is a heading.
export function sayBox(title, body, { cls, big, live, kids } = {}) {
  return h('div', { class: 'saybox' + (cls ? ' ' + cls : ''), role: live ? 'status' : null, tabindex: live ? '-1' : null },
    big ? h('h2', { text: title }) : h('strong', { text: title }), body ? h('p', { text: body }) : null, kids);
}
export const sentSay = (name, o) => sayBox(t('scan.sent'), t('scan.sent_body', { name }), { live: true, ...o });
// A person's picture with where you stand on its corner: 'asked' or 'link' (connected)
export const badge = (kind, size) => h('span', { class: 'badge ' + kind, 'aria-hidden': 'true' }, icon(kind, size));
export const badged = (pic, kind) => h('span', { class: 'badged' }, pic, kind ? badge(kind, 13) : null);
export const detail = (label, value) => h('div', { class: 'detail' }, h('span', { class: 'label', text: label }), h('div', {}, value));

// A request that couldn't be sent: you took the last one back and can't ask again until a day, or it's the day's limit.
// { state: 'wait', until } is connect_request's and ask_by_card's answer; limit is said for FS429.
export const REQUEST_LIMIT = 20;
export const limitSay = name => t('scan.limit', { limit: REQUEST_LIMIT, name });
const tellOnly = (title, words) => appDialog({ title, body: h('p', { class: 'typed reqlimit', text: words }), ok: t('common.close'), cancel: false, cls: 'reqlimitdlg' });
const waitTitle = (name, until) => t('scan.wait', { name, date: longDay(until) });
// The wait where Connect was, when there's room for it (Scancard_phonewait). data.unblocked: the same press unblocked them.
export const waitBox = (name, data, cls) => [data.unblocked ? h('p', { class: 'cardsay', text: t('block.is_unblocked', { name }) }) : null,
  sayBox(waitTitle(name, data.until), waitBody(name, data), { cls: 'white' + (cls ? ' ' + cls : ''), live: true })];
// In a list or on an event there isn't: the same in a pop-up
export const waitDialog = (name, data) => appDialog({ title: waitTitle(name, data.until), body: h('p', { text: waitBody(name, data) }), ok: t('common.done'), cancel: false, cls: 'setdlg persondlg cancelask waitdlg' });
export const limitDialog = name => tellOnly(t('dir.limit_title'), limitSay(name));

// ---------- blocks (new-look 58 part 2) ----------
// Blocking or unblocking someone a second time changes nothing, so a try that ran out of time is made again.
const blockMember = id => sendSame(s => sb.rpc('member_block', { p_member: id }).abortSignal(s));
const unblockMember = id => sendSame(s => sb.rpc('member_unblock', { p_member: id }).abortSignal(s));
// A database that doesn't have it yet (the moment between deploys) has no blocks
export const myBlocks = async () => {
  const r = await read(s => sb.rpc('my_blocks').abortSignal(s));
  return r.state === 'refused' && noSuchFn(r.error) ? { state: 'answered', data: [] } : r;
};
// Blocks someone (on), or unblocks them. A try with no answer may have gone through, so then whom you block now says which
// it was. { state: 'done' | 'not' | 'unsure' (that couldn't be read either), refused: the database's no, when it was one }
export async function setBlocked(id, on) {
  const mine = sameMember(), r = await (on ? blockMember(id) : unblockMember(id));
  if (r.state === 'answered') return { state: 'done' };
  console.error(r.error);
  if (r.state === 'refused') return { state: 'not', refused: r.error };
  if (!mine()) return { state: 'unsure' };
  const now = await myBlocks();
  if (now.state !== 'answered' || !Array.isArray(now.data)) return { state: 'unsure' };
  return { state: now.data.some(b => b.id === id) === on ? 'done' : 'not' };
}
// What "Unblock and connect" says when the unblock isn't done
const notUnblocked = r => r.state === 'unsure' ? 'block.unsure' : r.refused ? 'common.error' : 'block.failed';
// They can't be asked. Said only once Connect has been pressed, and the same whatever the reason
export const unavailableBox = (name, cls) => sayBox(t('block.unavailable', { name }), null, { cls: 'white' + (cls ? ' ' + cls : ''), live: true });
// Why you can't ask again yet: you cancelled your last request, or blocking them did
export const waitBody = (name, data) => t(waitedByBlock(data) ? 'block.wait_body' : 'scan.wait_body', { name });
const waitedByBlock = data => !!data && data.because === 'block';
// connect_request, tried again when there's no answer: asking twice makes one request. When there's still none, how the
// two stand says whether it landed. Answers what connect_request does; { state: 'failed' } when nothing was sent, and
// { state: 'unsure' } when that couldn't be read either; { state: 'refused', error } for the database's no.
async function askMember(id, source, message) {
  const mine = sameMember(), r = await sendSame(s => sb.rpc('connect_request', { p_member: id, p_message: message || null, p_source: source }).abortSignal(s));
  if (r.state === 'answered') return r.data || {};
  console.error(r.error);
  if (r.state === 'refused') return { state: 'refused', error: r.error };
  if (!mine()) return { state: 'unsure' };
  const now = await Promise.all(['requester', 'addressee'].map(side => read(s => sb.from('connections').select('requester,status').eq(side, id).abortSignal(s))));
  if (now.some(x => x.state !== 'answered')) return { state: 'unsure' };
  const c = now.flatMap(x => x.data || [])[0];   // only your own come back, so it's the one between you two
  return { state: !c ? 'failed' : c.status === 'accepted' ? 'connected' : c.requester === id ? 'failed' : 'request_sent' };
}
// Connect was pressed for someone you've blocked: what their card says, and its one press. source, and message
// if there was one: connect_request's, so what goes is the request that Connect would have sent.
// Once they're unblocked the pop-up says so, and what became of the request; if that didn't go, its button is Connect.
// It can be left at any time: a request that hasn't gone by then doesn't go, and one that has is waited for.
// Answers 'sent', 'connected' or 'unavailable'; null when nothing was sent. o:
//   box                there's room on the page for the wait: answers it, with `unblocked`, and the page says it (waitBox)
//   say(words, bad)    a passing message, for what became of an unblock that was left on its way
//   look()             draws the page as it now is: they may be unblocked, and nothing else was answered
export async function unblockDialog(id, name, source, message, { box, say, look } = {}) {
  let got = null, ui = null, free = false, unsure = false, finished = false, left = false, busy = false, running = null;
  const mine = sameMember();   // once the member who opened this has gone, nothing more is sent or said
  const said = h('div', {}, h('p', { text: t('block.card_body', { name }) }));
  // what's true now: a heading, a line or two, and Connect to try again or Done
  const now = (title, words, again, wait) => {
    if (left) return null;
    ui.ok.closest('dialog').classList.toggle('waitdlg', !!wait);
    const form = ui.ok.closest('form'), cancel = ui.ok.parentNode.querySelector('.ghost');
    form.querySelector('h2').textContent = title;
    said.replaceChildren(h('div', { role: 'alert' }, words.map(x => h('p', { text: x }))));
    ui.ok.textContent = t(again ? 'scan.connect' : 'common.done', { name });
    if (cancel) cancel.hidden = !again;
    finished = !again;
    return null;
  };
  const run = async () => {
    if (finished) return true;
    if (!free) {
      const r = await setBlocked(id, false);
      if (!mine()) return null;
      unsure = r.state === 'unsure';
      if (r.state !== 'done') return notUnblocked(r);
      free = true;
      now(t('block.unblocked'), [t('block.unblocked_body', { name })], true);
    }
    if (left) return null;
    const a = await askMember(id, source, message), title = t('block.unblocked');
    if (!mine()) return null;
    if (a.state === 'connected' || a.state === 'request_sent') { got = a.state === 'connected' ? a.state : 'sent'; return true; }
    if (a.state === 'unavailable') { got = a.state; return now(title, [t('block.unavailable', { name })]); }
    if (a.state === 'wait' && box) { got = { ...a, unblocked: true }; return true; }
    if (a.state === 'wait') return now(waitTitle(name, a.until), [t('block.is_unblocked', { name }), waitBody(name, a)], false, true);
    if (a.state === 'refused' && a.error.code === 'FS429') return now(title, [limitSay(name)]);
    return now(title, [t({ failed: 'scan.failed', unsure: 'scan.unsure' }[a.state] || 'common.error', { name })], true);
  };
  await appDialog({ title: t('block.you_blocked', { name }), ok: t('block.unblock_connect'), cls: 'setdlg persondlg cancelask', okLast: true, leave: true,
    body: said, opened: x => { ui = x; }, submit: () => { busy = true; return running = run().finally(() => { busy = false; }); } });
  left = true;
  const midway = busy;
  await running;
  if (!mine()) return null;
  if (midway && say && free) say(t('block.is_unblocked', { name }));
  if (midway && say && unsure) say(t('block.unsure_left'), true);
  if (!got && look && (free || unsure)) look();
  return got;
}

// How two people's connection or request started, for one that came from a card; null for any other
export function startedBy({ source, you_asked, card, name, on }) {
  if (source !== 'scan' || !on) return null;
  const business = card && card.kind === 'work' && card.business;
  return t(`scan.${you_asked ? 'you' : 'they'}_${business ? 'work' : 'code'}`, { name, business, date: dayMonth(on) });
}

// ---------- a card on hold (new-look 58 part 4) ----------
// Every card of someone whose account is on hold, and their page for a member who has nothing to do with them. It never
// says whose it is, or why. Only the database's own answer shows it: a failed connection never does. home: where its button goes
// (label: its words, inside the app)
export const cardOnHold = (home, label = t('cardhold.go')) => h('section', { class: 'card scancard holdcard' }, h('h1', { i18n: 'cardhold.title' }), h('p', { i18n: 'cardhold.body' }),
  h('div', { class: 'btns' }, h('a', { class: 'btn ghost', href: home, text: label })));
// For someone whose own account is on hold, at the top of a page they may look at: what they can't do, and the way to why.
// Drawn from the database's own answer about them (on_hold), and never anything a signed-out visitor or another member sees
export const youOnHold = key => h('div', { class: 'saybox youonhold', role: 'status' }, h('strong', { i18n: key }), h('p', {}, h('a', { href: './#/profile', i18n: 'hold.about' })));
const heldCard = r => r.state === 'refused' && !!r.error && r.error.code === 'FS002';

// ---------- the calls ----------
// open_card is the card itself, and counts the open. Through db.js, so a slow or dropped connection is tried again and
// never looks like a dead link: only an answer with no card says the card doesn't work. db: asStranger(), from card.js.
export const openCard = (p, db = sb) => read(s => db.rpc('open_card', { p_handle: p.handle, p_token: p.token, p_face: p.face, p_tag: p.tag }).abortSignal(s));
const standing = p => read(s => sb.rpc('card_state', { p_handle: p.handle, p_token: p.token, p_face: p.face, p_tag: p.tag }).abortSignal(s));
// Asking twice makes one ask, so a try that ran out of time is made again. 40001: two answers crossed; once more.
async function ask(p) {
  const once = () => sendSame(s => sb.rpc('ask_by_card', { p_handle: p.handle, p_token: p.token, p_face: p.face, p_tag: p.tag }).abortSignal(s));
  const r = await once();
  return r.state === 'refused' && r.error.code === '40001' ? once() : r;
}

// The scan this tab last asked with. The database says "in person" to that same address for as long as its code is good,
// so the card opened again in this tab, with that request out, is Sent; a new scan is another tab or another code. A tab
// that can't keep it (private mode) shows the button, and the press works the same.
const ASKED = 'fs_asked_scan', scanOf = p => p.token + ' ' + p.tag;
const askedHere = p => { try { return sessionStorage.getItem(ASKED) === scanOf(p); } catch (e) { return false; } };
const keepAsked = p => { if (p.tag) try { sessionStorage.setItem(ASKED, scanOf(p)); } catch (e) {} };

// ---------- the card ----------
const link = (href, text) => h('a', { href, target: '_blank', rel: 'noopener', text });
const mail = a => h('a', { href: 'mailto:' + a, text: a });
// The business's name, when there's no page to open: a work card's as typed, or a personal card's company. They look the
// same: under what they do, with their city below it on a phone and beside it on a computer (new-look 103 part 5).
// One with a page is in details, below
const plainBiz = card => card.face && card.face.name ? '' : (card.company || '').trim();
const head = (card, kind) => h('div', { class: 'cardhead' }, badged(avatar(card, 'lg'), kind), h('div', {},
  h('h1', { class: 'name', text: fullName(card) }),
  card.aka ? h('p', { class: 'hint aka', text: t('profile.aka_line', { name: card.aka }) }) : null,
  h('p', { class: 'handle', text: '@' + card.handle }),
  plainBiz(card) ? [card.roles ? h('p', { class: 'cardrole', text: card.roles }) : null,
    h('p', { class: 'cardbiz' }, h('b', { text: plainBiz(card) }), card.city ? [h('b', { class: 'dot', text: ' · ' }), h('span', { class: 'cardcity', text: card.city })] : null)]
    : h('p', { class: 'hint', text: [card.roles, card.city].filter(Boolean).join(' · ') })));
// What's on the card, exactly as open_card gives it
function details(card, inApp) {
  const f = card.face, biz = x => (inApp ? '#/b/' : 'business.html?h=') + encodeURIComponent(x);
  const works = f && f.name ? [f.handle ? h('a', { href: biz(f.handle), text: f.name }) : f.name, f.description ? h('p', { class: 'hint', text: f.description }) : null] : null;
  return [works ? detail(t('scan.works_with'), works) : null,
    card.email ? detail(t('signin.email'), mail(card.email)) : null,
    card.work_email ? detail(f && f.name ? t('scan.work_email', { name: f.name }) : t('profile.work_email'), mail(card.work_email)) : null,
    CHANNELS.filter(k => card.channels && card.channels[k]).map(k => { const v = card.channels[k], to = channelLink(k, v); return detail(t('channel.' + k), to ? link(to, v) : v); }),
    safeUrl(card.linkedin) ? detail(t('profile.linkedin'), link(safeUrl(card.linkedin), 'LinkedIn')) : null,
    card.via ? h('p', { class: 'via', text: t('public.introduced_by', { name: fullName(card.via) }) }) : null];
}

// Draws the card and where the person looking stands with it. o:
//   p            cardAt(…)
//   who          'held' (their own account is on hold: they only look), 'out' (signed out), 'new' (signed in, no profile yet), 'member', or 'office' (the office account, or a hidden one: no Connect)
//   got          open_card's answer when it's already been read (card.js);   again()  Try again, after a load that failed
//   draw(node)   puts the page on screen; live() is false once the person has moved on
//   signIn(), joinHref(card), keep()   signed out (keep: before leaving to join);   addName()   no profile yet
//   shown(card)  the card is on screen;   gone()  the link has no card any more;   held()  the card is on hold: the link works again after
//   asked()      a press asked, or connected;   limited()  the day's limit was reached;   note(person), introduce(person)   what Scandone's two buttons open under it (without them, they open the person's page)
export async function scanCard(o) {
  const { p, draw, live, who } = o, inApp = !!o.inApp, app = inApp ? '#/' : './#/';
  const line = (key, retry) => draw(h('section', { class: 'card pinned centred scancard' }, h('p', { class: 'typed', role: retry ? 'alert' : null, i18n: key }),
    retry ? h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn', i18n: 'common.try_again', onclick: o.again })) : null));
  if (!p.ok) return line('public.not_found');
  const [at, got] = await Promise.all([who === 'member' ? standing(p) : null, o.got || openCard(p)]);
  if (!live()) return;
  const onHold = () => { if (o.held) o.held(); return draw(inApp ? cardOnHold('#/contacts', t('nav.back_to', { name: t('contacts.heading') })) : cardOnHold('./')); };
  if (heldCard(got)) return onHold();
  if (got.state !== 'answered') return line('public.load_failed', true);
  const card = got.data;
  if (!card) { if (o.gone) o.gone(); return line('public.not_found'); }
  const name = callName(card);
  // The card was there when it opened and a press found none: a dead link, or one on hold since. Only open_card says which,
  // and only its own answer of no card is a dead link
  const noCard = async () => {
    const r = await openCard(p);
    if (!live()) return;
    if (heldCard(r)) return onHold();
    if (r.state === 'answered' && !r.data) return line('public.not_found');
    line('public.load_failed', true); land(document.querySelector('.scancard .btn'));
  };

  const save = () => h('button', { type: 'button', class: 'btn ghost block', i18n: 'public.save_phone', onclick: () => downloadVcard(card) });
  const act = (key, to, main) => h(typeof to === 'string' ? 'a' : 'button', { class: 'btn block' + (main ? '' : ' ghost'), text: t(key, { name }),
    ...(typeof to === 'string' ? { href: to } : { type: 'button', onclick: to }) });
  const hint = text => h('p', { class: 'hint after', text });
  const put = (...kids) => { draw(h('section', { class: 'card pinned centred scancard' }, ...kids)); if (o.shown) o.shown(card); };
  const face = kind => [head(card, kind), h('hr', { class: 'cardrule' }), details(card, inApp)];
  const personHref = x => app + 'm/' + encodeURIComponent((x && (x.handle || x.id)) || card.handle);
  // after a press, the words that answer it take the focus, so they're read out and next in line for the keyboard
  const focus = () => land(document.querySelector('.scancard [role=status]'));

  const connect = failure => {
    const btn = h('button', { type: 'button', class: 'btn block connect', onclick: press }, icon('sax', 18), h('span', { text: t('scan.connect', { name }) }));
    const said = h('div', {}, failure || null);
    async function press() {
      btn.disabled = true; btn.setAttribute('aria-busy', 'true'); said.replaceChildren();
      const r = await ask(p);
      if (live()) await answered(r, words => { btn.disabled = false; btn.removeAttribute('aria-busy'); said.replaceChildren(words); land(btn, btn); });
    }
    return [btn, save(), said, hint(t('scan.hint', { name }))];
  };
  // Scanned on their phone with a request of yours still out: ask again. sent is when that request went, and the words are
  // the same whether they never answered or pressed Not now (card_state answers the two alike).
  const again = sent => {
    const said = h('div', {}), btn = h('button', { type: 'button', class: 'btn block', text: t('scan.again', { name }), onclick: async () => {
      if (btn.hasAttribute('aria-busy')) return;
      btn.setAttribute('aria-busy', 'true'); said.replaceChildren();
      const r = await ask(p);
      if (live()) await answered(r, words => { btn.removeAttribute('aria-busy'); said.replaceChildren(words); land(btn, btn); }, null, sent);
    } });
    return [sayBox(t('scan.again_title', { name }), t('scan.again_body', { name, date: dayMonth(sent) }), { big: true, live: true }), btn, save(), said];
  };
  // What a press that asked says. failed(words): nothing was sent, or that isn't known. was: said above it all, when
  // the same press unblocked them first. before: when the request already out was sent, on a press that asks again
  async function answered(r, failed, was, before) {
      const now = r.state === 'answered' ? r.data || {} : null;
      if (now && (now.state === 'sent' || now.state === 'connected_now') && o.asked) o.asked();
      if (now && now.state === 'connected_now') return done();
      if (now && now.state === 'already_connected' && asked) return done();
      if (now && now.state === 'limit' && o.limited) o.limited();
      if (now && now.state === 'limit') return failed(h('p', { class: 'cardsay', role: 'alert', text: limitSay(name) }));
      if (now && now.state === 'sent') return show({ state: was ? 'asked_again' : 'asked' }, true);
      if (now && now.state === 'no_card') return noCard();
      if (now && now.state === 'unavailable') return show(now, true, was);
      if (now && now.state === 'blocked') return show(now, true);
      if (now && now.state === 'wait') return show(now, true, was);
      if (now && now.state === 'own_card') return show(now, true);
      // connected already (since when is read), or no answer (it may still have landed): how it stands now
      const s = await standing(p), stood = s.state === 'answered' && s.data && s.data.state !== 'none' ? s.data : null;
      if (!live()) return;
      const same = before && stood && stood.state === 'asked' && stood.sent_at === before;   // only the earlier request is there
      if (stood && !same) return asked && stood.state === 'connected' ? done(s) : show(was && stood.state === 'asked' ? { state: 'asked_again' } : stood, true, was);
      if (now && now.state === 'already_connected') return show({ state: 'connected' }, true);
      // any answer, a refusal too, means nothing was sent, and it wasn't the connection. With no answer, "didn't send" is
      // said only once the database has said there's no request; with no word from it at all, that isn't known
      const words = r.state !== 'failed' ? t('common.error') : t((before ? 'scan.again_' : 'scan.') + (s.state === 'answered' ? 'failed' : 'unsure'), { name });
      failed(was ? h('div', { class: 'saybox white', role: 'alert' }, h('strong', { text: words })) : h('p', { class: 'cardsay red', role: 'alert', text: words }));
  }
  // Someone you've blocked, and only you see it: unblock, then the same request Connect sends. If only the first went
  // through, the card is Connect again and says so. member: whom, from card_state; an answer to a press doesn't say, so
  // it's read when the button is pressed.
  const blocked = (pressed, member) => {
    const said = h('div', {});
    const btn = h('button', { type: 'button', class: 'btn block', i18n: 'block.unblock_connect', onclick: async () => {
      if (btn.hasAttribute('aria-busy')) return;
      btn.setAttribute('aria-busy', 'true'); said.replaceChildren();
      const failed = key => { btn.removeAttribute('aria-busy'); said.replaceChildren(h('p', { class: 'cardsay red', role: 'alert', i18n: key })); land(btn, btn); };
      if (!member) {
        const s = await standing(p);
        if (!live()) return;
        if (s.state !== 'answered') return failed(s.state === 'failed' ? 'block.failed' : 'common.error');
        member = s.data && s.data.member;
      }
      const r = member ? await setBlocked(member, false) : { state: 'done' };   // none: unblocked already, on another device
      if (!live()) return;
      if (r.state !== 'done') return failed(notUnblocked(r));
      if (o.unblocked) o.unblocked();
      const sent = await ask(p), was = h('p', { class: 'cardsay', text: t('block.is_unblocked', { name }) });
      if (live()) await answered(sent, words => { put(face(), was, h('div', { class: 'cardacts' }, connect(words))); land(document.querySelector('.scancard .connect')); }, was);
    } });
    return [sayBox(t('block.you_blocked', { name }), t('block.card_body', { name }), { live: pressed }), btn, save(), said];
  };
  // They'd asked already, or both asked: connected by this press
  const done = async s => {
    s = s || await standing(p);
    if (!live()) return;
    const c = (s.state === 'answered' && s.data && s.data.state === 'connected' && s.data) || {}, person = c.person || null;
    const met = startedBy({ source: c.source, you_asked: c.you_asked, card: c.card, name, on: c.asked_at || c.since });
    const email = (person && person.email) || card.email, work = c.work_email;
    // Each button's box is made once and kept, shown or hidden, so what's typed in one is there when you come back to it.
    // It's made afresh only once it has no form left (saved, sent or cancelled).
    const under = h('div', { class: 'cardunder' }), boxes = {};
    let latest = null;   // the last of the two pressed: a slower one is made and kept, and shown when it's pressed again
    const open = (key, run) => person && run ? h('button', { type: 'button', class: 'btn ghost', i18n: key, onclick: async e => {
      const b = e.currentTarget, box = boxes[key] = boxes[key] || h('div', { hidden: true });
      latest = key;
      if (b.hasAttribute('aria-busy')) return;
      if (!box.querySelector('form')) {
        b.setAttribute('aria-busy', 'true');
        const panel = await run(person); b.removeAttribute('aria-busy');
        if (!live() || !panel) return;
        box.replaceChildren(panel);
      }
      if (!box.isConnected) under.append(box);
      if (latest !== key) return;
      Object.values(boxes).forEach(x => { x.hidden = x !== box; });
      land(box.querySelector('form :is(textarea,select,[contenteditable],input)'), b);
    } }) : h('a', { class: 'btn ghost', href: personHref(person), i18n: key });
    put(h('p', { class: 'cardyes', role: 'status', tabindex: '-1' }, icon('sax', 18), h('span', { text: t('scan.done', { name }) })),
      head(card, 'link'),
      h('div', { class: 'cardrows' }, email ? detail(t('signin.email'), mail(email)) : null,
        work && work.email ? detail(work.business ? t('scan.work_email', { name: work.business }) : t('profile.work_email'), mail(work.email)) : null,
        met ? detail(t('scan.how_met'), met) : null),
      h('div', { class: 'half' }, open('notes.add', o.note), open('net.introduce', o.introduce)), save(), under);
    focus();
  };
  function show(s, pressed, was) {
    const st = s && s.state;
    if (pressed && (st === 'asked' || st === 'asked_again')) keepAsked(p);
    if (st === 'no_card') return noCard();
    if (st === 'own_card') put(face(), sayBox(t('scan.own'), t('scan.own_body'), { live: pressed }), act('scan.own_show', app + 'card', true), act('scan.own_choose', app + 'profile'));
    else if (st === 'connected') put(face(), sayBox(t('scan.connected'), s.since && t(s.event ? 'scan.since_at' : 'scan.since', { date: dayMonth(s.since), event: s.event && s.event.title }), { live: pressed }),
      act('scan.open_page', personHref(s.person), true), save());
    else if (st === 'asked' && s.in_person && s.sent_at && !pressed && !askedHere(p)) put(head(card, 'asked'), again(s.sent_at));
    else if (st === 'asked') put(head(card, 'asked'), sentSay(name, { big: true }), save());
    else if (st === 'asked_again') put(face(), sayBox(t('scan.sent'), t('block.sent_body', { name }), { live: true }), save());
    else if (st === 'blocked') put(face(), blocked(pressed, s.member));
    else if (st === 'unavailable') put(face(), was, unavailableBox(name), save());
    else if (st === 'wait') put(face(), was, waitBox(name, s), save());
    else put(face(), h('div', { class: 'cardacts' }, connect()));
    if (pressed) focus();
  }

  // on hold themselves: the card, to look at
  if (card.on_hold) return draw(h('div', { class: 'heldlook' }, youOnHold('youhold.card'), h('section', { class: 'card pinned centred scancard' }, face())));
  const asked = !!(at && at.data && at.data.asked_you);
  if (who === 'out') return put(face(), h('div', { class: 'cardacts' }, act('scan.sign_in', o.signIn, true), h('a', { class: 'btn block ghost', href: o.joinHref(card), i18n: 'scan.join', onclick: o.keep }), save()), hint(t('scan.come_back', { name })));
  if (who === 'new' || (at && at.state === 'answered' && !at.data)) return put(face(), sayBox(t('scan.name_title', { name }), t('scan.name_body', { name }),
    { kids: h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn', i18n: 'scan.name_button', onclick: o.addName })) }), save());
  if (who === 'office') return put(face(), h('div', { class: 'cardacts' }, save()));
  // couldn't read where they stand: the card is there all the same, with Connect, and the press sorts it out
  show(at.data);
}
