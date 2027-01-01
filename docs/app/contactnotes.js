// Your notes about a person, and your tags for them (new-look 105 part 3). Private to you: nothing here is asked for, or
// shown, for anyone else. A note is a dated entry in `conversations`, and points at people, businesses and events through
// `conversation_links`; a link's `pinned_at` pins it for that one person.
//
//   notesBlock({ kind, id }, …)   the whole of the Notes tab: who sees them, Add a note, your tags, the notes. It's there at
//                                 once and stays the same element, so what's typed in it is never drawn over; .ready is its first read
//   tagsRow(id, tags, may)        your tags for a member; may: you're connected, so you can change them
//   typedIn(root)                 is a note or a tag being typed anywhere in root, and not saved?
import { sb, h, icon, land, moreMenu } from './lib.js?v=20270101171601';
import { t } from './i18n.js?v=20270101171601';
import { read, sendSame, sameMember } from './db.js?v=20270101171601';
import { track } from './activity.js?v=20270101171601';
import { dayMonth } from './pubhead.js?v=20270101171601';
import { renderNote, noteEditor, noteLinks, throwAway } from './notes.js?v=20270101171601';
import { partFailed } from './person.js?v=20270101171601';

// ctx, from app.js: me() the signed-in member's id; flash(); pop(…) a pop-up about a person, dialogError(error) what it says when its save fails
let ctx = null;
export function initNotes(c) { ctx = c; }

export const typedIn = root => [...root.querySelectorAll('.convs form')].some(f => f.typed && f.typed());

// What a save that failed says, in place of the last one. kept: the button to press again, where something's been typed;
// without it, nothing was. An answer that refused it says its own words
const saveFailed = (r, kept) => {
  const words = ctx.dialogError(r.error), failed = r.state === 'failed';
  return h('div', { class: 'savefail', role: 'alert' }, failed && !kept ? t('settings.not_saved') : [h('strong', { i18n: 'notes.not_saved' }), h('p', { text: failed ? t('notes.kept', { button: t(kept) }) : t(words) })]);
};
const today = () => { const d = new Date(); return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10); };
const dayWords = day => dayMonth(String(day).slice(0, 10) + 'T12:00:00');   // a date only, so no time zone can shift it

