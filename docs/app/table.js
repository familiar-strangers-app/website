// The shared table part (7b PR 2; canvas row "Approvals as tables (7 Dec)", brief section 7). One part for every list
// that waits on someone, and for Contacts later (7c):
//   * status chips first, with counts (the first is the default, usually Waiting), then filter menus;
//   * search, sortable headings and the Table columns menu (choices saved per person on this device);
//   * tick boxes and a black bar for bulk actions: the main one pink; anything that can't be undone never runs in bulk
//     (give it as a row action with `danger: true`, which draws a red outline);
//   * done rows stay (the screen's own status cell shows who decided and when), with Undo as a row action where safe;
//   * clicking a row opens a side panel (desktop) or a full-screen sheet (phone); on a phone rows stack with their buttons.
// Sorting, filtering, search and paging happen on the server: `fetch` gets { status, q, filters, sort, dir, limit, offset }
// (and still(), false once a later pick has asked again) and returns { counts, total, rows }. Everything is drawn with h(),
// so nothing from the database is put on the page as HTML.
import { h, icon } from './lib.js?v=20270103003608';
import { t } from './i18n.js?v=20270103003608';

const memory = {};    // per table id and member: status, search, filters, sort, dir (kept while the app is open)
const PHONE = '(max-width: 700px)';

// Column choices: which are hidden, their order and widths. Kept on this device, or on the server when the screen
// gives loadPrefs / savePrefs (Contacts, 7c). An older saved choice was just the list of hidden columns.
const defaultPrefs = cols => ({ hidden: cols.filter(c => c.hidden).map(c => c.key), order: [], widths: {} });
function savedPrefs(key, cols) {
  try {
    const v = JSON.parse(localStorage.getItem(key) || 'null');
    if (Array.isArray(v)) return { hidden: v, order: [], widths: {} };
    if (v && typeof v === 'object') return { hidden: v.hidden || [], order: v.order || [], widths: v.widths || {} };
  } catch (e) { /* ignore */ }
  return defaultPrefs(cols);
}

