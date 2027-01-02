// Your own lists (new-look 105 part 4): the Lists tab of Contacts, and one list's page. Only you see them, and nobody on
// one is told. A business's lists are not here: they keep their page and their address (listsTableView and listPageView in app.js).
//
//   myListsView()     the Lists tab: every list of yours, with how many are on it and, on a computer, when it last changed
//   myListView(g)     one list's page. g: { id, name }, as it was read
//
// A read is tried again before it gives up, and then says so: never "no lists", never an empty list. Renaming a list, deleting
// it and taking people out leave what sending them once does, so they are sent again when no answer comes, and then what's
// stored is read. Making one is sent once.
import { sb, h, icon, field, backLink, moreMenu, land } from './lib.js?v=20270102212123';
import { t } from './i18n.js?v=20270102212123';
import { read, sendSame, sameMember } from './db.js?v=20270102212123';
import { track } from './activity.js?v=20270102212123';
import { dataTable } from './table.js?v=20270102212123';
import { dayMonth } from './pubhead.js?v=20270102212123';

// ctx, from app.js: here(); me() the signed-in member's id; flash(); pop(…) a pop-up that asks first, dialogError(error) what one says
// when its save fails; tabs() the tabs of Contacts; couldnt(retry) the box for what couldn't be read; people(id) everyone on a list, or null;
// personHref(row), personName(row), gonePill(row); events() and boards() to invite people to, [] for none, null when that couldn't be
// read; inviteToEvent(…), inviteToBoard(…) the pop-ups that send; leftOut(rows, picked, reason) who an invite can't reach
let ctx = null;
export function initLists(c) { ctx = c; }

const LISTS = '#/contacts/lists', hrefOf = g => '#/contacts/list/' + g.id;
const btn = (label, ic, onclick, cls = '') => h('button', { type: 'button', class: 'btn small ghost' + (ic ? ' withicon' : '') + (cls ? ' ' + cls : ''), onclick }, ic ? icon(ic, 14) : null, h('span', { i18n: label }));
// What a save that failed says. No answer at all is most likely the connection
const notSaved = r => { const words = ctx.dialogError(r.error); return r.state === 'failed' ? 'settings.not_saved' : words; };

// ---------- saving ----------
// The box that asks for a list's name: a new one's, or another for one there is
const askName = (title, name, ok, submit, returnTo) => ctx.pop({ cls: 'listname', title: t(title), ok: t(ok), returnTo, submit, body: field('lists.name_label', name, 'list.name_hint') });
// had: the ids of the lists already there. With no answer to the one send, a list of that name that wasn't there says it was made.
async function makeList(had) {
  const mine = sameMember(), name = h('input', { type: 'text', maxlength: 80, autocomplete: 'off' });
  let made = null, unsure = false;
  const landed = async nm => {
    const r = await read(s => sb.from('lists').select('id,name').eq('owner', ctx.me()).eq('name', nm).abortSignal(s), null, mine);
    const g = (r.data || []).find(x => !had.includes(x.id));
    return g ? g.id : null;
  };
  const ok = await askName('lists.new', name, 'lists.make', async () => {
    const nm = name.value.trim();
    if (!nm) { name.focus(); return 'lists.name_needed'; }
    let id = unsure ? await landed(nm) : null;
    if (!id && mine()) {
      const r = await read(s => sb.rpc('list_save', { p_id: null, p_name: nm, p_business: null }).abortSignal(s), { tries: 1 }, mine);
      if (!mine()) return false;
      unsure = r.state === 'failed';
      id = r.data || (unsure ? await landed(nm) : null);
      if (!id) return notSaved(r);
    }
    if (!mine()) return false;
    track('list_new', 'personal'); made = { id, name: nm };
    return true;
  });
  return ok ? made : null;
}

