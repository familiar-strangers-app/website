// App admin → Reports (new-look 58 part 3): what members report about each other. The app owner's account only: a staff
// admin has no line in the menu and is sent to Join requests, as from Private events. app.js loads this file with
// import() once the page opens, after the code check.
import './release.js?v=20261230192614';   // first: stops here if this file is from a newer release than the app that asked
import { h, icon } from './lib.js?v=20261230192614';
import { t } from './i18n.js?v=20261230192614';
import { avatar } from './media.js?v=20261230192614';
import { read, sendSame } from './db.js?v=20261230192614';
import { dayMonth, shortTime } from './pubhead.js?v=20261230192614';

// From app.js: { rpc, here, flash, isAdmin, isOffice, openReports, recount }. rpc(fn, args, signal) is the database call
// behind the 30-minute idle check: never import the client here. openReports(n) is the number beside Reports in the menu,
// recount() reads it again.
let ctx = null, rpc = null;
export function initReports(c) { ctx = c; rpc = c.rpc; }

const SIZE = 50, STATUSES = ['open', 'done', 'all'], REASONS = ['unwanted', 'unsafe', 'pretending', 'other'];
const PHONE = '(max-width: 700px)';
const nameOf = n => n || t('net.former_member');
const reasonOf = r => t('reports.reason_' + (REASONS.includes(r) ? r : 'other'));
const isToday = d => new Date(d).toDateString() === new Date().toDateString();
const dayOf = d => isToday(d) ? t('cal.today') : dayMonth(d);
const timeOf = d => isToday(d) ? t('reports.today_at', { time: shortTime(d) }) : t('reports.day_at', { date: dayMonth(d), time: shortTime(d) });
const statusOf = r => h('span', { class: 'pill small', 'data-st': r.status, i18n: 'reports.st_' + r.status });
const marks = r => h('span', { class: 'reportmarks' }, statusOf(r), r.new ? [' ', h('span', { class: 'bdg', i18n: 'feedback.new' })] : null);
const notAllowed = e => !!e && (e.code === '42501' || /not allowed|admins only/i.test(e.message || ''));