// opts: { id, user, prefsId (the name column choices are kept under on this device, if not the id), statuses: [{ key, label, still (a count to read, not a button) }], filters: [{ key, label, options: data => [[value, label]] }], searchLabel,
//   columns: [{ key, label, sort, cell: (row, keys of the columns the row shows) => node, hidden, always, width }], sort: { key, dir }, pageSize,
//   fetch: async state => ({ counts, total, rows }), rowId, rowName, actions: row => [nodes], phone: row => node,
//   picker: pickfilter.js's, in place of statuses and filters (what's picked is then arrays, and startFilters: kept => filters has the first word),
//   found: (count, q) => text and noneFound: (q, clear) => node (with a picker): what stands over the list while something's typed, and in its
//   place when nobody comes up. What's picked is set aside then, and is back once the box is empty. phoneShows: the columns a phone's row says,
//   none: () => node when there's nobody at all (the search, chips and columns step aside), or null, panel: (row, ctx) => node, bulk: [{ key, label: n => text, primary, applies: row => bool, run: async (rows, picked) => {} }]
//   (run gets the rows it applies to, then everyone ticked;
//   run answers 'cancel' when nothing was done: the selection is kept; change the array later, then call
//   table.bulkChanged()),
//   empty: status => text, failed: retry => node, onData: data => {}, loadPrefs: async () => prefs, savePrefs: prefs => {}, reorder: true, resize: true,
//   memory: what its search and sort are kept under while the app is open, if not the id. top: the search stands first, on its own line.
//   ticks: () => { picked: Map of id to row, can: row => bool, changed: () => {} } or null, for a screen that keeps the ticks itself (then no
//   bar, and a search leaves them alone; call table.redraw() when it turns on or off). phoneSort: false leaves out a phone's Sort by.
//   showing: (shown, total) => text or null, in place of "5 of 9"
//   tools: node (shown on the right of the row with search), colsLabel: the columns button's words, colsNote: a line at the menu's foot, and its choices are switches }
export function dataTable(o) {
  const mine = (o.memory || o.id) + ' ' + (o.user || '');   // what one member picked or searched for isn't there for the next
  const st = memory[mine] = memory[mine] || { status: o.statuses ? o.statuses[0].key : null, q: '', filters: {}, sort: (o.sort || {}).key || null, dir: (o.sort || {}).dir || 'desc' };
  if (o.status) st.status = o.status;
  if (o.startFilters) st.filters = o.startFilters(st.filters, st);
  if ((o.statuses || []).some(s => s.still && s.key === st.status)) st.status = o.statuses[0].key;   // kept from when it could be pressed
  const colKey = 'fs_cols:' + (o.prefsId || o.id) + ':' + (o.user || '');
  let prefs = o.loadPrefs ? defaultPrefs(o.columns) : savedPrefs(colKey, o.columns);
  const known = k => o.columns.some(c => c.key === k);
  let hidden = new Set(prefs.hidden.filter(known)), order = prefs.order.filter(known), widths = Object.assign({}, prefs.widths);
  const savePrefs = () => {
    const p = { hidden: [...hidden], order, widths };
    if (o.savePrefs) o.savePrefs(p); else { try { localStorage.setItem(colKey, JSON.stringify(p)); } catch (err) { /* ignore */ } }
  };
  if (o.loadPrefs) o.loadPrefs().then(p => {
    if (!p || typeof p !== 'object' || !Object.keys(p).length) return;
    hidden = new Set((p.hidden || []).filter(known)); order = (p.order || []).filter(known); widths = Object.assign({}, p.widths || {});
    if (rows.length) draw();
  }).catch(() => { /* keep the defaults */ });
  let rows = [], total = 0, data = null, offset = 0, busy = false, asked = 0, failed = false, openId = null;
  let seen = st.q, whole = null;   // what was typed when the last answer was asked for, and the last answer with nothing typed (the picker's counts)
  const picked = new Map();
  const size = o.pageSize || 50;
  const mq = window.matchMedia ? window.matchMedia(PHONE) : { matches: false };

  const root = h('div', { class: 'dt' + (seen ? ' dt-sought' : ''), 'data-table': o.id });   // dt-sought: something's typed in its search
  const chips = h('div', { class: 'dt-chips', role: 'group', 'aria-label': t('table.status') });
  const search = h('input', { type: 'search', class: 'dt-search', placeholder: o.searchLabel || t('table.search'), 'aria-label': o.searchLabel || t('table.search'), value: st.q });
  const find = h('label', { class: 'dt-searchwrap' }, icon('search', 16), search);
  const colsBtn = h('button', { type: 'button', class: 'btn small ghost dt-colsbtn', 'aria-haspopup': 'true', 'aria-expanded': 'false' }, icon('columns', 14), o.colsLabel ? '' : ' ', o.colsLabel ? h('span', { text: o.colsLabel }) : h('span', { i18n: 'table.columns' }));
  const colsMenu = h('div', { class: 'dt-menu' + (o.colsNote ? ' dt-colsdrop' : ''), hidden: true, role: 'menu' });
  const picks = o.picker ? h('div', { class: 'dt-chips dt-picks', hidden: true }) : null;
  const bar = h('div', { class: 'dt-bar', hidden: true, role: 'region', 'aria-label': t('table.bulk') });
  const body = h('div', { class: 'dt-body', 'aria-live': 'polite' });
  const more = h('p', { class: 'dt-more' });
  const panel = h('aside', { class: 'dt-panel', hidden: true, role: 'dialog', 'aria-modal': 'false', tabindex: '-1' });
  let timer = null;
  const clearSearch = () => { clearTimeout(timer); search.value = ''; st.q = ''; load(true); search.focus(); };
  const count = h('b', { role: 'status' });
  const line = o.found ? h('div', { class: 'dt-found', hidden: true }, count, h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.clear', onclick: clearSearch })) : null;
  search.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => { st.q = search.value.trim(); load(true); }, 300); });

  // menus close on a tap outside
  const closeMenus = e => {
    root.querySelectorAll('.dt-menu').forEach(m => { if (!m.hidden && !m.parentNode.contains(e.target)) { m.hidden = true; const b = m.parentNode.querySelector('[aria-expanded]'); if (b) b.setAttribute('aria-expanded', 'false'); } });
  };
  document.addEventListener('click', closeMenus, true);
  const keys = e => { if (e.key === 'Escape') { if (!panel.hidden) closePanel(); root.querySelectorAll('.dt-menu').forEach(m => { m.hidden = true; const b = m.parentNode.querySelector('[aria-expanded]'); if (b) b.setAttribute('aria-expanded', 'false'); }); } };
  document.addEventListener('keydown', keys);
  const gone = new MutationObserver(() => { if (!root.isConnected) { document.removeEventListener('click', closeMenus, true); document.removeEventListener('keydown', keys); gone.disconnect(); } });
  setTimeout(() => { if (root.parentNode) gone.observe(document.body, { childList: true, subtree: true }); }, 0);

  const toggle = (btn, menu) => () => { const open = menu.hidden; root.querySelectorAll('.dt-menu').forEach(m => { m.hidden = true; }); menu.hidden = !open; btn.setAttribute('aria-expanded', open ? 'true' : 'false'); };
  colsBtn.addEventListener('click', toggle(colsBtn, colsMenu));
  // the columns in their chosen order; a column that can't be hidden stays first
  const ordered = () => {
    const pos = k => { const i = order.indexOf(k); return i < 0 ? 1000 + o.columns.findIndex(c => c.key === k) : i; };
    return o.columns.slice().sort((a, b) => (b.always ? 1 : 0) - (a.always ? 1 : 0) || pos(a.key) - pos(b.key));
  };
  const moveCol = (key, before) => {
    const keys = ordered().filter(c => !c.always).map(c => c.key).filter(k => k !== key);
    const at = before ? keys.indexOf(before) : keys.length;
    keys.splice(at < 0 ? keys.length : at, 0, key);
    order = keys; savePrefs(); draw();
  };
  let dragKey = null;
  function drawColsMenu() {
    const items = ordered().filter(c => !c.always).map((c, i, all) => {
      const item = h('div', { class: 'dt-menuitem dt-colitem', 'data-col': c.key, draggable: o.reorder ? 'true' : null },
        o.reorder ? h('span', { class: 'dt-grip', 'aria-hidden': 'true', text: '⋮⋮' }) : null,
        h('label', o.colsNote ? { class: 'switchrow' } : {}, o.colsNote ? h('span', { class: 'swlabel', text: c.label }) : null, h('input', { type: 'checkbox', checked: !hidden.has(c.key), onchange: e => {
          if (e.target.checked) hidden.delete(c.key); else hidden.add(c.key);
          savePrefs(); draw(); } }), o.colsNote ? h('span', { class: 'sw', 'aria-hidden': 'true' }) : [' ', c.label]),
        o.reorder && i > 0 ? h('button', { type: 'button', class: 'dt-up', 'aria-label': t('table.move_up', { name: c.label }), text: '↑',
          onclick: () => moveCol(c.key, all[i - 1].key) }) : null);
      if (o.reorder) {
        item.addEventListener('dragstart', e => { dragKey = c.key; item.classList.add('dragging'); if (e.dataTransfer) { e.dataTransfer.effectAllowed = 'move'; e.dataTransfer.setData('text/plain', c.key); } });
        item.addEventListener('dragend', () => { dragKey = null; item.classList.remove('dragging'); });
        item.addEventListener('dragover', e => { if (dragKey && dragKey !== c.key) { e.preventDefault(); item.classList.add('over'); } });
        item.addEventListener('dragleave', () => item.classList.remove('over'));
        item.addEventListener('drop', e => { e.preventDefault(); item.classList.remove('over'); if (dragKey && dragKey !== c.key) moveCol(dragKey, c.key); });
      }
      return item;
    });
    const reset = o.reorder || o.resize || o.colsNote ? h('button', { type: 'button', class: o.colsNote ? 'btn small ghost dt-reset' : 'link dt-reset', i18n: 'table.reset', onclick: () => {
      const d = defaultPrefs(o.columns); hidden = new Set(d.hidden); order = []; widths = {}; savePrefs(); draw(); } }) : null;
    colsMenu.replaceChildren(...items, o.colsNote ? h('div', { class: 'dt-colsend' }, h('span', { class: 'hint', text: o.colsNote }), reset) : reset);
  }

  function drawChips() {
    root.classList.toggle('dt-sought', !!seen);
    if (o.picker) {
      o.picker.draw(whole, picks);
      chips.hidden = !!seen; if (seen) picks.hidden = true;
      if (line) {
        line.hidden = !seen || failed || !data || !total;
        const says = line.hidden ? '' : o.found(total, seen);
        if (count.textContent !== says) count.textContent = says;   // said again only when it's new
      }
      return;
    }
    const counts = (data && data.counts) || {};
    const num = s => counts[s.key] != null ? h('span', { class: 'num', text: ' ' + counts[s.key] }) : null;
    const list = (o.statuses || []).map(s => s.still ? h('span', { class: 'chip dt-chip still', 'data-status': s.key }, s.label, num(s)) : h('button', { type: 'button', class: 'chip dt-chip' + (s.key === st.status ? ' on' : ''), 'aria-pressed': s.key === st.status ? 'true' : 'false', 'data-status': s.key,
      onclick: () => { if (st.status === s.key) return; st.status = s.key; untick(); load(true); } },
      s.label, num(s)));
    const filters = (o.filters || []).map(f => {
      const opts = data ? f.options(data) : [];
      if (!opts.length && !st.filters[f.key]) return null;
      const cur = opts.find(x => x[0] === st.filters[f.key]);
      const btn = h('button', { type: 'button', class: 'chip dt-chip dt-filter' + (cur ? ' on' : ''), 'aria-haspopup': 'true', 'aria-expanded': 'false', 'data-filter': f.key },
        cur ? `${f.label}: ${cur[1]}` : f.label, ' ▾');
      const menu = h('div', { class: 'dt-menu', hidden: true, role: 'menu' },
        [[null, t('table.any')], ...opts].map(([v, label]) => h('button', { type: 'button', class: 'dt-menuitem' + ((st.filters[f.key] || null) === v ? ' on' : ''), role: 'menuitemradio',
          'aria-checked': (st.filters[f.key] || null) === v ? 'true' : 'false',
          onclick: () => { if (v == null) delete st.filters[f.key]; else st.filters[f.key] = v; menu.hidden = true; untick(); load(true); } }, label)));
      btn.addEventListener('click', toggle(btn, menu));
      return h('span', { class: 'dt-menuwrap' }, btn, menu);
    });
    chips.replaceChildren(...list, ...filters.filter(Boolean));
  }

  const idOf = r => o.rowId ? o.rowId(r) : r.id;
  const visible = () => ordered().filter(c => c.always || !hidden.has(c.key));
  const bulkFor = r => (o.bulk || []).some(b => !b.applies || b.applies(r));
  // The tick boxes there are now, if any: the screen's own, or the bar's
  const ticks = () => o.ticks ? o.ticks() : o.bulk && o.bulk.length ? { picked, can: bulkFor, changed: () => { drawBar(); markRows(); } } : null;

  function tick(r) {
    const k = ticks(), id = idOf(r);
    if (!k) return null;
    if (!k.can(r)) return h('span', { class: 'dt-tick none' });
    return h('input', { type: 'checkbox', class: 'dt-tick', checked: k.picked.has(id), 'aria-label': t('table.select_row', { name: o.rowName ? o.rowName(r) : id }),
      onclick: e => e.stopPropagation(),
      onchange: e => { if (e.target.checked) k.picked.set(id, r); else k.picked.delete(id); k.changed(); const a = body.querySelector('.dt-all'); if (a && o.ticks) a.checked = rows.filter(k.can).every(x => k.picked.has(idOf(x))); } });
  }
  // Nobody stays ticked once the list is no longer the one they were ticked in
  function untick() { if (!picked.size) return; picked.clear(); body.querySelectorAll('.dt-tick').forEach(x => { x.checked = false; }); drawBar(); markRows(); }
  function markRows() { body.querySelectorAll('[data-id]').forEach(el => el.classList.toggle('picked', picked.has(el.getAttribute('data-id')))); }

  // drag a heading's right edge to change the column's width
  function sized(th, c) {
    if (widths[c.key]) th.style.width = th.style.minWidth = widths[c.key] + 'px';
    if (!o.resize) return th;
    const grip = h('span', { class: 'dt-resize', 'aria-hidden': 'true', 'data-resize': c.key });
    grip.addEventListener('pointerdown', e => {
      e.preventDefault(); e.stopPropagation();
      const x0 = e.clientX, w0 = th.getBoundingClientRect().width;
      grip.setPointerCapture && grip.setPointerCapture(e.pointerId);
      const move = ev => { const w = Math.max(60, Math.min(600, Math.round(w0 + ev.clientX - x0))); th.style.width = th.style.minWidth = w + 'px'; widths[c.key] = w; };
      const up = () => { grip.removeEventListener('pointermove', move); grip.removeEventListener('pointerup', up); savePrefs(); };
      grip.addEventListener('pointermove', move); grip.addEventListener('pointerup', up);
    });
    grip.addEventListener('click', e => e.stopPropagation());
    th.append(grip); th.classList.add('dt-sized');
    return th;
  }
  function sortHead(c) {
    if (!c.sort) return sized(h('th', { scope: 'col', class: 'dt-c-' + c.key, text: c.label }), c);
    const on = st.sort === c.sort;
    return sized(h('th', { scope: 'col', class: 'dt-c-' + c.key, 'aria-sort': on ? (st.dir === 'asc' ? 'ascending' : 'descending') : 'none' },
      h('button', { type: 'button', class: 'dt-sort' + (on ? ' on' : ''), 'data-sort': c.sort, onclick: () => {
        if (on) st.dir = st.dir === 'asc' ? 'desc' : 'asc'; else { st.sort = c.sort; st.dir = c.dir || 'asc'; }
        load(true); } }, c.label, ' ', h('span', { class: 'dt-arrow', 'aria-hidden': 'true', text: on ? (st.dir === 'asc' ? '↑' : '↓') : '↕' }))), c);
  }

  function rowActions(r) { const a = o.actions ? o.actions(r, ctxFor(r)) : null; return a && [].concat(a).filter(Boolean).length ? h('div', { class: 'dt-actions' }, a) : null; }

  function drawTable() {
    const cols = visible(), shows = cols.map(c => c.key);
    const k = ticks(), selectable = k ? rows.filter(k.can) : [];
    const all = selectable.length > 0 && selectable.every(r => k.picked.has(idOf(r)));
    const head = h('tr', {},
      k ? h('th', { class: 'dt-tickcol', scope: 'col' }, selectable.length ? h('input', { type: 'checkbox', class: 'dt-tick dt-all', checked: all, 'aria-label': t('table.select_all'),
        onchange: e => { selectable.forEach(r => { if (e.target.checked) k.picked.set(idOf(r), r); else k.picked.delete(idOf(r)); }); k.changed(); draw(); } }) : null) : null,
      cols.map(sortHead), o.actions ? h('th', { scope: 'col', class: 'dt-actcol' }, h('span', { class: 'sr', i18n: 'table.actions' })) : null);
    const tr = r => h('tr', { 'data-id': idOf(r), class: (picked.has(idOf(r)) ? 'picked ' : '') + (openId === idOf(r) ? 'open' : ''),
      onclick: e => { if (o.panel && !e.target.closest('a,button,input,select,label')) openPanel(r); } },
      k ? h('td', { class: 'dt-tickcol' }, tick(r)) : null,
      cols.map((c, i) => h('td', { class: 'dt-c-' + c.key }, i === 0 && o.panel ? h('button', { type: 'button', class: 'dt-open', onclick: () => openPanel(r) }, c.cell(r, shows)) : c.cell(r, shows))),
      o.actions ? h('td', { class: 'dt-actcol' }, rowActions(r)) : null);
    return h('div', { class: 'tablewrap dt-wrap' }, h('table', { class: 'dt-table' }, h('thead', {}, head), h('tbody', {}, rows.map(tr))));
  }

  function drawPhone() {
    const sortable = o.phoneSort === false ? [] : o.columns.filter(c => c.sort);
    const sel = sortable.length ? h('label', { class: 'dt-phonesort' }, h('span', { class: 'hint', i18n: 'table.sort_by' }),
      h('select', { onchange: e => { const [k, d] = e.target.value.split(':'); st.sort = k; st.dir = d; load(true); } },
        sortable.flatMap(c => ['asc', 'desc'].map(d => h('option', { value: c.sort + ':' + d, selected: st.sort === c.sort && st.dir === d,
          text: `${c.label} ${d === 'asc' ? '↑' : '↓'}` }))))) : null;
    const li = r => h('li', { class: 'dt-prow' + (picked.has(idOf(r)) ? ' picked' : ''), 'data-id': idOf(r) },
      tick(r),
      h('div', { class: 'dt-pmain' },
        o.panel ? h('button', { type: 'button', class: 'dt-open', onclick: () => openPanel(r) }, o.columns[0].cell(r, o.phoneShows || [])) : o.columns[0].cell(r, o.phoneShows || []),
        o.phone ? o.phone(r) : null,
        rowActions(r)));
    return [sel, h('ul', { class: 'plain dt-phone' }, rows.map(li))];
  }

  // The bulk actions can change after the table is drawn (a screen adds one once a lookup answers): redraw the bar,
  // keeping focus on the same action. Not while one is running; that waits until it's done.
  let barStale = false;
  function redrawBar() {
    if (bar.querySelector('[data-busy]')) { barStale = true; return; }
    barStale = false;
    const f = document.activeElement, k = f && bar.contains(f) ? f.dataset.bulk : null;
    drawBar();
    const again = k && bar.querySelector(`[data-bulk="${k}"]`);
    if (again) again.focus();
  }
  function drawBar() {
    const list = [...picked.values()];
    if (!list.length || !o.bulk) { bar.hidden = true; bar.replaceChildren(); return; }
    bar.hidden = false;
    bar.replaceChildren(h('span', { class: 'dt-count', text: t('table.selected', { count: list.length }) }),
      h('div', { class: 'dt-barbtns' },
        o.bulk.map(b => { const these = list.filter(r => !b.applies || b.applies(r)); return these.length ? h('button', { type: 'button', class: 'btn small' + (b.primary ? '' : ' ghost'), 'data-bulk': b.key,
          // a second press while it runs does nothing (not disabled, which would drop focus); a run that answers 'cancel'
          // did nothing: the selection stays and focus comes back to the button
          onclick: async e => { const btn = e.currentTarget; if (btn.dataset.busy) return; btn.dataset.busy = '1'; let r;
            try { r = await b.run(these, list); } finally { delete btn.dataset.busy; }
            if (r === 'cancel') { if (btn.isConnected) btn.focus(); if (barStale) redrawBar(); return; }
            untick(); load(false); } }, b.label(these.length)) : null; }),
        h('button', { type: 'button', class: 'btn small ghost dt-clear', i18n: 'table.clear', onclick: () => { picked.clear(); draw(); } })));
  }

  function draw() {
    drawChips(); drawColsMenu(); drawBar();
    if (failed && o.picker) return;   // couldn't be read: that stays said, never the list from before
    const nobody = !rows.length && o.none ? o.none() : null;
    const onChip = !!nobody && [chips, find].some(x => x.contains(document.activeElement));   // they go, so the focus moves on
    root.classList.toggle('dt-nobody', !!nobody); root.classList.toggle('dt-nonefound', !rows.length && !!seen && !!o.noneFound);
    if (nobody) { body.replaceChildren(nobody); if (onChip) body.querySelector('a[href],button').focus({ preventScroll: true }); }
    else if (!rows.length && seen && o.noneFound) body.replaceChildren(o.noneFound(seen, clearSearch));
    else if (!rows.length) body.replaceChildren(h('p', { class: 'typed dt-empty', text: o.empty ? o.empty(st) : t('table.empty') }));
    else body.replaceChildren(...[].concat(mq.matches ? drawPhone() : drawTable()));
    const showing = !rows.length ? null : o.showing ? o.showing(rows.length, total) : o.picker && rows.length >= total ? null : t('table.showing', { shown: rows.length, total });
    more.replaceChildren(showing ? h('span', { class: 'hint', text: showing }) : '',
      rows.length < total ? [' ', h('button', { type: 'button', class: 'btn small ghost', i18n: 'table.more', onclick: () => load(false, true) })] : null);
  }

  // ctx given to actions and the panel: reload the list, close the panel, the table's state
  const ctxFor = r => ({ reload: () => load(false), close: closePanel, open: () => openPanel(r), state: st, row: r, refreshPanel: () => { if (openId === idOf(r)) openPanel(r); } });
  function openPanel(r) {
    openId = idOf(r);
    panel.hidden = false;
    panel.classList.toggle('sheet', mq.matches);
    panel.replaceChildren(h('div', { class: 'dt-panelhead' }, h('button', { type: 'button', class: 'iconbtn dt-close', 'aria-label': t('table.close'), onclick: closePanel }, icon('x', 18))),
      o.panel(r, ctxFor(r)));
    root.classList.add('withpanel');
    markOpen(); panel.focus();
  }
  function closePanel() { openId = null; panel.hidden = true; panel.replaceChildren(); root.classList.remove('withpanel'); markOpen(); }
  function markOpen() { body.querySelectorAll('tr[data-id]').forEach(el => el.classList.toggle('open', el.getAttribute('data-id') === openId)); }

  async function load(reset, append) {
    if (busy && (append || !o.picker)) return;   // with a picker the last pick wins: an answer to an earlier one is dropped
    busy = true; const at = ++asked, still = () => at === asked;
    if (reset) { offset = 0; closePanel(); }
    const limit = append ? size : Math.max(size, reset ? size : rows.length || size);
    const from = append ? rows.length : 0, q = st.q, aside = !!o.picker && !!q;   // aside: what's picked waits while something's typed
    if (aside) o.picker.aside();
    root.setAttribute('aria-busy', 'true');
    let got = null;
    try { got = await o.fetch({ status: st.status, q, filters: aside ? {} : st.filters, sort: st.sort, dir: st.dir, limit, offset: from }, still); }
    catch (e) { got = null; }
    if (!still()) return;
    busy = false; failed = !got; root.removeAttribute('aria-busy');
    seen = q; if (got && !q) whole = got;
    // a screen can say more, with Try again (o.failed gets the retry); a failed load never looks like an empty list
    if (!got) { untick(); drawChips(); if (o.picker) more.replaceChildren(); root.classList.remove('dt-nonefound'); body.replaceChildren(o.failed ? o.failed(() => load(false)) : h('p', { class: 'typed', i18n: 'common.error' })); return; }
    data = got; total = got.total || 0;
    rows = append ? rows.concat(got.rows || []) : (got.rows || []);
    for (const id of [...picked.keys()]) if (!rows.some(r => idOf(r) === id)) picked.delete(id);
    if (o.onData) o.onData(got);
    draw();
    if (openId) { const r = rows.find(x => idOf(x) === openId); if (r) openPanel(r); else closePanel(); }
  }
  if (mq.addEventListener) mq.addEventListener('change', () => { if (root.isConnected) draw(); });

  if (o.picker) {
    o.picker.start({ root, state: st, fresh: () => !busy && !failed, set: filters => { st.filters = filters; untick(); load(true); drawChips(); } });
    chips.append(...o.picker.row);
  }
  // with a picker the search comes first, over the chips
  root.append(...(o.picker ? [find, chips, picks, line] : o.top ? [find] : [chips]).filter(Boolean),
    h('div', { class: 'dt-tools' }, o.picker || o.top ? null : find,
      o.tools || null, h('span', { class: 'dt-menuwrap' }, colsBtn, colsMenu)),
    bar, body, more, panel, o.picker ? o.picker.box : '');
  root.reload = () => load(false);
  root.bulkChanged = redrawBar;
  root.redraw = draw;
  root.state = st;
  load(true);
  return root;
}

// Small helpers the screens share.
export function statusPill(key, label, waiting) { return h('span', { class: 'st' + (waiting ? ' w' : ''), 'data-st': key, text: label }); }
export function kv(label, value) { return value == null || value === '' ? null : h('div', { class: 'dt-kv' }, h('div', { class: 'lbl', text: label }), h('div', {}, value)); }