// Answers true once the new name is saved, and g has it
function rename(g, returnTo) {
  const mine = sameMember(), name = h('input', { type: 'text', maxlength: 80, autocomplete: 'off', value: g.name });
  return askName('list.rename_ask', name, 'common.save', async () => {
    const nm = name.value.trim();
    if (!nm) { name.focus(); return 'lists.name_needed'; }
    if (nm === g.name) return true;
    const r = await sendSame(s => sb.rpc('list_save', { p_id: g.id, p_name: nm, p_business: null }).abortSignal(s));
    if (!mine()) return false;
    if (r.state !== 'answered') return notSaved(r);
    g.name = nm; track('list_rename'); ctx.flash(t('common.saved'), 'ok');
    return true;
  }, returnTo);
}

// Asks first. Answers true once the list has gone
function remove(g, returnTo) {
  const mine = sameMember();
  return ctx.pop({ cls: 'ask listask', title: t('list.delete_ask', { name: g.name }), body: h('p', { i18n: 'list.delete_body' }), ok: t('list.delete_yes'), cancel: t('list.delete_no'), danger: true, okLast: false, returnTo, submit: async () => {
    const r = await sendSame(s => sb.rpc('list_drop', { p_id: g.id }).abortSignal(s));
    if (!mine()) return false;
    if (r.state !== 'answered') {   // a list that has gone is refused as not yours, so an earlier try may have done it
      const now = await read(s => sb.from('lists').select('id').eq('id', g.id).maybeSingle().abortSignal(s), null, mine);
      if (!mine()) return false;
      if (now.state !== 'answered' || now.data) return notSaved(r);
    }
    track('list_delete'); ctx.flash(t('list.deleted', { name: g.name }), 'ok');
    return true;
  } });
}

// ---------- the Lists tab ----------
// When each list last changed: its name (updated_at), or the newest person put on it. Taking someone out leaves no date.
// { id: day }; a list isn't there when that couldn't be read, and its row then says nothing.
async function changes(mine) {
  const ask = run => read(s => run().abortSignal(s), null, mine);
  const own = await ask(() => sb.from('lists').select('id,updated_at').eq('owner', ctx.me()));
  const ids = (own.data || []).map(g => g.id);
  if (!ids.length) return {};
  const on = await ask(() => sb.from('list_members').select('list_id,added_at').in('list_id', ids).order('added_at', { ascending: false }));
  if (on.state !== 'answered') { console.error(on.error); return {}; }
  const newest = {}, cut = (on.data || []).length >= 1000;   // one answer holds 1,000 at most, newest first: a list past that says nothing
  for (const x of on.data || []) if (x.added_at && !(newest[x.list_id] > x.added_at)) newest[x.list_id] = x.added_at;
  return Object.fromEntries(own.data.filter(g => g.updated_at && (newest[g.id] || !cut)).map(g => [g.id, newest[g.id] && new Date(newest[g.id]) > new Date(g.updated_at) ? newest[g.id] : g.updated_at]));
}

