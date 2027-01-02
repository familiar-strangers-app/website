// The parts of a person's page (new-look 105 part 2): the lines under their name, About and Notes, and the sections in
// them. memberView() in app.js reads who they are and where you stand with them, and puts the parts together.
//
// Each part reads for itself. One that fails never looks like "none": one box says so, with Try again, under its heading
// however many under it failed, or under the tabs when nothing could be read. A part with nothing to show isn't there, and
// neither is the heading over parts with nothing to show.
import { h, icon, ICONS, fullName, isFormer, channelLink, CHANNELS, noSuchFn, safeUrl, land, field } from './lib.js?v=20270102182902';
import { t, locale } from './i18n.js?v=20270102182902';
import { read, sendSame, sameMember } from './db.js?v=20270102182902';
import { track } from './activity.js?v=20270102182902';
import { avatar } from './media.js?v=20270102182902';
import { dayMonth, withNode } from './pubhead.js?v=20270102182902';
import { badged, detail, startedBy } from './scan.js?v=20270102182902';
import { roleOf, midLine } from './roles.js?v=20270102182902';

// ctx, from app.js: sb(); me() the signed-in member's id; flash(); pop(…) a pop-up about a person, dialogError(error) what it says
// when its save fails; birthday(day, month) in words; titleOf(event); card(id) one of the member's own work emails, as { name };
// addToList(rows), listHref(list); memberHref(person)
let ctx = null;
export function initPerson(c) { ctx = c; }
Object.assign(ICONS, { hash: 'M9 4L7 20M17 4l-2 16M4 9h16M3 15h16' });

// ---------- reading ----------
// A function or column the database doesn't have (the page went out before its migration) is nothing to show, not a failure.
const lacks = e => noSuchFn(e) || !!e && ['42P01', '42703', 'PGRST204', 'PGRST205'].includes(e.code);
const get = async ask => {
  const r = await read(ask, null, sameMember());
  return r.state === 'refused' && lacks(r.error) ? { state: 'answered', data: null, error: null } : r;
};
const answered = data => ({ state: 'answered', data });
// ask(sb): one read. Its table or function is named where it's asked, so tools/smoke.py can try it on the real database
const from = ask => get(s => ask(ctx.sb()).abortSignal(s));
// Several reads as one: { name: answer } once all have answered, or the first that didn't
async function all(asks) {
  const names = Object.keys(asks), got = await Promise.all(names.map(n => asks[n]));
  return got.find(r => r.state !== 'answered') || answered(Object.fromEntries(names.map((n, i) => [n, got[i].data])));
}
// A read more than one part waits for: sent once, and again only after it failed
function shared(ask) {
  let asked = null;
  const get = () => asked = asked || ask().then(r => { if (r.state !== 'answered') asked = null; return r; });
  get.again = () => { asked = null; };   // the next one that needs it reads it again
  return get;
}
// Names of people in lines of history: { id: person }. One who isn't there any more is { former: true }
async function peopleById(ids) {
  ids = [...new Set(ids)];
  if (!ids.length) return answered({});
  const out = {}, left = () => ids.filter(id => !out[id]);
  const asks = [() => from(sb => sb.from('profiles').select('id,handle,first_name,last_name').in('id', ids)), () => from(sb => sb.rpc('member_names', { p_ids: left() })), () => from(sb => sb.rpc('former_members', { p_ids: left() }))];
  for (const [i, ask] of asks.entries()) {
    if (!left().length) break;
    const r = await ask();
    if (r.state !== 'answered') return r;
    for (const x of r.data || []) { const id = x.id || x.former_members || x; out[id] = i < 2 ? x : { id, former: true, first_name: '', last_name: '' }; }
  }
  return answered(out);
}

// ---------- a part, and a section of them ----------
const kids = (...nodes) => [...h('div', {}, ...nodes).childNodes];
// What a failed read says, with Try again: again(button)
export const partFailed = (again, alert) => h('div', { class: 'searchbox partfailed', role: alert ? 'alert' : null }, h('strong', { i18n: 'search.failed' }), h('p', { i18n: 'search.failed_body' }),
  h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: e => { const b = e.currentTarget; if (b.hasAttribute('aria-busy')) return; b.setAttribute('aria-busy', 'true'); again(b); } }));
