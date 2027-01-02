// Your notes about a person, and your tags for them (new-look 105 part 3). Private to you: nothing here is asked for, or
// shown, for anyone else. A note is a dated entry in `conversations`, and points at people, businesses and events through
// `conversation_links`; a link's `pinned_at` pins it for that one person.
//
//   notesBlock({ kind, id }, …)   the whole of the Notes tab: who sees them, Add a note, your tags, the notes. It's there at
//                                 once and stays the same element, so what's typed in it is never drawn over; .ready is its first read
//   tagsRow(id, tags, may)        your tags for a member; may: you're connected, so you can change them
//   typedIn(root)                 is a note or a tag being typed anywhere in root, and not saved?
//   dropIn(root)                  root is going: nothing more is saved from it
import { sb, h, icon, land, moreMenu, serverTime } from './lib.js?v=20270103003608';
import { t } from './i18n.js?v=20270103003608';
import { read, sendSame, sameMember } from './db.js?v=20270103003608';
import { track } from './activity.js?v=20270103003608';
import { dayMonth } from './pubhead.js?v=20270103003608';
import { renderNote, noteEditor, noteLinks, throwAway } from './notes.js?v=20270103003608';
import { oneBox } from './person.js?v=20270103003608';

// ctx, from app.js: me() the signed-in member's id; flash(); pop(…) a pop-up about a person, dialogError(error) what it says when its save fails
let ctx = null;
export function initNotes(c) { ctx = c; }

export const typedIn = root => [...root.querySelectorAll('.convs form')].some(f => f.typed && f.typed());
export const dropIn = root => root.querySelectorAll('.convs form').forEach(f => f.drop && f.drop());

// What a save that failed says, in place of the last one. kept: the button to press again, where something's been typed;
// without it, nothing was. An answer that refused it says its own words
const saveFailed = (r, kept) => {
  const words = ctx.dialogError(r.error), failed = r.state === 'failed';
  return h('div', { class: 'savefail', role: 'alert' }, failed && !kept ? t('settings.not_saved') : [h('strong', { i18n: 'notes.not_saved' }), h('p', { text: failed ? t('notes.kept', { button: t(kept) }) : t(words) })]);
};
const linkKey = l => l.kind + ':' + l.target;
const today = () => { const d = new Date(); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10); };
const dayWords = day => dayMonth(String(day).slice(0, 10) + 'T12:00:00');   // a date only, so no time zone can shift it

// ---------- reading ----------
const inOrder = (notes, pinned) => notes.slice().sort((a, b) => (b.id === pinned) - (a.id === pinned) || String(b.happened_on).localeCompare(String(a.happened_on)) || String(b.created_at).localeCompare(String(a.created_at)));
// { notes, pinned, places } of someone's notes: the pinned one first, then the newest; or the read that failed
async function readNotes(self, mine) {
  const ask = run => read(s => run().abortSignal(s), null, mine);
  const l = await ask(() => sb.from('conversation_links').select('conversation_id,pinned_at').eq('kind', self.kind).eq('target', self.id));
  if (l.state !== 'answered') return l;
  const ids = [...new Set((l.data || []).map(x => x.conversation_id))], pinned = ((l.data || []).find(x => x.pinned_at) || {}).conversation_id || null;
  const c = ids.length ? await ask(() => sb.from('conversations').select('*').in('id', ids)) : { state: 'answered', data: [] };
  if (c.state !== 'answered') return c;
  const notes = inOrder(c.data || [], pinned);
  // A note can say which event it's from
  const of = k => [...new Set(notes.map(n => n[k]).filter(Boolean))], evs = of('event_id'), logs = of('log_event_id');
  const [e, g] = await Promise.all([evs.length ? ask(() => sb.from('events').select('id,title').in('id', evs)) : { state: 'answered' }, logs.length ? ask(() => sb.from('my_log_events').select('id,name').in('id', logs)) : { state: 'answered' }]);
  const bad = [e, g].find(r => r.state !== 'answered'); if (bad) return bad;
  const places = Object.fromEntries([...(e.data || []).map(x => [x.id, { href: '#/event/' + x.id, text: x.title }]), ...(g.data || []).map(x => [x.id, { href: '#/log/' + x.id, text: x.name }])]);
  return { state: 'answered', notes, pinned, places };
}

