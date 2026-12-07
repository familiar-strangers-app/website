// The shared table part (7b PR 2; canvas row "Approvals as tables (7 Dec)", brief section 7). One part for every list
// that waits on someone, and for Contacts later (7c):
//   * status chips first, with counts (the first is the default, usually Waiting), then filter menus;
//   * search, sortable headings and the Table columns menu (choices saved per person on this device);
//   * tick boxes and a black bar for bulk actions: the main one pink; anything that can't be undone never runs in bulk
//     (give it as a row action with `danger: true`, which draws a red outline);
//   * done rows stay (the screen's own status cell shows who decided and when), with Undo as a row action where safe;
//   * clicking a row opens a side panel (desktop) or a full-screen sheet (phone); on a phone rows stack with their buttons.
// Sorting, filtering, search and paging happen on the server: `fetch` gets { status, q, filters, sort, dir, limit, offset }
// and returns { counts, total, rows }. Everything is drawn with h(), so nothing from the database is put on the page as HTML.
import { h, icon } from './lib.js?v=20261207180019';
import { t } from './i18n.js?v=20261207180019';

const memory = {};    // per table id: status, search, filters, sort, dir (kept while the app is open)
const PHONE = '(max-width: 700px)';

function savedCols(key, cols) {
  try { const v = JSON.parse(localStorage.getItem(key) || 'null'); if (Array.isArray(v)) return new Set(v.filter(k => cols.some(c => c.key === k))); } catch (e) { /* ignore */ }
  return new Set(cols.filter(c => c.hidden).map(c => c.key));
}