const list = nodes => nodes.flatMap((n, i) => i ? [locale() === 'ja' ? '、' : ', ', n] : [n]);
// ask() answers as db.js's read(); draw(data) gives what to show, or nothing. first(): shown until it has answered, and
// after a failure. el.load() reads it again; el.ready is its first answer. el.failed: it couldn't be read, which the box of
// the place it's in says (oneBox)
function part(ask, draw, { first } = {}) {
  const el = h('div', { class: 'ppart' }), mine = sameMember();
  let turn = 0;
  const put = (...nodes) => { el.replaceChildren(...kids(...nodes)); el.dispatchEvent(new Event('drawn', { bubbles: true })); };
  el.load = async () => {
    const at = ++turn, r = await ask();
    if (at !== turn || !mine()) return;
    el.failed = r.state !== 'answered';
    if (el.failed) console.error(r.error);
    put(el.failed ? first && first() : draw(r.data));
  };
  if (first) put(first());
  el.ready = el.load();
  return el;
}
// Something that couldn't be read before the page was drawn: again() reads it, and draws the page again
export function failedPart(again) {
  const el = h('div', { class: 'ppart' });
  return Object.assign(el, { failed: true, load: again, ready: Promise.resolve() });
}
// One box for everything in one place that couldn't be read. failed(): those things, each with load(); put(box) puts the box
// there, or takes it away when it's given nothing. Its Try again reads them all, and the focus then goes to what came:
// to(those things), or to the new box. Answers look(), to be called when something there has answered.
export function oneBox(failed, put, to) {
  const mine = sameMember();
  let box = null, said = [], busy = false;
  const look = alert => {
    if (busy) return;
    const now = failed();
    if (!alert && now.length === said.length && now.every((x, i) => x === said[i]) && (!box || box.parentNode)) return;
    if (box) box.remove();
    said = now; box = now.length ? partFailed(again, alert) : null;
    put(box);
  };
  const again = async pressed => {
    const was = said; busy = true;
    await Promise.all(was.map(x => x.load()));
    busy = false;
    if (!mine()) return;
    look(true);
    const at = box ? box.querySelector('button') : to(was);
    if (at && !at.matches('a[href],button,summary')) at.setAttribute('tabindex', '-1');
    land(at, pressed);
  };
  return look;
}
// Where the focus goes once these have been read: the first link or button in them, or the first with anything in it, else
// the heading they're under, else the tab
const came = (parts, heading) => { const there = parts.filter(x => x.getClientRects().length && x.childNodes.length); return there.map(x => x.querySelector('a[href],button')).find(Boolean) || there[0] || (heading && heading.getClientRects().length ? heading : null) || document.querySelector('.persontabs [aria-selected=true]'); };
// A heading over parts and plain nodes. quiet: nothing says it's still loading (a section most people's pages don't have)
export function section(title, inside, { quiet } = {}) {
  inside = inside.filter(Boolean);
  const parts = inside.filter(n => n.ready), wait = parts.length && !quiet ? h('p', { class: 'hint', i18n: 'common.loading' }) : null;
  const head = h('div', { class: 'sechead' }, h('h2', { text: title })), el = h('section', { class: 'psec' }, head, inside, wait);
  const fails = oneBox(() => [...el.querySelectorAll('.ppart')].filter(x => x.failed), box => { if (box) head.after(box); }, were => came(were, head.firstChild));
  const look = () => { fails(); el.hidden = ![...el.children].some((n, i) => i && (!n.ready || n.childNodes.length)); };
  el.addEventListener('drawn', look);
  el.ready = Promise.all(parts.map(p => p.ready)).then(() => { if (wait) wait.remove(); look(); });
  look();
  return el;
}
// The box under the tabs: when nothing on About could be read, in place of every heading; and for the lines under their
// name, which have no heading of their own. under: those lines, or nothing
export function aboutBoxes(panel, under) {
  const parts = () => [...panel.querySelectorAll('.ppart')], none = () => { const all = parts(); return all.length > 0 && all.every(x => x.failed); };
  const fails = oneBox(() => [...(under && under.failed ? [under] : []), ...(none() ? parts() : [])], box => { panel.classList.toggle('noneread', none()); if (box) panel.prepend(box); }, were => came(were));
  const look = () => fails();
  panel.addEventListener('drawn', look); if (under) under.addEventListener('drawn', look);
  look();
  return panel;
}