export async function reportsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  if (!ctx.isOffice()) { location.hash = '#/admin'; return; }
  const st = { status: 'all', sort: 'sent_at', dir: 'desc' };
  let rows = [], total = 0, counts = {}, turn = 0, ready = false;
  const body = h('div', { class: 'reportlist' });
  // Asked only while this page is up: the idle lock takes its place without an answer, and another try would draw the lock again
  const live = () => nav.live() && body.isConnected;
  const asked = call => signal => live() ? call(signal) : new Promise(() => {});

  const chip = Object.fromEntries(STATUSES.map(k => [k, h('button', { type: 'button', class: 'dt-chip', 'data-status': k,
    onclick: () => { if (st.status !== k) { st.status = k; load(); } } })]));
  const drawChips = () => STATUSES.forEach(k => {
    chip[k].textContent = t(k === 'all' ? 'admin.all' : 'reports.st_' + k) + (counts[k] == null ? '' : ' ' + counts[k]);
    chip[k].classList.toggle('on', st.status === k); chip[k].setAttribute('aria-pressed', String(st.status === k));
  });

  const COLS = [['about', 'reports.col_about'], ['reason', 'reports.whats_wrong'], ['from', 'reports.col_from'], ['sent_at', 'feedback.col_sent'], ['status', 'table.status']];
  const head = ([key, label]) => {
    const on = st.sort === key;
    return h('th', { scope: 'col', 'aria-sort': on ? (st.dir === 'asc' ? 'ascending' : 'descending') : 'none' },
      h('button', { type: 'button', class: 'dt-sort', 'data-sort': key, onclick: () => {
        if (on) st.dir = st.dir === 'asc' ? 'desc' : 'asc'; else { st.sort = key; st.dir = key === 'sent_at' ? 'desc' : 'asc'; }
        load({ focus: `[data-sort="${key}"]` }); } }, t(label), on ? h('span', { 'aria-hidden': 'true', text: st.dir === 'asc' ? ' ↑' : ' ↓' }) : null));
  };
  const opener = r => h('button', { type: 'button', class: 'reportname', 'aria-haspopup': 'dialog', text: nameOf(r.about), onclick: () => openReport(r) });
  const mq = window.matchMedia(PHONE);
  const table = () => h('div', { class: 'tablewrap' }, h('table', { class: 'dt-table' }, h('thead', {}, h('tr', {}, COLS.map(head))),
    h('tbody', {}, rows.map(r => h('tr', { 'data-id': r.id }, h('td', {}, opener(r)), h('td', { text: reasonOf(r.reason) }), h('td', { text: nameOf(r.from) }),
      h('td', { text: dayOf(r.sent_at) }), h('td', {}, marks(r)))))));
  const stack = () => h('ul', { class: 'plain' }, rows.map(r => h('li', { 'data-id': r.id }, opener(r), h('div', { class: 'reportwhy', text: reasonOf(r.reason) }),
    h('div', { class: 'hint small', text: t('reports.from', { name: nameOf(r.from), when: dayOf(r.sent_at) }) }), h('div', {}, marks(r)))));
  const rowOf = id => [...body.querySelectorAll('[data-id]')].find(el => el.dataset.id === id);
  const toRow = id => { const el = rowOf(id); (el ? el.querySelector('.reportname') : chip[st.status]).focus(); };
  // Draws the list as it stands. Focus that was on a report stays on it, or goes to the chip when it has left the list
  function draw() {
    const at = body.contains(document.activeElement) ? document.activeElement.closest('[data-id]') : null;
    drawList();
    if (at) toRow(at.dataset.id);
  }
  function drawList() {
    drawChips();
    if (!rows.length && total) { load(); return; }   // the last one shown was marked done, and there are more
    if (!rows.length) { body.replaceChildren(h('p', { class: 'reportnone', role: 'status', i18n: 'reports.none' })); return; }
    const said = h('span', { class: 'warn', role: 'alert' });
    body.replaceChildren(mq.matches ? stack() : table(), rows.length < total ? h('p', { class: 'dt-more' },
      h('span', { class: 'hint', text: t('table.showing', { shown: rows.length, total }) }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'table.more', onclick: e => { said.textContent = ''; e.currentTarget.setAttribute('aria-busy', 'true'); load({ more: true, said }); } }), said) : '');
  }
  const turned = () => { if (!live()) mq.removeEventListener('change', turned); else if (ready) draw(); };
  mq.addEventListener('change', turned);

  async function load({ more, said, focus } = {}) {
    const mine = ++turn, from = more ? rows.length : 0;
    drawChips();
    if (!more) { ready = false; body.replaceChildren(h('p', { class: 'hint', role: 'status', i18n: 'common.loading' })); }
    const r = await read(asked(s => rpc('admin_reports_page', { p_status: st.status, p_sort: st.sort, p_dir: st.dir, p_limit: SIZE, p_offset: from }, s)));
    if (mine !== turn || !live()) return;
    const d = r.data;
    if (r.state !== 'answered' || !d || !Array.isArray(d.rows)) {   // never an empty list
      console.error(r.error);
      const no = notAllowed(r.error), words = t(no ? 'aflags.not_allowed' : 'reports.load_failed');
      if (more) { said.textContent = words; body.querySelector('[aria-busy]').removeAttribute('aria-busy'); return; }
      body.replaceChildren(h('div', { role: 'alert' }, h('p', { text: words }),
        no ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { chip[st.status].focus(); load(); } }))));
      return;
    }
    const last = rows.length, fresh = more ? d.rows.filter(x => !rows.some(y => y.id === x.id)) : d.rows;
    rows = more ? rows.concat(fresh) : fresh; total = d.total || 0; counts = d.counts || {}; ready = true;
    if (counts.open != null) ctx.openReports(counts.open);
    draw();
    if (document.querySelector('dialog[open]')) return;
    const to = more ? fresh.length && body.querySelectorAll('.reportname')[last] : focus && body.querySelector(focus);
    if (to) to.focus({ preventScroll: true });
  }

  // How a report stands now, on its row, the chips and the menu, without reading the list again
  function stands(row, status) {
    row.new = false;
    if (row.status !== status) {
      if (counts[row.status] != null) counts[row.status]--;
      if (counts[status] != null) counts[status]++;
      row.status = status;
      if (st.status !== 'all' && st.status !== status) { rows = rows.filter(x => x !== row); total--; }
      if (counts.open != null) ctx.openReports(counts.open);
    }
    if (ready) draw();
  }

  // One report, over the list. It sits inside the page, so whatever takes the page's place (the idle lock, another
  // address) takes it too. Opening is asked once per press and never tried again by itself: each is a line in the admin log.
  function openReport(row) {
    let gone = false, marking = false;
    const who = h('div', { class: 'reportwho' }), inside = h('div', {});
    const x = h('button', { type: 'button', class: 'iconbtn dlgx', 'aria-label': t('common.close'), onclick: () => dlg.close() }, icon('x', 16));
    const dlg = h('dialog', { class: 'reportdlg', 'aria-labelledby': 'report-about' }, h('div', { class: 'reporttop' }, who, x), inside);
    const face = d => who.replaceChildren(avatar({ name: d.about, avatar_path: d.avatar_path }), h('div', {}, h('h2', { id: 'report-about', text: nameOf(d.about) }),
      d.about_line ? h('div', { class: 'hint small', text: d.about_line }) : null));
    dlg.addEventListener('close', () => {
      dlg.remove();
      if (gone) load();
      toRow(row.id);
    });

    async function fill() {
      inside.replaceChildren(h('p', { class: 'hint', role: 'status', i18n: 'common.loading' }));
      const r = await read(asked(s => rpc('admin_report_open', { p_id: row.id }, s)), { tries: 1 });
      if (!live()) return;
      const d = r.data;
      if (r.state !== 'answered' || !d || !d.id) {
        console.error(r.error);
        gone = !!r.error && r.error.code === 'P0002';
        const no = notAllowed(r.error);
        if (!dlg.isConnected) { if (gone) load(); return; }
        inside.replaceChildren(h('div', { role: 'alert' }, h('p', { i18n: gone ? 'reports.gone' : no ? 'aflags.not_allowed' : 'reports.open_failed' }),
          gone || no ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { x.focus(); fill(); } }))));
        return;
      }
      stands(row, d.status);
      if (dlg.isConnected) { face(d); show(d); }
    }

    function show(d) {
      const times = d.reported === 2 ? t('reports.twice') : t('reports.times', { count: d.reported });
      const blocks = d.blocked_by ? t('reports.blocked_by', { count: d.blocked_by }) : t('reports.blocked_none');
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const done = h('button', { type: 'button', class: 'btn withsax', onclick: () => markDone(done, said) }, icon('sax', 20), h('span', { i18n: 'reports.mark_done' }));
      inside.replaceChildren(h('div', { class: 'lbl', i18n: 'reports.whats_wrong' }), h('strong', { text: reasonOf(d.reason) }),
        d.note ? h('p', { class: 'reportnote', text: t('reports.quote', { note: d.note }) }) : '',
        h('div', { class: 'hint small reportfrom', text: t('reports.from', { name: nameOf(d.from), when: timeOf(d.sent_at) }) }),
        h('div', { class: 'lbl', text: t('reports.about_person', { name: d.about_first || nameOf(d.about) }) }), h('div', { text: times + ' · ' + blocks }),
        ...(d.status === 'done' ? [h('p', { class: 'reportstate' }, statusOf(d))]
          : [h('p', { class: 'hint small', i18n: 'reports.not_told' }), h('div', { class: 'reportend' }, said, done)]));
    }

    // Marking one twice changes nothing, so a try with no answer is made again. The pop-up can be closed meanwhile.
    async function markDone(btn, said) {
      if (marking) return;
      marking = true; btn.setAttribute('aria-busy', 'true'); said.hidden = true;
      const r = await sendSame(asked(s => rpc('admin_report_done', { p_id: row.id }, s)));
      marking = false; btn.removeAttribute('aria-busy');
      const ok = r.state === 'answered' && r.data && r.data.state === 'done';
      if (!live()) { if (ok) ctx.recount(); return; }
      if (ok) { stands(row, 'done'); if (dlg.isConnected) dlg.close(); return; }
      console.error(r.error);
      gone = !!r.error && r.error.code === 'P0002';
      const words = gone ? t('reports.gone') : notAllowed(r.error) ? t('aflags.not_allowed') : t('reports.done_failed', { name: nameOf(row.about) });
      if (!dlg.isConnected) { ctx.flash(words, 'bad'); if (gone) load(); return; }
      said.textContent = words; said.hidden = false;
    }

    face(row);
    body.after(dlg);
    dlg.showModal(); x.focus();
    fill();
  }

  page(h('section', { class: 'card pinned wide reports' }, h('h1', { i18n: 'reports.heading' }), h('p', { i18n: 'reports.intro' }),
    h('div', { class: 'dt-chips', role: 'group', 'aria-label': t('table.status') }, STATUSES.map(k => chip[k])), body));
  await load();
}