// opts: { id, user, statuses: [{ key, label }], filters: [{ key, label, options: data => [[value, label]] }], searchLabel,
//   columns: [{ key, label, sort, cell: row => node, hidden, always, width }], sort: { key, dir }, pageSize,
//   fetch: async state => ({ counts, total, rows }), rowId, rowName, actions: row => [nodes], phone: row => node,
//   panel: (row, ctx) => node, bulk: [{ key, label: n => text, primary, applies: row => bool, run: async rows => {} }],
//   empty: status => text, onData: data => {} }
export function dataTable(o) {
  const st = memory[o.id] = memory[o.id] || { status: o.statuses ? o.statuses[0].key : null, q: '', filters: {}, sort: (o.sort || {}).key || null, dir: (o.sort || {}).dir || 'desc' };
  if (o.status) st.status = o.status;
  const colKey = 'fs_cols:' + o.id + ':' + (o.user || '');
  let hidden = savedCols(colKey, o.columns);
  let rows = [], total = 0, data = null, offset = 0, busy = false, openId = null;
  const picked = new Map();
  const size = o.pageSize || 50;
  const mq = window.matchMedia ? window.matchMedia(PHONE) : { matches: false };

  const root = h('div', { class: 'dt', 'data-table': o.id });
  const chips = h('div', { class: 'dt-chips', role: 'group', 'aria-label': t('table.status') });
  const search = h('input', { type: 'search', class: 'dt-search', placeholder: o.searchLabel || t('table.search'), 'aria-label': o.searchLabel || t('table.search'), value: st.q });
  const colsBtn = h('button', { type: 'button', class: 'btn small ghost dt-colsbtn', 'aria-haspopup': 'true', 'aria-expanded': 'false' }, icon('columns', 14), ' ', h('span', { i18n: 'table.columns' }));
  const colsMenu = h('div', { class: 'dt-menu', hidden: true, role: 'menu' });
  const bar = h('div', { class: 'dt-bar', hidden: true, role: 'region', 'aria-label': t('table.bulk') });
  const body = h('div', { class: 'dt-body', 'aria-live': 'polite' });
  const more = h('p', { class: 'dt-more' });
  const panel = h('aside', { class: 'dt-panel', hidden: true, role: 'dialog', 'aria-modal': 'false', tabindex: '-1' });
  let timer = null;
  search.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(() => { st.q = search.value.trim(); load(true); }, 300); });

  // menus close on a tap outside
  const closeMenus = e => {
    root.querySelectorAll('.dt-menu').forEach(m => { if (!m.hidden && !m.parentNode.contains(e.target)) { m.hidden = true; const b = m.parentNode.querySelector('[aria-expanded]'); if (b) b.setAttribute('aria-expanded', 'false'); } });
  };
  document.addEventListener('click', closeMenus, true);
  const keys = e => { if (e.key === 'Escape') { if (!panel.hidden) closePanel(); root.querySelectorAll('.dt-menu').forEach(m => { m.hidden = true; }); } };
  document.addEventListener('keydown', keys);
  const gone = new MutationObserver(() => { if (!root.isConnected) { document.removeEventListener('click', closeMenus, true); document.removeEventListener('keydown', keys); gone.disconnect(); } });
  setTimeout(() => { if (root.parentNode) gone.observe(document.body, { childList: true, subtree: true }); }, 0);

  const toggle = (btn, menu) => () => { const open = menu.hidden; root.querySelectorAll('.dt-menu').forEach(m => { m.hidden = true; }); menu.hidden = !open; btn.setAttribute('aria-expanded', open ? 'true' : 'false'); };
  colsBtn.addEventListener('click', toggle(colsBtn, colsMenu));
  function drawColsMenu() {
    colsMenu.replaceChildren(...o.columns.filter(c => !c.always).map(c => h('label', { class: 'dt-menuitem' },
      h('input', { type: 'checkbox', checked: !hidden.has(c.key), onchange: e => {
        if (e.target.checked) hidden.delete(c.key); else hidden.add(c.key);
        try { localStorage.setItem(colKey, JSON.stringify([...hidden])); } catch (err) { /* ignore */ }
        draw(); } }), ' ', c.label)));
  }

  function drawChips() {
    const counts = (data && data.counts) || {};
    const list = (o.statuses || []).map(s => h('button', { type: 'button', class: 'chip dt-chip' + (s.key === st.status ? ' on' : ''), 'aria-pressed': s.key === st.status ? 'true' : 'false', 'data-status': s.key,
      onclick: () => { if (st.status === s.key) return; st.status = s.key; picked.clear(); load(true); } },
      s.label, counts[s.key] != null ? h('span', { class: 'num', text: ' ' + counts[s.key] }) : null));
    const filters = (o.filters || []).map(f => {
      const opts = data ? f.options(data) : [];
      if (!opts.length && !st.filters[f.key]) return null;
      const cur = opts.find(x => x[0] === st.filters[f.key]);
      const btn = h('button', { type: 'button', class: 'chip dt-chip dt-filter' + (cur ? ' on' : ''), 'aria-haspopup': 'true', 'aria-expanded': 'false', 'data-filter': f.key },
        cur ? `${f.label}: ${cur[1]}` : f.label, ' ▾');
      const menu = h('div', { class: 'dt-menu', hidden: true, role: 'menu' },
        [[null, t('table.any')], ...opts].map(([v, label]) => h('button', { type: 'button', class: 'dt-menuitem' + ((st.filters[f.key] || null) === v ? ' on' : ''), role: 'menuitemradio',
          'aria-checked': (st.filters[f.key] || null) === v ? 'true' : 'false',
          onclick: () => { if (v == null) delete st.filters[f.key]; else st.filters[f.key] = v; menu.hidden = true; picked.clear(); load(true); } }, label)));
      btn.addEventListener('click', toggle(btn, menu));
      return h('span', { class: 'dt-menuwrap' }, btn, menu);
    });
    chips.replaceChildren(...list, ...filters.filter(Boolean));
  }

  const idOf = r => o.rowId ? o.rowId(r) : r.id;
  const visible = () => o.columns.filter(c => c.always || !hidden.has(c.key));
  const bulkFor = r => (o.bulk || []).some(b => !b.applies || b.applies(r));

  function tick(r) {
    if (!o.bulk || !o.bulk.length) return null;
    const id = idOf(r);
    if (!bulkFor(r)) return h('span', { class: 'dt-tick none' });
    return h('input', { type: 'checkbox', class: 'dt-tick', checked: picked.has(id), 'aria-label': t('table.select_row', { name: o.rowName ? o.rowName(r) : id }),
      onclick: e => e.stopPropagation(),
      onchange: e => { if (e.target.checked) picked.set(id, r); else picked.delete(id); drawBar(); markRows(); } });
  }
  function markRows() { body.querySelectorAll('[data-id]').forEach(el => el.classList.toggle('picked', picked.has(el.getAttribute('data-id')))); }

  function sortHead(c) {
    if (!c.sort) return h('th', { scope: 'col', text: c.label });
    const on = st.sort === c.sort;
    return h('th', { scope: 'col', 'aria-sort': on ? (st.dir === 'asc' ? 'ascending' : 'descending') : 'none' },
      h('button', { type: 'button', class: 'dt-sort' + (on ? ' on' : ''), 'data-sort': c.sort, onclick: () => {
        if (on) st.dir = st.dir === 'asc' ? 'desc' : 'asc'; else { st.sort = c.sort; st.dir = c.dir || 'asc'; }
        load(true); } }, c.label, ' ', h('span', { class: 'dt-arrow', 'aria-hidden': 'true', text: on ? (st.dir === 'asc' ? '↑' : '↓') : '↕' })));
  }

  function rowActions(r) { const a = o.actions ? o.actions(r, ctxFor(r)) : null; return a && [].concat(a).filter(Boolean).length ? h('div', { class: 'dt-actions' }, a) : null; }

  function drawTable() {
    const cols = visible();
    const selectable = rows.filter(bulkFor);
    const all = selectable.length > 0 && selectable.every(r => picked.has(idOf(r)));
    const head = h('tr', {},
      o.bulk && o.bulk.length ? h('th', { class: 'dt-tickcol', scope: 'col' }, selectable.length ? h('input', { type: 'checkbox', class: 'dt-tick dt-all', checked: all, 'aria-label': t('table.select_all'),
        onchange: e => { selectable.forEach(r => { if (e.target.checked) picked.set(idOf(r), r); else picked.delete(idOf(r)); }); draw(); } }) : null) : null,
      cols.map(sortHead), o.actions ? h('th', { scope: 'col', class: 'dt-actcol' }, h('span', { class: 'sr', i18n: 'table.actions' })) : null);
    const tr = r => h('tr', { 'data-id': idOf(r), class: (picked.has(idOf(r)) ? 'picked ' : '') + (openId === idOf(r) ? 'open' : ''),
      onclick: e => { if (o.panel && !e.target.closest('a,button,input,select,label')) openPanel(r); } },
      o.bulk && o.bulk.length ? h('td', { class: 'dt-tickcol' }, tick(r)) : null,
      cols.map((c, i) => h('td', { class: 'dt-c-' + c.key }, i === 0 && o.panel ? h('button', { type: 'button', class: 'dt-open', onclick: () => openPanel(r) }, c.cell(r)) : c.cell(r))),
      o.actions ? h('td', { class: 'dt-actcol' }, rowActions(r)) : null);
    return h('div', { class: 'tablewrap dt-wrap' }, h('table', { class: 'dt-table' }, h('thead', {}, head), h('tbody', {}, rows.map(tr))));
  }

  function drawPhone() {
    const sortable = o.columns.filter(c => c.sort);
    const sel = sortable.length ? h('label', { class: 'dt-phonesort' }, h('span', { class: 'hint', i18n: 'table.sort_by' }),
      h('select', { onchange: e => { const [k, d] = e.target.value.split(':'); st.sort = k; st.dir = d; load(true); } },
        sortable.flatMap(c => ['asc', 'desc'].map(d => h('option', { value: c.sort + ':' + d, selected: st.sort === c.sort && st.dir === d,
          text: `${c.label} ${d === 'asc' ? '↑' : '↓'}` }))))) : null;
    const li = r => h('li', { class: 'dt-prow' + (picked.has(idOf(r)) ? ' picked' : ''), 'data-id': idOf(r) },
      tick(r),
      h('div', { class: 'dt-pmain' },
        o.panel ? h('button', { type: 'button', class: 'dt-open', onclick: () => openPanel(r) }, o.columns[0].cell(r)) : o.columns[0].cell(r),
        o.phone ? o.phone(r) : null,
        rowActions(r)));
    return [sel, h('ul', { class: 'plain dt-phone' }, rows.map(li))];
  }

  function drawBar() {
    const list = [...picked.values()];
    if (!list.length || !o.bulk) { bar.hidden = true; bar.replaceChildren(); return; }
    bar.hidden = false;
    bar.replaceChildren(h('span', { class: 'dt-count', text: t('table.selected', { count: list.length }) }),
      h('div', { class: 'dt-barbtns' },
        o.bulk.map(b => { const these = list.filter(r => !b.applies || b.applies(r)); return these.length ? h('button', { type: 'button', class: 'btn small' + (b.primary ? '' : ' ghost'), 'data-bulk': b.key,
          onclick: async e => { e.target.disabled = true; try { await b.run(these); } finally { e.target.disabled = false; } picked.clear(); load(false); } }, b.label(these.length)) : null; }),
        h('button', { type: 'button', class: 'btn small ghost dt-clear', i18n: 'table.clear', onclick: () => { picked.clear(); draw(); } })));
  }

  function draw() {
    drawChips(); drawColsMenu(); drawBar();
    if (!rows.length) body.replaceChildren(h('p', { class: 'typed dt-empty', text: o.empty ? o.empty(st) : t('table.empty') }));
    else body.replaceChildren(...[].concat(mq.matches ? drawPhone() : drawTable()));
    more.replaceChildren(rows.length ? h('span', { class: 'hint', text: t('table.showing', { shown: rows.length, total }) }) : '',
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
    if (busy) return; busy = true;
    if (reset) { offset = 0; closePanel(); }
    const limit = append ? size : Math.max(size, reset ? size : rows.length || size);
    const from = append ? rows.length : 0;
    root.setAttribute('aria-busy', 'true');
    let got = null;
    try { got = await o.fetch({ status: st.status, q: st.q, filters: st.filters, sort: st.sort, dir: st.dir, limit, offset: from }); }
    catch (e) { got = null; }
    busy = false; root.removeAttribute('aria-busy');
    if (!got) { body.replaceChildren(h('p', { class: 'typed', i18n: 'common.error' })); return; }
    data = got; total = got.total || 0;
    rows = append ? rows.concat(got.rows || []) : (got.rows || []);
    for (const id of [...picked.keys()]) if (!rows.some(r => idOf(r) === id)) picked.delete(id);
    if (o.onData) o.onData(got);
    draw();
    if (openId) { const r = rows.find(x => idOf(x) === openId); if (r) openPanel(r); else closePanel(); }
  }
  if (mq.addEventListener) mq.addEventListener('change', () => { if (root.isConnected) draw(); });

  root.append(chips,
    h('div', { class: 'dt-tools' }, h('label', { class: 'dt-searchwrap' }, icon('search', 16), search),
      h('span', { class: 'dt-menuwrap' }, colsBtn, colsMenu)),
    bar, body, more, panel);
  root.reload = () => load(false);
  load(true);
  return root;
}

// Small helpers the screens share.
export function statusPill(key, label, waiting) { return h('span', { class: 'st' + (waiting ? ' w' : ''), 'data-st': key, text: label }); }
export function kv(label, value) { return value == null || value === '' ? null : h('div', { class: 'dt-kv' }, h('div', { class: 'lbl', text: label }), h('div', {}, value)); }