// ---------- About and Notes ----------
// Both stay in the page, one hidden, so nothing typed in either goes when you change. on: the one that's open
export function twoTabs(about, notes, on) {
  const el = h('div', { class: 'persontabs' }), panels = { about, notes }, count = h('span', { class: 'num' });
  const btns = Object.fromEntries([['about', 'person.about'], ['notes', 'notes.heading']].map(([k, key]) => [k, h('button', { type: 'button', role: 'tab', id: 'tab-' + k, 'aria-controls': 'panel-' + k, class: 'segbtn',
    onclick: () => el.open(k), onkeydown: e => { if (['ArrowLeft', 'ArrowRight'].includes(e.key)) { e.preventDefault(); const to = k === 'about' ? 'notes' : 'about'; el.open(to); btns[to].focus(); } } }, h('span', { i18n: key }))]));
  btns.notes.append(count);
  for (const [k, p] of Object.entries(panels)) { p.id = 'panel-' + k; p.setAttribute('role', 'tabpanel'); p.setAttribute('aria-labelledby', 'tab-' + k); }
  el.open = k => { el.dataset.tab = k; for (const x of Object.keys(panels)) { panels[x].hidden = x !== k; btns[x].classList.toggle('on', x === k); btns[x].setAttribute('aria-selected', String(x === k)); btns[x].tabIndex = x === k ? 0 : -1; } };
  // the number of notes is on the notes block itself (contactnotes.js), so it's right for one that was put back too
  el.count = () => { const n = Number((notes.querySelector('.convs') || { dataset: {} }).dataset.count); count.textContent = n ? ' ' + n : ''; };
  notes.addEventListener('counted', el.count);
  el.append(h('div', { class: 'seg', role: 'tablist' }, Object.values(btns)), about, notes);
  el.open(on === 'notes' ? 'notes' : 'about');
  return el;
}
// Opens the tab something is in, if it's hidden there; answers the same thing
export function reveal(node) {
  const panel = node && node.closest('[role=tabpanel][hidden]');
  if (panel) panel.closest('.persontabs').open(panel.id.replace('panel-', ''));
  return node;
}

// ---------- the Ext ID ----------
const EXT_MAX = 100;
// As it's saved: a tab or a line break pasted with it goes, and so do spaces around it
export const extTyped = v => v.replace(/[\t\r\n]+/g, ' ').trim();
const ownNotes = id => from(sb => sb.from('contact_notes').select('*').eq('owner', ctx.me()).eq('contact', id));
export const extRow = id => id ? detail(t('person.ext'), [id, h('p', { class: 'hint extwhat', i18n: 'person.ext_what' })]) : null;
// The menu's row, for the first one and for a change. It reads what's there as it opens, and sends only a change.
export const extItem = (id, changed) => ({ label: t('person.ext_change'), hint: t('person.ext_hint'), icon: 'hash', onclick: () => changeExt(id, changed) });
async function changeExt(id, changed) {
  const mine = sameMember(), said = h('div', {}), input = h('input', { maxlength: EXT_MAX, autocomplete: 'off', disabled: true });
  let was = null;   // what's saved now, once it has been read
  const load = async () => {
    said.replaceChildren(h('p', { class: 'hint', i18n: 'common.loading' }));
    const r = await ownNotes(id);
    if (!mine() || !said.isConnected) return;
    if (r.state !== 'answered') return said.replaceChildren(partFailed(load, true));
    said.replaceChildren();
    input.value = was = ((r.data || [])[0] || {}).ext_id || ''; input.disabled = false; input.focus();
  };
  let sent = false;
  const yes = await ctx.pop({ cls: 'extdlg', title: t('person.ext_change'), ok: t('common.save'), opened: load,
    body: [field('person.ext', input), h('p', { class: 'hint', i18n: 'person.ext_what' }), said],
    submit: async () => {
      if (was === null) return null;
      const now = extTyped(input.value);
      if (now === was) return true;
      const r = await sendSame(s => ctx.sb().from('contact_notes').upsert({ owner: ctx.me(), contact: id, ext_id: now || null }, { onConflict: 'owner,contact' }).abortSignal(s));
      if (!mine()) return false;
      if (r.state !== 'answered') return ctx.dialogError(r.error);
      return sent = true;
    } });
  if (yes && sent && mine()) { track('note_save'); ctx.flash(t('common.saved'), 'ok'); changed(); }
}

