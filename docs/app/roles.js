// What you do (new-look 103 part 4b): the roles page at #/profile/roles, and everything the app knows of the member's own
// roles. The list is industry_roles, in three languages. A role is { role, name, names }: `role` is its id on the list, or null
// for words the member typed; `name` the words that are kept (a listed role's English name); `names` its name in each language.
// Every call that changes a role answers with all of them (my_roles()), so the screens are drawn from that answer.
//
// The member sees a role from the list in their own language, and a typed one as they typed it (say() and own()). Where someone
// else's role shows, the words that are kept show, as they always have.
import { h, icon, backLink, appDialog } from './lib.js?v=20270103003608';
import { t, locale, sentenceGap } from './i18n.js?v=20270103003608';
import { read, sendTurn, sameMember } from './db.js?v=20270103003608';
import { track } from './activity.js?v=20270103003608';
import { partFailed } from './person.js?v=20270103003608';

// ctx, from app.js: here(); member() the signed-in member's id, or null; sb(); main() { id, words } as their profile has it;
// got(state, business) puts an answer in the app's own copies (business: the one whose role was just set); flash(); failed(error)
// what a save that failed does besides its words; logo(business) its picture; names(list) as one line
let ctx = null;
export function initRoles(c) { ctx = c; }

// ---------- the list ----------
let list = null, asking = null;
const roleList = () => list || [];
// Read once while the app is open. Answers as db.js's read() does
export function loadRoles() {
  if (list) return Promise.resolve({ state: 'answered', data: list });
  return asking = asking || read(s => ctx.sb().from('industry_roles').select('id,name_en,name_ja,name_es').order('name_en').abortSignal(s)).then(r => {
    asking = null;
    if (r.state === 'answered') { list = (r.data || []).map(i => ({ role: i.id, name: i.name_en, names: { en: i.name_en, ja: i.name_ja, 'es-419': i.name_es } })); redraw(); }
    return r;
  });
}
const flat = v => String(v || '').normalize('NFKC').toLowerCase().trim().replace(/\s+/g, ' ');
const loose = v => flat(v).normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const namesOf = i => Object.values(i.names);
// the role on the list these words are, in any of the languages, or null
export const listed = words => (flat(words) && roleList().find(i => namesOf(i).some(n => flat(n) === flat(words)))) || null;
// what fits the words typed: that very name first, then as the list is ordered for this language
export function fitting(typed) {
  const q = loose(typed), order = i => (namesOf(i).some(n => flat(n) === flat(typed)) ? 0 : 1);
  return roleList().filter(i => namesOf(i).some(n => loose(n).includes(q))).sort((a, b) => order(a) - order(b) || say(a).localeCompare(say(b), locale()));
}

// ---------- a role in words ----------
export const say = r => (r && r.names && r.names[locale()]) || (r ? r.name : '');
// One of the member's own roles from the columns that keep it. open: the place can't keep a pick (a work email with no page, or
// one still waiting for its link), so the English name of a listed role is taken as that role. The list is read when it's
// needed, and what's on screen is drawn again then.
export function own(id, words, open) {
  if (!words || locale() === 'en' || !(id || open)) return words || '';
  if (!list) { loadRoles(); return words; }
  const i = list.find(x => (id ? x.role === id : x.name === words));
  return i ? say(i) : words;
}
// their main role, and the role beside a person's name: the member's own in their language, anyone else's as it's kept
export const mainRole = () => { const m = ctx.main(); return own(m.id, m.words); };
export const roleOf = p => { const id = p.profile_id || p.id; return id && id === ctx.member() ? mainRole() : p.roles; };
// a listed role in the middle of a line starts small, unless its first word is all capitals ("DSP pitcher"): a person's page
export const midLine = r => { const w = say(r); return r.names && /^\p{Lu}\p{Ll}/u.test(w) ? w[0].toLowerCase() + w.slice(1) : w; };