// ---------- the notes ----------
// tags: your tags for them, or nothing. heading: "Notes" over it, where no tab says so.
// still: false once the box's own place has gone (a sheet that closed), and then its late answers say nothing
export function notesBlock(self, { tags, heading, still = () => true } = {}) {
  const mine = sameMember(), on = () => mine() && still();
  const forms = new Map();   // the notes being written: a note's id, or 'new', to its form
  let turn = 0, got = null;
  // which note is pinned, as far as is known: sure is false from when a pin is sent until its answer, or the next read
  const pins = { now: null, sure: true };
  const entries = new Map();   // the notes drawn: an id, to { as, el }. One that hasn't changed isn't drawn again, so the focus and an open menu stay
  const word = h('span', {});
  const add = h('button', { type: 'button', class: 'btn small ghost withicon addnote', onclick: () => {
    const f = forms.get('new');
    if (!f) write(); else if (f.typed()) f.edit(); else f.shut();
  } }, icon('plus', 13), word);
  const fresh = h('div', { class: 'newnote' }), list = h('div', { class: 'notelist' }, h('p', { class: 'hint', i18n: 'common.loading' }));
  const box = h('div', { class: 'convs' }, heading ? h('h2', { i18n: 'notes.heading' }) : null,
    h('div', { class: 'notehead' }, h('span', { class: 'onlyyou' }, icon('lock', 14), h('span', { i18n: 'notes.only_you' })), add), tags, fresh, list);
  const adding = () => { const now = forms.has('new'); add.classList.toggle('on', now); add.setAttribute('aria-pressed', String(now)); word.textContent = t(now ? 'notes.adding' : 'notes.add'); };
  adding();

  // Puts these in the list and moves nothing that's there already, so the note you're writing keeps the caret
  const put = nodes => {
    for (const n of [...list.childNodes]) if (!nodes.includes(n)) n.remove();
    let at = list.firstChild;
    for (const n of nodes) if (n === at) at = at.nextSibling; else list.insertBefore(n, at);
  };
  // What couldn't be read, the notes, your tags or both, is said in one box: over the notes, or by the tags when it's only them
  const tagged = () => [...box.children].find(x => x.matches('.ppart'));   // asked each time: a page drawn again can put its own here
  let failBox = null;
  const fails = oneBox(() => [got && got.state !== 'answered' ? box : null, tagged()].filter(x => x && (x === box || x.failed)), b => {
    const by = tagged(), over = got && got.state !== 'answered';
    if (by) by.querySelectorAll('.partfailed').forEach(x => x.remove());
    failBox = over ? b : null;
    if (b && !over) by.append(b);
    if (got) draw();
  }, were => were.includes(box) ? add : tagged() && tagged().querySelector('button') || add);
  box.addEventListener('drawn', () => fails());
  const draw = () => {
    const edited = [...forms].filter(([k]) => k !== 'new');
    if (got.state !== 'answered') return put([failBox, ...edited.map(([, f]) => f)].filter(Boolean));
    // one that has gone since (deleted on another device) while it's being written stays, on top
    put([...edited.filter(([k]) => !got.notes.some(n => n.id === k)).map(([, f]) => f), ...got.notes.map(n => forms.get(n.id) || entry(n)), ...(got.notes.length ? [] : [h('p', { class: 'hint nonotes', i18n: 'notes.none_yet' })])]);
  };
  const show = r => {
    got = r;
    if (r.state === 'answered') box.dataset.count = r.notes.length; else delete box.dataset.count;   // for the Notes tab
    fails(); draw();
    box.dispatchEvent(new Event('counted', { bubbles: true }));
  };
  box.load = async () => {
    const at = ++turn, r = await readNotes(self, mine);
    if (at !== turn || !mine()) return;
    if (r.state === 'answered') Object.assign(pins, { now: r.pinned, sure: true }); else console.error(r.error);
    show(r);
  };
  const said = r => { const words = ctx.dialogError(r.error); if (on()) ctx.flash(t(r.state === 'failed' ? 'settings.not_saved' : words), 'bad'); };

  const entry = c => {
    const pinned = c.id === got.pinned, place = got.places[c.event_id || c.log_event_id], as = JSON.stringify([c, pinned, place]);
    if ((entries.get(c.id) || {}).as === as) return entries.get(c.id).el;
    const el = h('article', { class: 'conv' + (pinned ? ' pinnednote' : ''), 'data-id': c.id }, h('div', { class: 'convhead' },
      h('p', {}, h('strong', { text: dayWords(c.happened_on) }), pinned ? h('span', { class: 'pinlabel' }, icon('pin', 13), h('span', { i18n: 'notes.pinned' })) : null, place ? h('a', place) : null),
      moreMenu([{ label: t('common.edit'), icon: 'pen', onclick: () => write(c) },
        { label: t(pinned ? 'notes.unpin' : 'notes.pin'), icon: 'pin', onclick: () => pin(c, !pinned) },
        { label: t('common.delete'), onclick: () => remove(c) }], t('notes.more'))),
      h('div', { class: 'note' }, renderNote(c.body)));
    entries.set(c.id, { as, el });
    return el;
  };
  const toMenu = id => land([...list.children].filter(x => x.dataset.id === id).map(x => x.querySelector('summary'))[0] || add);
  const sendPin = (id, up, send = sendSame) => send(s => sb.rpc('note_pin', { p_conversation: id, p_kind: self.kind, p_target: self.id, p_on: up }).abortSignal(s));
  const setPin = async (id, up, send) => {
    pins.sure = false; const r = await sendPin(id, up, send);
    if (r.state === 'answered') Object.assign(pins, { now: up ? id : pins.now === id ? null : pins.now, sure: true });
    return r;
  };
  let pinning = false;
  const pin = async (c, up) => {
    if (pinning) return;
    pinning = true; const r = await setPin(c.id, up); pinning = false;
    if (!mine()) return;
    if (r.state !== 'answered') { said(r); return box.load(); }   // no answer: read what's so
    track(up ? 'note_pin' : 'note_unpin');
    await box.load(); if (on()) toMenu(c.id);
  };
  const remove = async c => {
    const yes = await ctx.pop({ cls: 'ask', title: t('notes.delete_confirm'), ok: t('notes.delete_yes'), cancel: t('notes.delete_no'), danger: true, body: h('p', { i18n: 'notes.delete_body' }), returnTo: () => add,
      submit: async () => {
        const r = await sendSame(s => sb.from('conversations').delete().eq('id', c.id).abortSignal(s));
        if (!mine()) return false;
        if (r.state === 'answered') return true;
        const words = ctx.dialogError(r.error); return r.state === 'failed' ? 'settings.not_saved' : words;
      } });
    if (yes && mine()) box.load();
  };

  // ---------- writing one ----------
  // c: the note being changed; nothing for a new one. Its day, and an event it's from, stay as they are. A new one is about
  // today unless an earlier day is picked (happened_on); created_at, the day it was written, is the database's own.
  //
  // A save is steps: the words, what they point at, the pin, and last what they don't point at any more. Any of them can
  // fail, or be stored with no answer, so `at` holds what's known to be stored after each, and the next press sends what
  // differs from it. What's stored is stored: nothing is ever put back, and once the form has closed no step starts.
  function write(c) {
    const key = c ? c.id : 'new', open = forms.get(key);
    if (open) return open.edit();
    c = c && { ...c };   // as it was when this opened
    const ed = noteEditor(c ? c.body : '', { person: true }), start = ed.value(), wasPinned = !!c && got.pinned === c.id;
    const tick = h('input', { type: 'checkbox', checked: wasPinned }), err = h('div', { class: 'error' });
    const save = h('button', { type: 'submit', class: 'btn pink' }, icon('sax', 18), h('span', { i18n: 'common.save' }));
    const no = h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => form.shut() });
    let at = null, isNew = !c, lost = null, over = false, picked = null, kept = { words: start, tick: wasPinned, day: null };
    // picked: the day picked for a new note, null while that's today
    // at: { id, made: this form made it, day: a new note's, as stored, body: null while it isn't known, stay: links it had that its words never named,
    //   sure: the links that are there, maybe: and those that may be }
    // isNew: a note of its own is made. lost: one that was sent and got no answer. over: saved, cancelled or left
    // kept: what was in the form when its words were last stored
    const still = () => !over && mine(), own = linkKey({ kind: self.kind, target: self.id });
    const send = async ask => still() ? read(ask, null, still) : { state: 'failed' };
    const lock = busy => { form.inert = busy; if (busy) save.setAttribute('aria-busy', 'true'); else save.removeAttribute('aria-busy'); };
    // The form goes, and the list shows what's stored, before the next read says so
    const close = () => {
      over = true; forms.delete(key); form.remove(); adding();
      if (!got) return;
      if (got.state !== 'answered' || !at || at.body === null || !at.sure.has(own)) return draw();
      const now = { created_at: new Date().toISOString(), event_id: null, log_event_id: null, happened_on: at.day, ...c, id: at.id, body: at.body };
      show({ ...got, pinned: pins.now, notes: inOrder([...got.notes.filter(n => n.id !== at.id && n.id !== (c && c.id)), now], pins.now) });
    };
    // A note made here that isn't known to point at them is on nobody's page, so letting go of it takes it away: sent once, by
    // its id. If that fails, or its id was never answered, it stays among the member's own rows and shows nowhere: accepted
    const alone = () => at && at.made && !at.sure.has(own);
    const letGo = () => { if (alone() && mine()) read(s => sb.from('conversations').delete().eq('id', at.id).abortSignal(s), { tries: 1 }, mine); };
    const day = c ? null : dayPicker(() => picked, v => { picked = v; });
    const form = h('form', { class: 'convform', novalidate: true, onsubmit: async e => {
      e.preventDefault();
      if (form.inert) return;
      err.textContent = '';
      const body = ed.value();
      if (!body) { err.replaceChildren(h('p', { role: 'alert', i18n: 'notes.empty' })); return ed.focus(); }
      if (day && !day.ok()) return day.open();
      if (c && !at && body === start && tick.checked === (pins.now === c.id) && pins.sure) return form.shut();
      lock(true);
      const r = await store(c && body === start ? c.body : body, tick.checked);
      if (!mine()) return;
      if (over) return letGo();
      lock(false);
      if (r) { err.replaceChildren(saveFailed(r, 'common.save')); return land(save); }
      close();
      if (on()) ctx.flash(t('common.saved'), 'ok');
      const back = () => { if (on()) if (c) toMenu(at.id); else land(add); };
      back(); await box.load(); back();
    } }, h('div', { class: 'convhead' }, c ? h('strong', { text: dayWords(c.happened_on) }) : day.button, c ? null : h('span', { class: 'hint', i18n: 'notes.new' })), day && day.box,
      ed, err, h('div', { class: 'noteend' }, h('label', { class: 'pintick' }, tick, h('span', { i18n: 'notes.pin' })),
        h('div', { class: 'btns' }, no, save)));
    ed.addEventListener('input', () => { err.textContent = ''; });
    form.typed = () => !over && (ed.value() !== kept.words || tick.checked !== kept.tick || picked !== kept.day || !!(at && at.body === null) || !!alone());
    form.edit = () => ed.focus();
    // Cancel: what's typed and not stored is asked about first
    form.shut = async () => {
      if (form.typed()) {
        const yes = await throwAway();
        if (!mine() || over || !form.isConnected) return;
        if (!yes) return ed.focus();
      }
      close(); letGo();
      if (at) box.load();
      if (c) toMenu(at ? at.id : c.id); else land(add);
    };
    // Its page or its sheet is going, and that's been asked about. A save on its way may finish; letGo waits for its answer
    form.drop = () => { if (over) return; over = true; if (!form.inert) letGo(); };

    const wanted = body => [...noteLinks(body), { kind: self.kind, target: self.id }, c && c.event_id && { kind: 'event', target: c.event_id }, c && c.log_event_id && { kind: 'log', target: c.log_event_id }].filter(Boolean);
    const links = () => sb.from('conversation_links');
    // Answers nothing once all of it is saved, else the step that failed. Only what can be sent twice is tried twice: a new
    // note is sent once, and when no answer came the notes are read to see if it's there.
    const store = async (body, pinned) => {
      const on = picked || today(), have = (id, words, day) => { at = { id, made: true, day, body: words, stay: [], sure: new Set(), maybe: new Map() }; lost = null; };
      if (!at && lost) { const f = await findLost(lost); if (f.state !== 'answered') return f; if (f.data) have(f.data.id, f.data.body, lost.happened_on); }
      if (!at && !isNew) {
        const r = await send(s => links().select('kind,target').eq('conversation_id', c.id).abortSignal(s));
        if (r.state !== 'answered') return r;
        const all = new Map((r.data || []).map(l => [linkKey(l), l])), named = new Set(noteLinks(c.body).map(linkKey));
        if (!all.size) isNew = true;   // deleted on another device since: these words are a note of their own
        else at = { id: c.id, made: false, body: c.body, stay: [...all.values()].filter(l => !named.has(linkKey(l))), sure: new Set(all.keys()), maybe: all };
      }
      if (!still()) return { state: 'failed' };
      if (!at) {
        const row = { owner: ctx.me(), body, happened_on: c ? c.happened_on : on, ...(c ? { event_id: c.event_id || null, log_event_id: c.log_event_id || null } : null) };
        const sent = { ...row, sent: serverTime() ?? Date.now() };
        const r = await read(s => sb.from('conversations').insert(row).select('id').abortSignal(s), { tries: 1 }, mine);
        if (!mine() || r.state === 'refused') return r;
        if (r.state === 'answered') have(r.data[0].id, body, row.happened_on);
        else { lost = sent; const f = await findLost(sent); if (f.state !== 'answered' || !f.data) return r; have(f.data.id, body, row.happened_on); }
        track('conversation_add');
      }
      const moved = !c && at.day !== on;
      if (at.body !== body || moved) {
        const had = at.body; at.body = null;
        const r = await send(s => sb.from('conversations').update({ body, ...(moved ? { happened_on: on } : null), updated_at: new Date().toISOString() }).eq('id', at.id).select('id').abortSignal(s));
        if (r.state === 'refused') at.body = had;   // so nothing changed
        if (r.state !== 'answered') return r;
        if (!(r.data || []).length) { at = null; isNew = true; return store(body, pinned); }   // deleted since
        at.body = body; if (moved) at.day = on;
      }
      kept = { words: ed.value(), tick: pinned, day: picked };
      const want = new Map([...at.stay, ...wanted(body)].map(l => [linkKey(l), l]));
      if ([...want.keys()].some(k => !at.sure.has(k))) {
        want.forEach((l, k) => at.maybe.set(k, l));
        const r = await send(s => links().upsert([...want.values()].map(l => ({ conversation_id: at.id, owner: ctx.me(), kind: l.kind, target: l.target })), { onConflict: 'conversation_id,kind,target', ignoreDuplicates: true }).abortSignal(s));
        if (r.state !== 'answered') return r;
        want.forEach((l, k) => at.sure.add(k));
      }
      if (!pins.sure || pinned !== (pins.now === at.id)) {
        const r = await setPin(at.id, pinned, send); if (r.state !== 'answered') return r;
        track(pinned ? 'note_pin' : 'note_unpin');
      }
      for (const [k, l] of [...at.maybe]) if (!want.has(k)) {
        at.sure.delete(k);
        const r = await send(s => links().delete().eq('conversation_id', at.id).eq('kind', l.kind).eq('target', l.target).abortSignal(s));
        if (r.state !== 'answered') return r;
        at.maybe.delete(k);
      }
      return null;
    };
    forms.set(key, form);
    if (c) draw(); else { fresh.append(form); adding(); }
    ed.focus();
  }
  // The note that was sent and got no answer: the same words on the same day, made since it was sent (two minutes' grace, for
  // a clock that's out), pointing at nobody yet. { id, body }, or null when it isn't there
  async function findLost(row) {
    const r = await read(s => sb.from('conversations').select('id,body,created_at').eq('owner', row.owner).eq('happened_on', row.happened_on).order('created_at', { ascending: false }).limit(50).abortSignal(s), null, mine);
    if (r.state !== 'answered') return r;
    const same = (r.data || []).filter(x => x.body === row.body && !(Date.parse(x.created_at) < row.sent - 120000));
    if (!same.length) return { state: 'answered', data: null };
    const l = await read(s => sb.from('conversation_links').select('conversation_id').in('conversation_id', same.map(x => x.id)).abortSignal(s), null, mine);
    if (l.state !== 'answered') return l;
    return { state: 'answered', data: same.find(x => !(l.data || []).some(y => y.conversation_id === x.id)) || null };
  }

  box.write = () => write();
  // Opened at one note (from search)
  box.show = async id => {
    await box.ready;
    const el = on() && box.isConnected && [...list.children].find(x => x.dataset.id === id); if (!el) return;
    el.scrollIntoView({ block: 'center' }); el.tabIndex = -1; land(el);
  };
  box.ready = box.load();
  return box;
}