// to: once it's drawn, where the focus goes (a list's id: its menu; 'new': New list)
export async function myListsView(to) {
  const nav = ctx.here(), { page } = nav, mine = sameMember();
  const again = where => nav.run(() => myListsView(where), 'again');
  const head = add => [h('div', { class: 'pagehead' }, h('h1', { i18n: 'contacts.heading' }), h('div', { class: 'actions' }, add)), ctx.tabs(),
    h('p', { class: 'hint listlock' }, icon('lock', 14), h('span', { i18n: 'lists.only_you' }))];
  const put = (add, ...kids) => page(h('section', { class: 'card pinned contacts7c mylists' }, ...head(add), ...kids));
  if (!to) page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const [r, dates] = await Promise.all([read(s => sb.rpc('my_lists', { p_business: null }).abortSignal(s), null, mine), changes(mine)]);
  if (!mine()) return;
  if (r.state !== 'answered') { console.error(r.error); return put(null, ctx.couldnt(() => again('new'))); }
  const lists = (r.data || []).map(g => ({ id: g.id, name: g.name || '', count: g.count || 0 })).sort((a, b) => a.name.localeCompare(b.name));
  let open = false;
  const make = async e => {
    const from = e.currentTarget; if (open) return; open = true;
    let g = null;
    try { g = await makeList(lists.map(x => x.id)); } finally { open = false; }
    if (!g) return land(from);
    ctx.flash(t('lists.made', { name: g.name }), 'ok'); again('new');
  };
  if (!lists.length) {
    put(null, h('div', { class: 'ct-nobody' }, h('p', {}, h('strong', { i18n: 'lists.no_lists_yet' })), h('p', { i18n: 'lists.none_body' }),
      h('button', { type: 'button', class: 'btn pink ng-open', i18n: 'lists.make_a_list', onclick: make })));
  } else {
    const row = g => h('tr', { 'data-id': g.id },
      h('td', { class: 'l-name' }, h('a', { href: hrefOf(g), text: g.name })),
      h('td', { class: 'l-count' }, h('span', { class: 'n', text: String(g.count) }), h('span', { class: 'people', text: t('lists.n_people', { count: g.count }) })),
      h('td', { class: 'l-changed', text: dates[g.id] ? dayMonth(dates[g.id]) : '' }),
      h('td', { class: 'l-more' }, moreMenu([
        { label: t('lists.rename'), icon: 'pen', onclick: async () => { if (await rename(g, () => menuOf(g.id))) again(g.id); } },
        { label: t('list.delete_open'), icon: 'trash', onclick: async () => { if (await remove(g, () => menuOf(g.id))) again('new'); } }], t('list.more', { name: g.name }), g.name)));   // a sheet on a phone, a dropdown on a computer
    put(h('button', { type: 'button', class: 'btn ghost withicon addone ng-open', onclick: make }, icon('plus', 16), h('span', { i18n: 'lists.new' })),
      h('table', { class: 'dt-table listrows' }, h('thead', {}, h('tr', {}, ['lists.col_name', 'lists.col_people', 'lists.col_changed'].map(k => h('th', { scope: 'col', i18n: k })), h('th', { scope: 'col' }, h('span', { class: 'sr', i18n: 'table.actions' })))),
        h('tbody', {}, lists.map(row))));
  }
  if (to) land(menuOf(to) || document.querySelector('main .ng-open') || document.querySelector('main [role=alert] .btn'));
}
const menuOf = id => { const row = [...document.querySelectorAll('main .listrows tr')].find(x => x.dataset.id === id); return row && row.querySelector('summary'); };