// Anything on screen that shows one of the member's roles: drawn again when a role changes or the list arrives
export function roleSpot(tag, attrs, draw) {
  const el = h(tag, attrs); el.classList.add('rolespot');
  el.draw = () => el.replaceChildren(...[draw()].flat().filter(x => x != null && x !== ''));
  el.draw(); return el;
}
const redraw = () => document.querySelectorAll('.rolespot').forEach(el => el.draw());

// ---------- the member's roles ----------
let mine = { who: null, state: null }, writes = 0;
export const roles = () => (mine.who && mine.who === ctx.member() ? mine.state : null);
export const roleAt = business => ((roles() || { businesses: [] }).businesses.find(b => b.id === business)) || null;
// How many role saves have ended: a read of anything with a role in it that started before one of them may be older than it
export const roleSaves = () => writes;
function keep(who, state, business) { mine = { who, state }; ctx.got(state, business); redraw(); }
// Read again each time a screen that shows them opens. Answers as read() does
export async function readRoles() {
  const who = ctx.member(), at = writes;
  if (!who) return { state: 'failed', error: null };
  const r = await read(s => ctx.sb().rpc('my_roles').abortSignal(s), null, sameMember());
  if (r.state !== 'answered' || ctx.member() !== who) return r.state === 'answered' ? { state: 'failed', error: null } : r;
  if (writes !== at) return roles() ? r : readRoles();   // a save since then has the newer answer
  if (!r.data) return { state: 'failed', error: new Error('my_roles: no answer') };
  keep(who, r.data);
  return r;
}
// One save at a time, in the order pressed. pick: { id } or { words }. Every one of these calls leaves the same when it's sent
// twice, so it's tried again. Nothing is sent, and no answer is used, once the member who pressed has gone.
// Answers null once it's saved, or the error.
let line = Promise.resolve();
export const GONE = 'another member is signed in';
export function saveRole(fn, args, still = sameMember()) {
  const who = ctx.member();
  const run = async () => {
    if (!who || !still() || ctx.member() !== who) return new Error(GONE);
    const r = await sendTurn(s => ctx.sb().rpc(fn, args).abortSignal(s), still);
    writes++;
    if (!still() || ctx.member() !== who) return new Error(GONE);
    if (r.state !== 'answered' || !r.data) return r.error || new Error(fn + ': no answer');
    keep(who, r.data, args.p_business);
    return null;
  };
  return line = line.then(run, run);
}
export const picked = pick => (pick.id ? { p_role: pick.id } : { p_words: pick.words });
export const saveRoleAt = (business, pick, still) => saveRole('role_business_set', { p_business: business, ...picked(pick) }, still);
// A role kept in English words because its place couldn't keep a pick is a pick again once it has a page
export async function pickAgain(w, still) {
  if (!w || !w.business_id || w.role_id || !w.title || (await loadRoles()).state !== 'answered') return;
  const i = list.find(x => x.name === w.title);
  if (i) { const error = await saveRoleAt(w.business_id, { id: i.role }, still); if (error) console.error(error); }
}