// The day a new note is about: a button that says it, and the date box it opens, today or earlier. now(): the day picked, or
// null for today; set(day) picks one. ok() is false, and says why, while the box holds no such day.
let daySeq = 0;
const FIRST_DAY = '1900-01-01';   // a year typed with two digits, 26, is the year 26: refused, never kept
function dayPicker(now, set) {
  const words = h('strong', {}), input = h('input', { type: 'date', min: FIRST_DAY, 'aria-label': t('notes.day') }), id = 'day-' + (++daySeq), says = h('p', { id, class: 'hint' });
  input.setAttribute('aria-describedby', id);
  // grey, "Today or earlier.", until the box holds no such day; then red, and read out again
  const tell = key => { says.className = key ? 'error' : 'hint'; if (key) says.setAttribute('role', 'alert'); else says.removeAttribute('role'); says.replaceChildren(t(key || 'notes.day_late')); if (key) input.setAttribute('aria-invalid', 'true'); else input.removeAttribute('aria-invalid'); };
  const button = h('button', { type: 'button', class: 'link noteday', 'aria-expanded': 'false', onclick: () => box.hidden ? open() : shut() }, words);
  const box = h('div', { class: 'daybox', hidden: true }, input, says);
  const draw = () => { words.textContent = now() ? dayWords(now()) : t('notes.today', { date: dayWords(today()) }); };
  const early = () => !!input.value && input.value < FIRST_DAY, good = () => !!input.value && !early() && input.value <= today();
  const ok = () => { tell(good() ? '' : early() ? 'notes.day_early' : 'notes.day_late'); return box.hidden || good(); };
  const open = () => {
    if (box.hidden) { input.max = today(); input.value = now() || today(); }
    box.hidden = false; button.setAttribute('aria-expanded', 'true'); input.focus();
  };
  const shut = () => { box.hidden = true; tell(''); button.setAttribute('aria-expanded', 'false'); };
  input.addEventListener('input', () => { if (good()) { set(input.value === today() ? null : input.value); tell(''); draw(); } });
  input.addEventListener('change', ok);
  input.addEventListener('keydown', e => { if (e.key !== 'Enter' && e.key !== 'Escape') return; e.preventDefault(); e.stopPropagation(); if (e.key === 'Escape' || ok()) { shut(); button.focus(); } });
  draw(); tell('');
  return { button, box, ok, open };
}