// ---------- reading ----------
// { notes, pinned, places } of someone's notes: the pinned one first, then the newest; or the read that failed
async function readNotes(self, mine) {
  const ask = run => read(s => run().abortSignal(s), null, mine);
  const l = await ask(() => sb.from('conversation_links').select('conversation_id,pinned_at').eq('kind', self.kind).eq('target', self.id));
  if (l.state !== 'answered') return l;
  const ids = [...new Set((l.data || []).map(x => x.conversation_id))], pinned = ((l.data || []).find(x => x.pinned_at) || {}).conversation_id || null;
  const c = ids.length ? await ask(() => sb.from('conversations').select('*').in('id', ids)) : { state: 'answered', data: [] };
  if (c.state !== 'answered') return c;
  const notes = (c.data || []).slice().sort((a, b) => (b.id === pinned) - (a.id === pinned) || String(b.happened_on).localeCompare(String(a.happened_on)) || String(b.created_at).localeCompare(String(a.created_at)));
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
  const draw = () => {
    const edited = [...forms].filter(([k]) => k !== 'new');
    if (got.state !== 'answered') return put([partFailed(box.load, true), ...edited.map(([, f]) => f)]);
    // one that has gone since (deleted on another device) while it's being written stays, on top
    put([...edited.filter(([k]) => !got.notes.some(n => n.id === k)).map(([, f]) => f), ...got.notes.map(n => forms.get(n.id) || entry(n)), ...(got.notes.length ? [] : [h('p', { class: 'hint nonotes', i18n: 'notes.none' })])]);
  };
  box.load = async pressed => {
    const at = ++turn, r = await readNotes(self, mine);
    if (at !== turn || !mine()) return;
    got = r;
    if (r.state === 'answered') box.dataset.count = r.notes.length; else { delete box.dataset.count; console.error(r.error); }   // for the Notes tab
    draw();
    box.dispatchEvent(new Event('counted', { bubbles: true }));
    if (pressed) land(add, pressed);
  };
  const said = r => { const words = ctx.dialogError(r.error); if (on()) ctx.flash(t(r.state === 'failed' ? 'settings.not_saved' : words), 'bad'); };

  const entry = c => {
    const pinned = c.id === got.pinned, place = got.places[c.event_id || c.log_event_id];
    const el = h('article', { class: 'conv' + (pinned ? ' pinnednote' : ''), 'data-id': c.id }, h('div', { class: 'convhead' },
      h('p', {}, h('strong', { text: dayWords(c.happened_on) }), pinned ? h('span', { class: 'pinlabel' }, icon('pin', 13), h('span', { i18n: 'notes.pinned' })) : null, place ? h('a', place) : null),
      moreMenu([{ label: t('common.edit'), icon: 'pen', onclick: () => write(c) },
        { label: t(pinned ? 'notes.unpin' : 'notes.pin'), icon: 'pin', onclick: () => pin(c, !pinned) },
        { label: t('common.delete'), onclick: () => remove(c) }], t('notes.more'))),
      h('div', { class: 'note' }, renderNote(c.body)));
    return el;
  };
  const toMenu = id => land([...list.children].filter(x => x.dataset.id === id).map(x => x.querySelector('summary'))[0] || add);
  const sendPin = (id, up) => sendSame(s => sb.rpc('note_pin', { p_conversation: id, p_kind: self.kind, p_target: self.id, p_on: up }).abortSignal(s));
  let pinning = false;
  const pin = async (c, up) => {
    if (pinning) return;
    pinning = true; const r = await sendPin(c.id, up); pinning = false;
    if (!mine()) return;
    if (r.state !== 'answered') { said(r); return box.load(); }   // no answer: read what's so
    track(up ? 'note_pin' : 'note_unpin');
    await box.load(); if (on()) toMenu(c.id);
  };
  const remove = async c => {
    const yes = await ctx.pop({ cls: 'ask', title: t('notes.delete_confirm'), ok: t('common.delete'), danger: true, returnTo: () => add,
      submit: async () => {
        const r = await sendSame(s => sb.from('conversations').delete().eq('id', c.id).abortSignal(s));
        if (!mine()) return false;
        if (r.state === 'answered') return true;
        const words = ctx.dialogError(r.error); return r.state === 'failed' ? 'settings.not_saved' : words;
      } });
    if (yes && mine()) box.load();
  };

  // ---------- writing one ----------
  // c: the note being changed; nothing for a new one. Its day, and an event it's from, stay as they are.
  function write(c) {
    const key = c ? c.id : 'new', open = forms.get(key);
    if (open) return open.edit();
    const ed = noteEditor(c ? c.body : '', { person: true }), start = ed.value(), wasPinned = !!c && got.pinned === c.id;
    const tick = h('input', { type: 'checkbox', checked: wasPinned }), err = h('div', { class: 'error' });
    const save = h('button', { type: 'submit', class: 'btn pink' }, icon('sax', 18), h('span', { i18n: 'common.save' }));
    let note = c ? { id: c.id, body: c.body } : null, lost = null, up = wasPinned, done = false, here = !!c;   // note: what's saved. lost: a new note that was sent and got no answer. here: it points at them
    // Cancel: what's been typed is asked about first, half saved or not
    const cancel = async () => {
      if (form.typed()) {
        const yes = await throwAway();
        if (!mine() || !on() || !form.isConnected) return;
        if (!yes) return ed.focus();
      }
      form.shut();
    };
    const form = h('form', { class: 'convform', novalidate: true, onsubmit: async e => {
      e.preventDefault();
      if (form.inert) return;
      err.textContent = '';
      const body = ed.value();
      if (!body) { err.replaceChildren(h('p', { role: 'alert', i18n: 'notes.empty' })); return ed.focus(); }
      if (c && body === start && note && note.body === c.body && tick.checked === up) return form.shut();
      form.inert = true; save.setAttribute('aria-busy', 'true');
      const r = await store(c && body === start ? c.body : body, tick.checked);
      form.inert = false; save.removeAttribute('aria-busy');
      if (!mine()) return;
      if (r) {
        err.replaceChildren(saveFailed(r, 'common.save'));
        return land(save);
      }
      done = true; forms.delete(key);
      if (on()) ctx.flash(t('common.saved'), 'ok');
      await box.load();
      form.remove(); adding();
      if (on()) if (c) toMenu(note.id); else land(add);
    } }, h('div', { class: 'convhead' }, h('strong', { text: c ? dayWords(c.happened_on) : t('notes.today', { date: dayWords(today()) }) }), c ? null : h('span', { class: 'hint', i18n: 'notes.new' })),
      ed, err, h('div', { class: 'noteend' }, h('label', { class: 'pintick' }, tick, h('span', { i18n: 'notes.pin' })),
        h('div', { class: 'btns' }, h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: cancel }), save)));
    ed.addEventListener('input', () => { err.textContent = ''; });
    form.typed = () => !done && (ed.value() !== start || tick.checked !== wasPinned);
    form.edit = () => ed.focus();
    form.shut = () => {
      done = true; forms.delete(key); form.remove(); adding();
      // sent, but it never got to point at anyone, so no page would show it: it goes with the rest of what's cancelled
      const half = id => sendSame(s => sb.from('conversations').delete().eq('id', id).abortSignal(s));
      if (note && !here) { half(note.id); note = null; } else if (!note && lost) findLost(lost).then(f => { if (f.data && mine()) half(f.data.id); });
      if (lost || (note && (!c || note.body !== c.body))) box.load(); else if (got) draw();   // part of it was saved
      if (c) toMenu(c.id); else land(add);
    };
    // Saves it, step by step; each step it got through isn't done again by the next press. Answers nothing once all of it
    // is saved, else the step that failed. Only what can be sent twice is tried twice: a new note is sent once, and when no
    // answer came the notes are read to see if it's there.
    const store = async (body, pinned) => {
      if (!note && lost) { const f = await findLost(lost); if (f.state !== 'answered') return f; note = f.data; }
      if (!note) {
        const row = { owner: ctx.me(), body, happened_on: c ? c.happened_on : today(), ...(c ? { event_id: c.event_id || null, log_event_id: c.log_event_id || null } : null) };
        const r = await read(s => sb.from('conversations').insert(row).select('id').abortSignal(s), { tries: 1 }, mine);
        if (!mine()) return r;
        if (r.state === 'refused') return r;
        if (r.state === 'answered') note = { id: r.data[0].id, body };
        else { lost = row; const f = await findLost(row); if (f.state !== 'answered' || !f.data) return r; note = f.data; }
        lost = null; up = false; track('conversation_add');
      }
      if (note.body !== body) {
        const r = await sendSame(s => sb.from('conversations').update({ body, updated_at: new Date().toISOString() }).eq('id', note.id).select('id').abortSignal(s));
        if (r.state !== 'answered') return r;
        if (!(r.data || []).length) { note = null; here = false; return store(body, pinned); }   // deleted on another device since: these words are a note again
        // what it named and doesn't any more stops pointing here
        const now = new Set(noteLinks(body).map(l => l.kind + l.target));
        for (const l of noteLinks(note.body).filter(l => !now.has(l.kind + l.target) && !(l.kind === self.kind && l.target === self.id))) {
          const gone = await sendSame(s => sb.from('conversation_links').delete().eq('conversation_id', note.id).eq('kind', l.kind).eq('target', l.target).abortSignal(s));
          if (gone.state !== 'answered') return gone;
        }
      }
      const want = [...noteLinks(body), { kind: self.kind, target: self.id }, c && c.event_id && { kind: 'event', target: c.event_id }, c && c.log_event_id && { kind: 'log', target: c.log_event_id }].filter(Boolean);
      const rows = want.filter((l, i) => want.findIndex(x => x.kind === l.kind && x.target === l.target) === i).map(l => ({ conversation_id: note.id, owner: ctx.me(), kind: l.kind, target: l.target }));
      if (!mine()) return { state: 'failed' };
      const r = await sendSame(s => sb.from('conversation_links').upsert(rows, { onConflict: 'conversation_id,kind,target', ignoreDuplicates: true }).abortSignal(s));
      if (r.state !== 'answered') return r;
      note.body = body; here = true;
      if (pinned !== up) {
        const p = await sendPin(note.id, pinned); if (p.state !== 'answered') return p;
        up = pinned; track(pinned ? 'note_pin' : 'note_unpin');
      }
      return null;
    };
    forms.set(key, form);
    if (c) draw(); else { fresh.append(form); adding(); }
    ed.focus();
  }
  // The note that was sent and got no answer: the same words on the same day, pointing at nobody yet. { id, body }, or null when it isn't there
  async function findLost(row) {
    const r = await read(s => sb.from('conversations').select('id,body').eq('owner', row.owner).eq('happened_on', row.happened_on).order('created_at', { ascending: false }).limit(50).abortSignal(s), null, mine);
    if (r.state !== 'answered') return r;
    const same = (r.data || []).filter(x => x.body === row.body);
    if (!same.length) return { state: 'answered', data: null };
    const l = await read(s => sb.from('conversation_links').select('conversation_id').in('conversation_id', same.map(x => x.id)).abortSignal(s), null, mine);
    if (l.state !== 'answered') return l;
    return { state: 'answered', data: same.find(x => !(l.data || []).some(y => y.conversation_id === x.id)) || null };
  }

  box.write = () => write();
  box.ready = box.load();
  return box;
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
    h('button', { type: 'button', class: 'link', i18n: 'common.done', onclick: async () => { if (!await take('common.done')) return; shut(); land(el.querySelector('.addtag')); } }));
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