// ---------- one list ----------
export async function myListView(g) {
  const nav = ctx.here(), { page } = nav, mine = sameMember();
  const back = backLink(LISTS, t('view.lists'));
  const title = h('h1', { text: g.name, tabindex: '-1' }), count = h('p', { class: 'hint listcount' }), body = h('div', {});
  let all = null, events = [], boards = [];
  // Nothing is drawn for adding people yet, so it's done as today: ticked in People, then Add to a list
  const addPeople = () => { location.hash = '#/contacts'; ctx.flash(t('list.how_to_add'), '', 7000); };
  const add = btn('list.add_people', 'plus', addPeople, 'g-add');
  const drawCount = () => {
    count.textContent = all ? t('list.count', { count: all.length }) : '';
    add.hidden = !!all && !all.length;   // then it's the one pink button, under the line
  };
  const put = () => page(back, h('section', { class: 'card pinned mylist' }, h('div', { class: 'pagehead' }, title, h('div', { class: 'actions' }, add,
    btn('lists.rename', 'pen', async () => { if (await rename(g)) title.textContent = g.name; }, 'g-rename'))), count, body));

  // What's being picked for: null, or { kind: 'out' | 'event' | 'board', picked, can }
  let pick = null;
  const foot = h('div', { class: 'listfoot' });
  const canGet = { out: () => true, event: r => r.kind !== 'not_on_app' || !!r.has_email, board: r => r.kind !== 'not_on_app' };
  const start = kind => {
    const can = canGet[kind];
    // an invite is for the whole list, so everyone it can reach starts ticked
    pick = { kind, can, picked: new Map(kind === 'out' ? [] : all.filter(can).map(r => [r.id, r])), changed: () => drawFoot(true) };
    table.redraw(); drawFoot(); foot.querySelector('.g-cancel').focus({ preventScroll: true });
  };
  const stop = () => { const was = pick.kind; pick = null; table.redraw(); drawFoot(); land(foot.querySelector('.g-' + was)); };
  const acts = { out: takeOut, event: () => invite('event'), board: () => invite('board') };
  function drawFoot(ticked) {
    if (!pick) {
      return foot.replaceChildren(h('div', { class: 'btns' }, all.length ? btn('list.take_people_out', null, () => start('out'), 'g-out') : null, btn('list.delete_open', null, drop, 'g-delete')),
        // inviting stays on this page until a list can be copied to a business (new-look 114 part 5)
        all.length && (events.length || boards.length) ? h('div', { class: 'btns' }, events.length ? btn('lists.invite', null, () => start('event'), 'g-event') : null, boards.length ? btn('lists.to_board', null, () => start('board'), 'g-board') : null) : '');
    }
    const n = pick.picked.size, out = pick.kind === 'out', words = n ? t(out ? 'list.take_n_out' : 'list.invite_n', { count: n }) : t(out ? 'list.take_people_out' : pick.kind === 'event' ? 'lists.invite' : 'lists.to_board');
    if (ticked) { const go = foot.querySelector('.g-go'); go.textContent = words; go.disabled = !n; foot.querySelector('.error').replaceChildren(); return; }
    let busy = false;
    const go = h('button', { type: 'button', class: 'btn pink g-go', text: words, disabled: !n, onclick: async () => {
      if (busy) return;
      busy = true; go.setAttribute('aria-busy', 'true');
      try { await acts[pick.kind](); } finally { busy = false; go.removeAttribute('aria-busy'); }
    } });
    foot.replaceChildren(h('div', { class: 'listpick' }, h('p', { class: 'hint', i18n: out ? 'list.out_hint' : pick.kind === 'event' ? 'list.event_hint' : 'list.board_hint' }), h('div', { class: 'error', role: 'alert' }),
      h('div', { class: 'btns' }, go, h('button', { type: 'button', class: 'btn ghost g-cancel', i18n: 'common.cancel', onclick: () => { if (!busy) stop(); } }))));
  }
  // They go without asking again. With no answer, who is still on the list says whether it was done
  async function takeOut() {
    const ids = [...pick.picked.keys()], now = pick;
    table.inert = true;
    const r = await sendSame(s => sb.rpc('list_remove', { p_list: g.id, p_ids: ids }).abortSignal(s));
    let left = r.state === 'answered' ? all.filter(x => !ids.includes(x.id)) : null;
    if (!left && mine()) left = await ctx.people(g.id);
    table.inert = false;
    if (!mine() || !nav.live() || pick !== now) return;
    if (left) all = left;
    const still = ids.filter(id => all.some(x => x.id === id));
    if (still.length) {
      for (const id of ids) if (!still.includes(id)) pick.picked.delete(id);
      drawCount(); table.reload(); drawFoot(true);
      foot.querySelector('.error').replaceChildren(h('p', { text: t(notSaved(r)) }));
      return;
    }
    track('list_remove', String(ids.length)); ctx.flash(t('list.taken_out', { count: ids.length }), 'ok');
    pick = null; drawCount();
    if (!all.length) { drawBody(); return land(body.querySelector('.g-add')); }
    await table.reload(); drawFoot(); land(foot.querySelector('.g-out'));
  }
  // Everyone it can reach is ticked: the list itself is invited, so the invite records which list it came through
  async function invite(kind) {
    const rows = [...pick.picked.values()], whole = rows.length === all.filter(pick.can).length, now = pick;
    const listId = whole ? g.id : null, listName = g.name, ids = rows.map(r => r.id), returnTo = () => title;
    const known = ctx.leftOut(rows, whole ? all : rows, kind === 'event' ? 'no_email' : 'board_off_app');
    const sent = await (kind === 'event' ? ctx.inviteToEvent({ events: events.failed ? null : events, listId, listName, ids, known, returnTo })
      : ctx.inviteToBoard({ boards: boards.failed ? null : boards, listId, listName, ids, known, returnTo }));
    if (sent !== 'cancel' && mine() && nav.live() && pick === now) { stop(); }
  }
  async function drop() {
    if (await remove(g, () => foot.querySelector('.g-delete')) && nav.live()) location.hash = LISTS;
  }

  const say = { name: r => ctx.personName(r), role: r => r.roles, business: r => r.company, city: r => r.city, kind: r => t(r.kind === 'not_on_app' ? 'list.on_app_no' : 'list.on_app_yes') };
  const label = { role: t('ct.col_role'), business: t('ct.col_business'), city: t('ct.col_city'), kind: t('ct.col_kind') };
  const col = key => ({ key, label: label[key], sort: key, cell: r => say[key](r) || '–' });
  // Only while an event's invites are being picked: who they can't reach
  const why = r => pick && pick.kind === 'event' && !pick.can(r) ? h('span', { class: 'hint invitehow', i18n: 'lists.no_email' }) : null;
  const low = s => String(s || '').toLowerCase();
  const fits = q => { const words = low(q).split(/\s+/).filter(Boolean); return all.filter(r => words.every(w => low([say.name(r), r.roles, r.company, r.city].join(' ')).includes(w))); };
  let table = null;
  const people = () => dataTable({
    id: 'list', user: ctx.me(), memory: 'list ' + g.id,
    top: true, phoneSort: false, searchLabel: t('list.search'), colsLabel: t('ct.columns'), colsNote: t('ct.name_stays'),
    columns: [{ key: 'name', label: t('ct.col_name'), always: true, sort: 'name', cell: r => [h('a', { class: 'l-person', href: ctx.personHref(r), text: say.name(r) }), ctx.gonePill(r), why(r)] },
      col('role'), col('business'), col('city'), col('kind')],
    sort: { key: 'name', dir: 'asc' }, rowName: say.name, ticks: () => pick,
    phone: r => h('p', { class: 'l-says' }, Object.keys(label).filter(k => say[k](r)).map((k, i) => [i ? ' · ' : '', label[k] + ' ', h('b', { text: say[k](r) })])),
    showing: shown => shown < all.length ? t('list.showing', { shown, total: all.length }) : null,
    noneFound: (q, clear) => h('div', { class: 'listnone' }, h('p', { i18n: 'list.none_match' }), h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.clear', onclick: clear })),
    fetch: async s => {
      const dir = s.dir === 'desc' ? -1 : 1, key = say[s.sort] || say.name;
      const rows = fits(s.q).sort((a, b) => low(key(a)).localeCompare(low(key(b))) * dir || say.name(a).localeCompare(say.name(b)));
      return { total: rows.length, rows: rows.slice(s.offset, s.offset + s.limit) };
    }
  });
  function drawBody() {
    drawCount();
    if (!all.length) body.replaceChildren(h('div', { class: 'ct-nobody' }, h('p', {}, h('strong', { i18n: 'lists.list_empty' })), h('button', { type: 'button', class: 'btn pink g-add', i18n: 'list.add_people', onclick: addPeople })), foot);
    else body.replaceChildren(table = people(), foot);
    drawFoot();
  }
  const load = async again => {
    const got = await ctx.people(g.id);
    if (!mine() || !nav.live()) return;
    if (!got) { body.replaceChildren(ctx.couldnt(() => load(true))); if (again) land(body.querySelector('.btn')); return; }
    all = got; drawBody();
    if (again) land(title);
  };
  drawCount();
  body.append(h('p', { class: 'hint', i18n: 'common.loading' })); put();
  await load();
  // What there is to invite them to doesn't hold the page up. Couldn't be read: it's offered, and the pop-up checks again
  const offer = got => got || Object.assign([null], { failed: true });
  for (const [ask, set] of [[ctx.events, x => { events = x; }], [ctx.boards, x => { boards = x; }]]) {
    Promise.resolve().then(ask).then(offer, () => offer(null)).then(x => { set(x); if (all && !pick && mine() && nav.live()) keepFocus(drawFoot); });
  }
  function keepFocus(draw) {
    const at = foot.contains(document.activeElement) ? [...document.activeElement.classList].find(c => c.startsWith('g-')) : null;
    draw(); if (at) land(foot.querySelector('.' + at));
  }
}