// ---------- your tags ----------
// As drawn: the tags, and + Tag. Pressing that opens the box to add one, and an x on each to take it off; Done puts them back.
export function tagsRow(id, tags, may) {
  const mine = sameMember(), el = h('div', { class: 'ctags' }), err = h('div', { class: 'error' });
  if (!may) { if (!tags.length) return null; el.append(...tags.map(x => h('span', { class: 'notetag', text: x }))); return el; }
  const input = h('input', { type: 'text', maxlength: 40, autocomplete: 'off', placeholder: t('ctags.add_ph'), 'aria-label': t('ctags.add_ph') });
  let busy = false;
  const set = async (tag, up, by) => {   // sent twice it leaves what sending it once does
    if (busy) return false;
    busy = true; err.textContent = '';
    const r = await sendSame(s => sb.rpc('contact_tag_set', { p_contacts: [id], p_tag: tag, p_on: up }).abortSignal(s));
    busy = false;
    if (!mine()) return false;
    if (r.state !== 'answered') { err.replaceChildren(saveFailed(r, by)); return false; }
    return true;
  };
  const same = x => tags.findIndex(y => y.toLowerCase() === x.toLowerCase());
  const take = async by => {   // what's in the box, as a tag; true once nothing's left to save
    const v = input.value.trim(); if (!v) return true;
    if (same(v) < 0) { if (!await set(v, true, by)) return false; track('contact_tag'); if (same(v) < 0) tags.push(v); }
    if (input.value.trim() === v) input.value = '';
    return true;
  };
  const form = h('form', { class: 'tagform', onsubmit: async e => { e.preventDefault(); if (await take('ctags.add_short')) { open(); input.focus(); } } }, input,
    h('button', { class: 'btn small ghost', i18n: 'ctags.add_short' }),
    h('button', { type: 'button', class: 'link', i18n: 'common.done', onclick: async () => { if (!await take('common.done')) return; if (input.value.trim()) { open(); return input.focus(); }   // typed while that one saved
      shut(); land(el.querySelector('.addtag')); } }));
  form.typed = () => form.isConnected && !!input.value.trim();
  const shut = () => el.replaceChildren(...tags.map(x => h('span', { class: 'notetag', text: x })), h('button', { type: 'button', class: 'chip addtag', onclick: () => { open(); input.focus(); } }, icon('plus', 11), h('span', { i18n: 'ctags.tag' })));
  // the box stays where it is, so the words in it and the caret do too
  const open = () => {
    if (!form.isConnected || form.parentNode !== el) el.replaceChildren(h('span', { class: 'tagsnow' }), form, err);
    el.firstChild.replaceChildren(...tags.map(x => h('span', { class: 'notetag' }, h('span', { text: x }), h('button', { type: 'button', 'aria-label': t('ctags.remove', { tag: x }), onclick: async () => { if (await set(x, false)) { tags.splice(same(x), 1); open(); input.focus(); } } }, icon('x', 11)))));
  };
  shut();
  return el;
}