// ---------- the box to pick one ----------
// The most letters a role someone types can have. A longer one kept from before stays as it is, and wraps
export const ROLE_MAX = 60;
// The words typed find roles on the list, in any of the three languages; last comes what was typed, unless it is one of them.
// save(pick) answers null, or the error. taken: the roles they have, for one more. back: the id of the button to go back to
const FIRST = 6, MOST = 8;
let boxes = 0;
function pickRole({ title, taken = [], save, back }) {
  const n = ++boxes, name = 'role-' + n, has = i => taken.some(r => (r.role ? r.role === i.role : flat(r.name) === flat(i.name)));
  const box = h('input', { type: 'text', maxlength: ROLE_MAX, autocomplete: 'off', placeholder: t('myroles.find'), 'aria-label': title, 'aria-controls': name });
  const opts = h('div', { class: 'roleopts', id: name, role: 'radiogroup', 'aria-label': title });
  const count = h('p', { class: 'hint', role: 'status' });
  let pick = null, ok = null;
  const choose = p => { pick = p; if (ok) { ok.setAttribute('aria-disabled', String(!p)); } };
  const option = (words, p, sub) => h('label', { class: 'roleopt' }, h('input', { type: 'radio', name, onchange: () => choose(p) }),
    h('span', {}, h('span', { text: words }), sub ? h('span', { class: 'hint', text: sub }) : null));
  const draw = () => {
    choose(null);
    const typed = box.value.trim().replace(/\s+/g, ' '), fit = typed ? fitting(typed) : fitting('');
    const show = fit.filter(i => !has(i)).slice(0, typed ? MOST : FIRST);
    const twice = typed && (taken.some(r => [r.name, say(r)].some(w => flat(w) === flat(typed))) || (listed(typed) && has(listed(typed))));
    opts.replaceChildren(...show.map(i => option(say(i), { id: i.role })), ...(typed && !twice && !listed(typed) ? [option(t('work.use_name', { name: typed }), { words: typed }, t('myroles.not_listed'))] : []));
    count.textContent = twice ? t('myroles.have_it') : typed ? '' : t('myroles.count', { count: roleList().length });
    count.hidden = !count.textContent;
  };
  box.addEventListener('input', draw); draw();
  return appDialog({ title, cls: 'setdlg persondlg holddlg rolepick', ok: t('common.save'), okLast: true, returnTo: () => document.getElementById(back),
    body: [h('div', { class: 'rolefind' }, icon('search', 16), box), opts, count],
    opened: o => { ok = o.ok; choose(pick); },
    submit: async () => {
      if (!pick) return false;
      const error = await save(pick);
      if (!error) return true;
      ctx.failed(error); return 'settings.not_saved';
    } });
}