// ---------- the parts of one person's page ----------
// p: their profile, or only their name and picture (named). connected; name: what the lines call them; both: say "You're
// both on" before the boards (while a request is out, after a block, and beside a late yes). Each read is sent when a part first asks for it.
export function personParts(p, { connected, named, name, both }) {
  const me = ctx.me(), one = found => (found || [])[0] || {}, href = ctx.memberHref(p);
  const emails = shared(() => from(sb => sb.rpc('contact_emails')));
  const notes = shared(() => ownNotes(p.id));
  const intros = shared(async () => {
    const r = await from(sb => sb.from('introductions').select('*'));
    if (r.state !== 'answered') return r;
    const here = (r.data || []).filter(i => [i.introducer, i.person_a, i.person_b].includes(p.id));
    return all({ here: answered(here), who: await peopleById(here.flatMap(i => [i.introducer, i.person_a, i.person_b]).filter(id => id !== me)) });
  });
  // Where they work: { id, name, handle, title }, from their work emails and the teams they're on, one line a business
  const works = shared(async () => {
    if (named) return answered({ cards: [], places: [] });
    const r = await all({ cards: from(sb => sb.rpc('member_work', { p_profile: p.id })), teams: from(sb => sb.from('business_members').select('business_id,title').eq('profile_id', p.id)) });
    if (r.state !== 'answered') return r;
    const cards = r.data.cards || [], on = r.data.teams || [], has = id => cards.some(w => w.business_id === id);
    const more = on.filter(w => !has(w.business_id)).map(w => w.business_id);
    const b = more.length ? await from(sb => sb.from('businesses').select('id,name,handle').in('id', more)) : answered([]);
    if (b.state !== 'answered') return b;
    const places = [...cards.filter(w => w.name), ...(b.data || []).map(x => ({ ...x, business_id: x.id, title: (on.find(w => w.business_id === x.id) || {}).title }))];
    return answered({ cards, places: places.filter((w, i) => places.findIndex(x => (x.business_id || x.name) === (w.business_id || w.name)) === i) });
  });

  // Under their name: the main role and where, the other roles on one line, then anywhere else they work
  const place = w => w.handle ? h('a', { href: '#/b/' + encodeURIComponent(w.handle), text: w.name }) : w.name;
  const roleAt = (role, where) => role && where ? t('person.at', { role: '\n1', place: '\n2' }).split(/(\n[12])/).map(x => x === '\n1' ? role : x === '\n2' ? where : x && h('span', { class: 'hint', text: x })) : role || where;
  const same = (a, b) => !!a && !!b && a.trim().toLowerCase() === b.trim().toLowerCase();
  const lines = got => {
    const places = got ? got.works.places : [], role = roleOf(p), others = got && Array.isArray(got.others) ? got.others : [];
    const main = places.find(w => same(w.name, p.company)) || (!p.company && places.length === 1 && (!places[0].title || same(places[0].title, role)) ? places[0] : null);
    const at = main ? place(main) : p.company, words = others.map(midLine);
    return [role || at ? h('p', { class: 'prole' }, roleAt(role, at)) : null,
      words.length ? h('p', { class: 'hint palso', text: t('myroles.also', { roles: words.join(locale() === 'ja' ? '、' : ', ') }) }) : null,
      places.filter(w => w !== main).map(w => h('p', { class: 'prole' }, roleAt(w.title, place(w))))];
  };
  const under = named ? null : part(() => Promise.all([works(), from(sb => sb.rpc('other_roles_of', { p_other: p.id }))]).then(([w, o]) => all({ works: w, others: o })), lines, { first: () => lines(null) });

  // ---------- About ----------
  const birthday = () => section(t('dates.birthday'), [part(() => from(sb => sb.rpc('my_contact_dates')), d => {
    const x = (d || []).find(r => r.id === p.id);
    return x && x.birth_day && x.birth_month ? h('p', { class: 'pbirth', text: ctx.birthday(x.birth_day, x.birth_month) }) : null; })], { quiet: true });
  const theirs = r => { const m = (r.data || []).find(e => e.id === p.id); return m && { ...m, work_emails: [...(m.work_emails || []), ...(m.work_email && !(m.work_emails || []).some(w => same(w.email, m.work_email)) ? [{ email: m.work_email }] : [])] }; };
  const reach = () => section(t('person.reach', { name }), [part(emails, data => {
    const m = theirs({ data }), mail = v => h('a', { href: 'mailto:' + v, text: v });
    if (!m) return h('p', { text: t('away.details', { name }) });
    return [m.email ? detail(t('person.personal_email'), mail(m.email)) : null,
      m.work_emails.map(w => detail(w.business ? t('scan.work_email', { name: w.business }) : t('profile.work_email'), mail(w.email))),
      CHANNELS.filter(k => (m.channels || {})[k]).map(k => { const v = m.channels[k], to = channelLink(k, v); return detail(t('channel.' + k), to ? h('a', { href: to, target: '_blank', rel: 'noopener', text: v }) : v); })];
  })]);
  const ext = part(() => ownNotes(p.id), d => extRow(one(d).ext_id));
  const records = () => section(t('person.records'), [ext], { quiet: true });

  // How it started, when that was a scan: the card was the other person's if you asked, yours if they did. A work card is
  // named by its business. Only once their work has been read can one of theirs be named; the line is as true without it.
  const startedWords = async link => {
    const asked = link.requester === me, face = link.face_id && (link.face_owner === me) !== asked;
    const w = face && asked ? await works() : null, business = !face ? null : asked ? w.state === 'answered' && (w.data.cards.find(c => c.id === link.face_id) || {}).name : (ctx.card(link.face_id) || {}).name;
    return startedBy({ source: link.source, you_asked: asked, card: business ? { kind: 'work', business } : null, name, on: link.on });
  };
  // While your request is out, that request
  const sent = (conn, mine) => part(async () => answered(await startedWords({ ...conn, source: mine.source || conn.source, on: mine.sent_at })), words => words ? detail(t('ask.how_started'), words) : null);
  // Once you're connected: since when, and how the two of you first linked. The day of a scan is on the connection it became.
  const sinceWords = d => d ? t('ask.connected_since', { date: dayMonth(d) }) : t('member.connected');
  const since = conn => h('div', { class: 'detail psince linked', tabindex: '-1' }, h('span', { class: 'badge link', 'aria-hidden': 'true' }, icon('link', 16)),
    h('div', {}, h('strong', { text: sinceWords(conn.accepted_at || conn.created_at) }), started(conn)));
  const started = conn => part(async () => {
    const [a, b] = [me, p.id].sort(), r = await from(sb => sb.from('first_links').select('*').eq('member_a', a).eq('member_b', b));
    if (r.state !== 'answered') return r;
    const first = one(r.data);
    return answered(await startedWords(first.source && first.connection_id !== conn.id ? { ...first, on: first.created_at } : { ...conn, source: first.source || conn.source, on: conn.created_at }));
  }, words => words ? h('p', { text: words }) : null);
  // Which of your cards, or theirs, the connection was made with
  const face = conn => !conn.face_id ? null : part(async () => conn.face_owner === me ? answered(ctx.card(conn.face_id)) : works().then(r => r.state !== 'answered' ? r : answered(r.data.cards.find(w => w.id === conn.face_id))),
    w => w ? detail(t(conn.face_owner === me ? 'member.you_shared' : 'member.they_shared'), w.name || t('work.no_business')) : null);
  const person = x => x && !isFormer(x) ? h('a', { href: ctx.memberHref(x), text: fullName(x) }) : fullName(x || { former: true });
  const through = () => part(intros, ({ here, who }) => here.filter(i => i.introducer !== me && i.introducer !== p.id)
    .map(i => detail(t('person.met_through'), withNode('person.introduced_you', 'name', person(who[i.introducer]), { date: dayMonth(i.created_at) }))));
  // Introductions one of you made with the other in them
  let madeBy = null;
  const made = () => madeBy = part(intros, ({ here, who }) => {
    const x = here.filter(i => i.introducer === me || i.introducer === p.id).map(i => i.introducer === me
      ? t('net.you_introduced_to', { name: fullName(who[i.person_a === p.id ? i.person_b : i.person_a] || { former: true }) })
      : t('net.they_introduced_you', { name: fullName(who[[i.person_a, i.person_b].find(z => z !== me)] || { former: true }) }));
    return x.length ? detail(t('net.introductions'), list(x)) : null; });
  // How you met, in your own words: with Edit once you're connected
  const howMet = () => part(notes, d => {
    let words = one(d).how_met || '';
    if (!connected) return words ? detail(t('contacts.how_met'), words) : null;
    const el = h('div', { class: 'detail phow' }), label = () => h('span', { class: 'label', i18n: 'contacts.how_met' });
    const show = () => el.replaceChildren(label(), h('div', {}, words ? words + ' ' : [h('span', { class: 'hint', i18n: 'contacts.how_met_empty' }), ' '],
      h('button', { type: 'button', class: 'link', i18n: words ? 'common.edit' : 'contacts.how_met_add', onclick: edit })));
    const edit = () => {
      const input = h('input', { value: words, maxlength: 300, 'aria-label': t('contacts.how_met') }), mine = sameMember();
      const save = h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.save', onclick: async () => {
        if (save.hasAttribute('aria-busy')) return;
        const now = input.value.trim();
        if (now !== words) {
          save.setAttribute('aria-busy', 'true');
          const r = await sendSame(s => ctx.sb().from('contact_notes').upsert({ owner: me, contact: p.id, how_met: now || null }, { onConflict: 'owner,contact' }).abortSignal(s));
          save.removeAttribute('aria-busy');
          if (!mine()) return;
          if (r.state !== 'answered') return ctx.flash(t(ctx.dialogError(r.error)), 'bad');
          track('note_save'); ctx.flash(t('common.saved'), 'ok'); words = now;
        }
        show(); land(el.querySelector('button'));
      } });
      el.replaceChildren(label(), h('div', { class: 'inlineedit' }, input, save, h('button', { type: 'button', class: 'link', i18n: 'common.cancel', onclick: () => { show(); land(el.querySelector('button')); } })));
      input.focus();
    };
    show(); return el;
  });
  // Where you noted that you met
  const metAt = () => part(async () => {
    const r = await from(sb => sb.from('met_at').select('event_id,log_event_id').eq('member_id', p.id)), ids = k => (r.data || []).map(m => m[k]).filter(Boolean);
    if (r.state !== 'answered') return r;
    return all({ evs: ids('event_id').length ? from(sb => sb.from('events').select('id,title,translations').in('id', ids('event_id'))) : answered([]), logs: ids('log_event_id').length ? from(sb => sb.from('my_log_events').select('id,name').in('id', ids('log_event_id'))) : answered([]) });
  }, d => {
    const x = [...(d.evs || []).map(event), ...(d.logs || []).map(l => h('a', { href: '#/log/' + l.id, text: l.name }))];
    return x.length ? detail(t('contacts.met_at'), list(x)) : null; });
  const event = e => h('a', { href: '#/event/' + e.id, text: ctx.titleOf(e) });
  const together = () => part(() => from(sb => sb.rpc('events_together', { p_other: p.id })), d => (d || []).length ? detail(t('contacts.together'), list(d.map(event))) : null);
  // Coming up, and both going: theirs only where they've put their name on the guest list (rule 10)
  const bothGoing = () => part(async () => {
    const going = (who, more) => from(sb => more(sb.from('rsvps').select('event_id').eq('profile_id', who).eq('status', 'going')));
    const r = await all({ mine: going(me, q => q), theirs: going(p.id, q => q.eq('visibility', 'public')) });
    if (r.state !== 'answered') return r;
    const ids = (r.data.mine || []).map(x => x.event_id).filter(id => (r.data.theirs || []).some(x => x.event_id === id));
    return ids.length ? from(sb => sb.from('events').select('id,title,starts_at,translations').in('id', ids)) : answered([]);
  }, d => {
    const x = (d || []).filter(e => new Date(e.starts_at) > Date.now()).sort((a, b) => String(a.starts_at).localeCompare(String(b.starts_at)));
    return x.length ? detail(t('person.events'), withNode('person.both_going', 'event', h('span', {}, list(x.map(event))))) : null; });
  const boards = () => part(() => from(sb => sb.rpc('boards_together', { p_other: p.id })), d => {
    const x = list((d || []).map(b => h('a', { href: '#/boards/' + encodeURIComponent(b.slug || b.id), text: b.name })));
    return x.length ? detail(t('person.boards'), both ? withNode('person.on_boards', 'boards', h('span', {}, x)) : x) : null; });
  const bothKnow = () => part(() => from(sb => sb.rpc('common_connections', { p_other: p.id, p_lim: 5 })), d => {
    const who = (d && d.people) || [];
    if (!d || !d.count || !who.length) return null;
    return h('a', { class: 'detail common', href: href + '/common' }, h('span', {}, h('span', { class: 'label' }, icon('network', 16), h('span', { i18n: 'person.both_know' })),
      h('span', { class: 'row1' }, h('span', { class: 'faces' }, who.map(c => avatar(c, 'sm'))), h('span', { text: d.count === 1 ? fullName(who[0]) : String(d.count) }))), icon('next', 16));
  });
  const notYet = () => h('div', { class: 'detail psince' }, h('span', { class: 'badge asked', 'aria-hidden': 'true' }, icon('asked', 16)), h('div', { i18n: 'person.not_yet' }));

  // Your own lists they're on. A business's lists are its team's, so they aren't here.
  const lists = () => {
    let on = [];
    const el = part(async () => {
      const r = await from(sb => sb.from('list_members').select('list_id').eq('profile_id', p.id));
      if (r.state !== 'answered' || !(r.data || []).length) return r;
      return from(sb => sb.from('lists').select('id,name,business_id').in('id', r.data.map(x => x.list_id)));
    }, d => { on = d || []; return on.filter(g => g.name && !g.business_id).map(g => h('a', { class: 'chip', href: ctx.listHref(g), text: g.name })); });
    const add = h('button', { type: 'button', class: 'chip', onclick: async () => {
      const mine = sameMember();
      await ctx.addToList([{ id: p.id, name: fullName(p), kind: connected ? 'connected' : 'on_app', lists: on.map(g => ({ id: g.id, name: g.name })) }]);
      if (mine() && el.isConnected) el.load();
    } }, icon('plus', 13), h('span', { i18n: 'ct.add_to_list' }));
    const s = section(t('person.lists'), [el, add]); s.classList.add('plists');
    return s;
  };
  // What Save to phone puts in the file: everything their page shows. Answers null when that couldn't be read.
  const forPhone = async () => {
    const r = await emails(); if (r.state !== 'answered') return null;
    const m = theirs(r) || {};
    return { ...p, email: m.email, work_emails: m.work_emails, channels: m.channels };
  };
  const tags = () => get(s => ctx.sb().from('contact_tags').select('tag').eq('contact', p.id).abortSignal(s));
  return { under, works, birthday, reach, records, reread: ext.load, remade: () => { intros.again(); if (madeBy) madeBy.load(); }, sent, since, face, through, made, howMet, metAt, together, bothGoing, boards, bothKnow, notYet, lists, forPhone,
    tags: draw => part(tags, d => draw((d || []).map(x => x.tag))) };
}
// Your own records about someone whose page is only what you wrote
export const recordsOf = row => row && row.ext_id ? h('section', { class: 'psec' }, h('div', { class: 'sechead' }, h('h2', { i18n: 'person.records' })), extRow(row.ext_id)) : null;

// ---------- the head: picture, name, where they work, the menu and the buttons ----------
export function personHead(p, face, { kind, menu, buttons, under }) {
  return h('div', { class: 'phead' },
    h('div', { class: 'who' }, badged(face, kind), h('div', { class: 'pname' }, h('h1', { text: fullName(p) }),
      p.aka ? h('p', { class: 'aka', text: t('profile.aka_line', { name: p.aka }) }) : null, p.handle ? h('p', { class: 'handle', text: '@' + p.handle }) : null, under,
      p.city ? h('p', { class: 'hint pcity' }, icon('place', 14), h('span', { text: p.city })) : null,
      safeUrl(p.linkedin) ? h('p', { class: 'plinked' }, h('a', { href: safeUrl(p.linkedin), target: '_blank', rel: 'noopener', text: 'LinkedIn' })) : null)),
    menu ? h('div', { class: 'pmenu' }, menu) : null, buttons && buttons.some(Boolean) ? h('div', { class: 'btns actions' }, buttons) : null);
}
// Waits for the parts, but not long: a slow one says so in its place, and the rest is there to read
export const drawnSoon = (parts, ms) => Promise.race([Promise.all(parts.filter(Boolean).map(x => x.ready)), new Promise(done => setTimeout(done, ms))]);