// ---------- the page ----------
export async function profileRolesView() {
  const nav = ctx.here(), { page } = nav, who = ctx.member(), still = sameMember();
  const back = () => backLink('#/profile', t('nav.profile'));
  page(back(), h('section', { class: 'card pinned readpage' }, h('h1', { i18n: 'profile.roles' }), h('p', { class: 'hint', role: 'status', i18n: 'common.loading' })));
  const [got, all] = await Promise.all([readRoles(), loadRoles()]);
  if (!nav.live() || ctx.member() !== who) return;
  if (got.state !== 'answered' || all.state !== 'answered') return page(back(), h('section', { class: 'card pinned readpage' }, h('h1', { i18n: 'profile.roles' }), partFailed(() => nav.run(profileRolesView), true)));

  let note = null, wrong = null;   // note: the role that has just become the main one. wrong: the row whose save failed
  const button = (id, key, go, more) => h('button', { type: 'button', class: 'btn small ghost', id, i18n: key, onclick: go, ...more });
  const section = (key, ...kids) => [h('div', { class: 'sechead' }, h('h2', { i18n: key })), ...kids];
  const row = (key, what, ...ends) => [h('div', { class: 'rolerow' }, what, h('span', { class: 'ends' }, ends)),
    wrong === key ? h('p', { class: 'notsaved', role: 'alert', i18n: 'settings.not_saved' }) : null];
  const focus = id => { const el = document.getElementById(id); if (el) el.focus(); };
  const saved = () => ctx.flash(t('common.saved'));
  // a press that saves at once. It stands as it was, and says so in its row, when it doesn't save
  const at = async (key, press, send, done) => {
    if (press.getAttribute('aria-busy') === 'true') return;
    press.setAttribute('aria-busy', 'true'); note = wrong = null;
    const error = await send();
    if (!still()) return;
    press.removeAttribute('aria-busy');
    if (!error) return done();
    ctx.failed(error);
    if (!nav.live()) return ctx.flash(t('settings.not_saved'), 'bad');
    wrong = key; body.draw(); readRoles();   // it may have gone through all the same: then the row is as it was asked to be
  };
  const pick = (id, title, save, taken) => () => { note = wrong = null; pickRole({ title, back: id, taken, save }).then(yes => { if (yes && still()) { track('role_pick'); saved(); } }); };

  const body = h('div', { class: 'rolespot' });
  body.draw = () => {
    const s = roles(), held = body.contains(document.activeElement) && document.activeElement.id;
    if (!s) return;
    const business = b => row(b.id, h('span', { class: 'rolebiz' }, ctx.logo(b), h('span', {}, h('b', { id: 'role-biz-' + b.id, text: b.name }), h('span', { class: 'hint', text: b.at ? say(b.at) : t('myroles.none') }))),
      button('role-at-' + b.id, b.at ? 'settings.change' : 'common.add', pick('role-at-' + b.id, t('myroles.ask_at', { business: b.name }), p => saveRoleAt(b.id, p, still)),
        { 'aria-labelledby': `role-at-${b.id} role-biz-${b.id}` }));
    const team = s.businesses.filter(b => b.on_team), rest = s.businesses.filter(b => !b.on_team), hint = key => h('p', { class: 'hint', i18n: key });
    body.replaceChildren(...[
      note ? h('p', { class: 'rolenote', id: 'role-note', role: 'status', tabindex: '-1', text: t('myroles.main_now', { role: say(note) }) }) : null,
      ...section('myroles.main', ...row('main', h('b', { id: 'role-main-is', text: s.main ? say(s.main) : t('myroles.none') }),
        button('role-main', s.main ? 'settings.change' : 'common.add', pick('role-main', t('myroles.ask_main'), p => saveRole('role_main_set', picked(p), still)), { 'aria-labelledby': 'role-main role-main-is' })), hint('myroles.main_hint')),
      ...(s.main || s.others.length ? section('myroles.others',
        ...s.others.flatMap(r => row(r.id, h('b', { id: 'role-is-' + r.id, text: say(r) }),
          button('role-up-' + r.id, 'myroles.make_main', e => at(r.id, e.currentTarget, () => saveRole('role_other_to_main', { p_id: r.id }, still), () => { track('role_make_main'); if (nav.live()) { note = r; body.draw(); focus('role-note'); } }), { 'aria-labelledby': `role-up-${r.id} role-is-${r.id}` }),
          h('button', { type: 'button', class: 'iconbtn sq', id: 'role-off-' + r.id, 'aria-label': t('boards.tag_remove', { name: say(r) }),
            onclick: e => at(r.id, e.currentTarget, () => saveRole('role_other_remove', { p_id: r.id }, still), () => { track('role_remove'); saved(); if (nav.live()) focus('role-more'); }) }, icon('x', 14)))),
        h('p', { class: 'roleadd' }, button('role-more', 'myroles.add', pick('role-more', t('myroles.ask_more'), p => saveRole('role_other_add', picked(p), still), [s.main, ...s.others].filter(Boolean)))), hint('myroles.others_hint')) : []),
      ...(s.businesses.length ? section('myroles.at', ...team.flatMap(business), team.length ? hint('myroles.at_hint') : null, ...rest.flatMap(business), rest.length ? hint('myroles.at_card_hint') : null) : [])
    ].filter(Boolean));
    if (held) focus(held);
  };
  body.draw();
  page(back(), h('section', { class: 'card pinned readpage rolepage' }, h('h1', { i18n: 'profile.roles' }), h('p', { i18n: 'myroles.lead' }), body));
}

// ---------- on the profile ----------
// The other roles, under the main one, as they're written, with the way to change them. With none the line is left out; when
// they couldn't be read it says so.
export function otherRolesLine() {
  let failed = false, busy = false;
  const link = () => h('a', { href: '#/profile/roles', id: 'roles-change', i18n: 'myroles.change' });
  const el = roleSpot('div', { class: 'hint mypage-others' }, () => {
    const s = roles();
    if (!s && failed) return [t('myroles.others_failed') + sentenceGap(), h('button', { type: 'button', class: 'link', i18n: 'common.try_again', onclick: load })];
    return s && s.others.length ? [t('myroles.also', { roles: ctx.names(s.others.map(say)) }) + ' · ', link()] : [];
  });
  async function load() {
    if (busy) return;
    busy = true; failed = false; el.draw();
    const r = await readRoles();
    busy = false; failed = r.state !== 'answered';
    if (el.isConnected) el.draw();
  }
  load();
  return el;
}
