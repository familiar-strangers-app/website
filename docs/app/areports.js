// App admin → Reports (new-look 58 part 3): what members report about each other. The app owner's account only: a staff
// admin has no line in the menu and is sent to Join requests, as from Private events. app.js loads this file with
// import() once the page opens, after the code check.
import './release.js?v=20270102182902';   // first: stops here if this file is from a newer release than the app that asked
import { appDialog, h, icon, land, skipDoubleTap } from './lib.js?v=20270102182902';
import { t, locale } from './i18n.js?v=20270102182902';
import { avatar } from './media.js?v=20270102182902';
import { read, sameMember, sendSame } from './db.js?v=20270102182902';
import { dayMonth, shortTime, deletedOn, fullDay } from './pubhead.js?v=20270102182902';

// From app.js: { rpc, here, flash, andList, isAdmin, isOffice, openReports, recount, guard }. rpc(fn, args, signal) is the database call
// behind the 30-minute idle check: never import the client here. openReports(n) is the number beside Reports in the menu
// (null: not known), recount() reads it again. guard(f): leaving the page asks first while f() is true; guard(null, f) stops that.
let ctx = null, rpc = null;
export function initReports(c) { ctx = c; rpc = c.rpc; }

const SIZE = 50, MOST = 200, STATUSES = ['open', 'hold', 'done', 'all'], MESSAGE_MOST = 2000, REASONS = ['unwanted', 'unsafe', 'pretending', 'other'];
const PHONE = '(max-width: 700px)', MENU = '(min-width: 900px)';   // MENU: the menu is beside the page
const nameOf = n => n || t('net.former_member');
const reasonOf = r => t('reports.reason_' + (REASONS.includes(r) ? r : 'other'));
const isToday = d => new Date(d).toDateString() === new Date().toDateString();
const dayOf = d => isToday(d) ? t('cal.today') : dayMonth(d);
const timeOf = d => isToday(d) ? t('reports.today_at', { time: shortTime(d) }) : t('reports.day_at', { date: dayMonth(d), time: shortTime(d) });
// A hold kept after its account was deleted (kind 'kept', listed by its email: the name isn't kept), and an account that
// joined with that email ('joined'). Any other row is a report. There is neither while keeping holds is switched off
const isKept = r => r.kind === 'kept', ofHold = r => isKept(r) || r.kind === 'joined';
const whyOf = r => ofHold(r) ? t(isKept(r) ? 'reports.kept_row' : 'reports.joined_row') : reasonOf(r.reason);
const lineOf = r => ofHold(r) ? t(isKept(r) ? 'reports.kept_day' : 'reports.joined_day', { date: dayMonth(r.sent_at) }) : t('reports.from', { name: nameOf(r.from), when: dayOf(r.sent_at) });
const statusOf = r => h('span', { class: 'pill small', 'data-st': r.status, i18n: 'reports.st_' + r.status });
const marks = r => h('span', { class: 'reportmarks' }, isKept(r) ? null : statusOf(r), r.on_hold ? [' ', h('span', { class: 'pill small', 'data-st': 'hold', i18n: 'reports.st_hold' })] : null, r.new ? [' ', h('span', { class: 'bdg', i18n: 'feedback.new' })] : null);
// "28 December", with the year when it isn't this one: when a hold started
const sinceDay = d => new Intl.DateTimeFormat(locale() === 'en' ? 'en-GB' : locale(), { day: 'numeric', month: 'long',
  ...(new Date(d).getFullYear() === new Date().getFullYear() ? {} : { year: 'numeric' }) }).format(new Date(d));
// A name typed to confirm, as admin_account_close compares it: capital letters, spaces around it or doubled, and which apostrophe, don't count
const asTyped = s => s.replace(/[’‘]/g, "'").replace(/\s+/g, ' ').trim().normalize('NFC').toLowerCase();
const notAllowed = e => !!e && (e.code === '42501' || /not allowed|admins only/i.test(e.message || ''));

// The Reports page that is up now, with the report open on it (pop). An answer that comes late goes to this one, whichever
// page or pop-up asked for it.
let up = null;
// What's being written in the boxes over the reports, one { words, mine } for each box and report, kept until it's sent or let go:
// the idle lock takes the page without asking. sent: the words last sent; id: a reply's own id for them
const drafts = new Map();
const upNow = () => up && up.live() ? up : null;

export async function reportsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  if (!ctx.isOffice()) { location.hash = '#/admin'; return; }
  const st = { status: 'all', sort: 'sent_at', dir: 'desc' };
  // rows, total and counts are always one answer from the database, never counted by hand. `asking` is the read on its way:
  // { want: how many rows, more: from Show more, must: what's on screen is known to be old }
  let rows = [], total = 0, counts = {}, turn = 0, ready = false, asking = null, moreSaid = '', someHeld = false;
  const heard = h('p', { class: 'sr-only', role: 'status' });   // read out, not shown
  const body = h('div', { class: 'reportlist' });
  // Asked only while this page is up: the idle lock takes its place without an answer, and another try would draw the lock again
  const live = () => nav.live() && body.isConnected;
  const asked = call => signal => live() ? call(signal) : new Promise(() => {});

  const chip = Object.fromEntries(STATUSES.map(k => [k, h('button', { type: 'button', class: 'dt-chip', 'data-status': k,
    onclick: () => { if (st.status !== k) { st.status = k; load(); } } })]));
  const drawChips = () => { if (counts.all != null) someHeld = !!counts.hold; STATUSES.forEach(k => {
    chip[k].textContent = t(k === 'all' ? 'admin.all' : 'reports.st_' + k) + (counts[k] == null ? '' : ' ' + counts[k]);
    chip[k].hidden = k === 'hold' && !someHeld && st.status !== k;   // only while somebody is on hold; it stays while it's the one showing
    chip[k].classList.toggle('on', st.status === k); chip[k].setAttribute('aria-pressed', String(st.status === k));
  }); };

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
    h('tbody', {}, rows.map(r => h('tr', { 'data-id': r.id }, h('td', {}, opener(r)), h('td', { text: whyOf(r) }), h('td', { text: ofHold(r) ? '–' : nameOf(r.from) }),
      h('td', { text: ofHold(r) ? dayMonth(r.sent_at) : dayOf(r.sent_at) }), h('td', {}, marks(r)))))));
  const stack = () => h('ul', { class: 'plain' }, rows.map(r => h('li', { 'data-id': r.id }, opener(r), h('div', { class: 'reportwhy', text: whyOf(r) }),
    h('div', { class: 'hint small', text: lineOf(r) }), h('div', {}, marks(r)))));
  const rowOf = id => [...body.querySelectorAll('[data-id]')].find(el => el.dataset.id === id);
  const toRow = id => { const el = rowOf(id); (el ? el.querySelector('.reportname') : chip[st.status]).focus({ preventScroll: !!el }); };
  // Draws the list as it stands. Focus stays on the report, heading or button it was on, or goes to the chip when that has left
  function draw() {
    const at = body.contains(document.activeElement) ? document.activeElement : null, li = at && at.closest('[data-id]');
    drawList();
    if (li) toRow(li.dataset.id);
    else if (at) ((at.dataset.sort ? body.querySelector(`[data-sort="${at.dataset.sort}"]`) : body.querySelector('.dt-more button')) || chip[st.status]).focus({ preventScroll: true });
  }
  function drawList() {
    drawChips();
    if (!rows.length) { body.replaceChildren(asking ? loading() : h('p', { class: 'reportnone', role: 'status', i18n: 'reports.none' })); return; }
    const busy = !!asking && !!asking.more;
    body.replaceChildren(mq.matches ? stack() : table(), rows.length < total ? h('p', { class: 'dt-more' },
      h('span', { class: 'hint', text: t('table.showing', { shown: rows.length, total }) }),
      h('button', { type: 'button', class: 'btn small ghost', 'aria-busy': busy ? 'true' : null, i18n: 'table.more', onclick: () => {
        if (!asking || !asking.more) load({ want: rows.length + SIZE, more: true, must: !!asking && asking.must }); } }),
      h('span', { class: 'warn', role: 'alert', text: moreSaid })) : '');
  }
  const loading = () => h('p', { class: 'hint', role: 'status', i18n: 'common.loading' });
  const turned = () => { if (!live()) mq.removeEventListener('change', turned); else if (ready) draw(); };
  mq.addEventListener('change', turned);

  // As many rows as asked for, from the first one, so reports that moved since are never missed. Null once a newer read started
  async function readRows(want, mine) {
    const got = [];
    for (let from = 0; ;) {
      const r = await read(asked(s => rpc('admin_reports_page', { p_status: st.status, p_sort: st.sort, p_dir: st.dir, p_limit: Math.min(MOST, want - from), p_offset: from }, s)));
      if (mine !== turn || !live()) return null;
      const d = r.data;
      if (r.state !== 'answered' || !d || !Array.isArray(d.rows)) return { error: r.error || { message: 'no rows' } };
      got.push(...d.rows.filter(x => !got.some(y => y.id === x.id)));
      from += d.rows.length;
      if (!d.rows.length || from >= want || from >= d.total) return { rows: got, total: d.total || 0, counts: d.counts || {} };
    }
  }
  // Reads the list. `keep`: what's on screen stays up meanwhile. An earlier read still on its way changes nothing from here on.
  async function load({ want = SIZE, keep, more, must, focus } = {}) {
    const mine = ++turn;
    asking = { want, more, must, focus }; moreSaid = '';
    if (more || keep) draw();
    else { ready = false; rows = []; drawChips(); body.replaceChildren(loading()); }
    const d = await readRows(want, mine);
    if (!d) return;
    asking = null;
    if (d.error) {   // never an empty list
      console.error(d.error);
      const no = notAllowed(d.error), words = t(no ? 'aflags.not_allowed' : 'reports.load_failed');
      if (ready && !must) { if (more) moreSaid = words; draw(); return; }
      const at = body.contains(document.activeElement);
      ready = false; rows = [];
      body.replaceChildren(h('div', { role: 'alert' }, h('p', { class: 'warn', text: words }),
        no ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { chip[st.status].focus(); load({ want }); } }))));
      if (at) chip[st.status].focus({ preventScroll: true });
      return;
    }
    const last = rows.length;
    ({ rows, total, counts } = d); ready = true;
    if (counts.open != null) ctx.openReports(counts.open);
    draw();
    // whole: every row there is about a hold is on screen, so one that isn't there has gone
    if (self.pop) self.pop.listed(rowNow(self.pop.id), rows.length >= total && ['all', 'hold'].includes(st.status));
    if (document.querySelector('dialog[open]')) return;
    const to = more ? rows.length > last && body.querySelectorAll('.reportname')[last] : focus && body.querySelector(focus);
    if (to) to.focus({ preventScroll: true });
  }
  // Something changed: reads the list again, as much of it as is showing or was asked for. A read already on its way is
  // started again, since its answer may be from before. must: the numbers go until they're read, and the list too if that fails.
  function again(must) {
    const a = asking || {};
    if (must) { counts = {}; ctx.openReports(null); }
    load({ want: a.want || Math.max(rows.length, SIZE), keep: ready, more: a.more, focus: a.focus, must: must || a.must });
  }
  const rowNow = id => rows.find(x => x.id === id);
  const self = { live, heard, again, pop: null,
    status: id => (rowNow(id) || {}).status,
    isDone(id) {
      const now = rowNow(id);
      if (self.pop && self.pop.id === id) self.pop.isDone();
      if (now && now.status === 'done') return;   // the list has it already
      if (now) { now.status = 'done'; now.new = false; }
      again(true);
    },
    // Someone was put on hold, or taken off it, from the report with this id. Every report about them changes: the list is read again.
    // by: the pop-up that asked. unsent: the email to them is known not to be going. message: what was written to them for the hold, null when that isn't known
    isHeld(id, on, by, message, unsent) {
      const now = rowNow(id);
      if (self.pop && self.pop.id === id) self.pop.isHeld(on, self.pop === by, message, unsent);
      if (now) now.on_hold = on;
      again(true);
    },
    isGone(id) { rows = rows.filter(x => x.id !== id); again(true); },
    isOpened(row) {   // only a New one changes anything
      const now = rowNow(row.id);
      if (!(now || row).new) return;
      if (now) now.new = false;
      if (asking) again(); else if (ready) draw();
    } };

  // One report, over the list. It sits inside the page, so whatever takes the page's place (the idle lock, another
  // address) takes it too. Opening is asked once per press and never tried again by itself: each is a line in the admin log.
  function openReport(row) {
    let marking = false, known = null, isDone = false;   // known: the report as it was read
    let holding = false, ended = false, asks = null;   // a hold being put on or taken off; just taken off ('kept': and what was kept is deleted); the question over the report
    let replying = false;   // the reply being written is on its way
    let closing = false;   // the account is being closed
    const mind = new AbortController(), scrim = h('div', { class: 'reportscrim' }), beside = window.matchMedia(MENU);
    const who = h('div', { class: 'reportwho' }), inside = h('div', {});
    const x = h('button', { type: 'button', class: 'iconbtn dlgx', 'aria-label': t('common.close'), onclick: () => dlg.close() }, icon('x', 16));
    const dlg = h('dialog', { class: 'reportdlg', 'aria-labelledby': 'report-about' }, h('div', { class: 'reporttop' }, who, x), inside);
    const face = d => {
      const line = isKept(d) ? d.deleted_at && t('reports.kept_deleted', { date: fullDay(d.deleted_at) }) : d.kind === 'joined' ? d.email !== d.about && d.email : d.about_line;
      who.replaceChildren(...(isKept(d) ? [] : [avatar({ name: d.about, avatar_path: d.avatar_path })]), h('div', {}, h('h2', { id: 'report-about', text: nameOf(d.about) }),
        line ? h('div', { class: 'hint small', text: line }) : null));
    };
    // Everything behind the shading is out of reach. On a computer the shading leaves the menu clear, and the menu works:
    // its links take the page's place, and Reports itself closes the report.
    const main = body.closest('main');
    const behind = () => {
      const off = [...body.parentNode.children].filter(e => ![dlg, scrim, heard, ...(asks ? asks.nodes : [])].includes(e)).concat([...main.children].filter(e => !e.contains(dlg)));
      const menu = [document.querySelector('.mbar'), document.getElementById('side')].filter(Boolean);
      off.forEach(e => { e.inert = dlg.open; }); menu.forEach(e => { e.inert = dlg.open && !beside.matches; });
    };
    const on = (what, type, f) => what.addEventListener(type, e => { if (dlg.isConnected) f(e); else mind.abort(); }, { signal: mind.signal });
    on(document, 'keydown', e => { if (e.key === 'Escape' && !e.defaultPrevented && !e.target.closest('.appdialog')) { e.preventDefault(); if (asks) asks.leave(); else dlg.close(); } });
    on(document, 'click', e => { if (e.target.closest && e.target.closest('#side a[href="#/admin/reports"]') && !(asks && asks.typed())) dlg.close(); });
    on(beside, 'change', behind);
    on(window, 'beforeunload', e => { if (replying || closing || (holding && asks && asks.kind === 'hold')) { e.preventDefault(); e.returnValue = ''; } });   // reloading while it's being sent: did it go?
    dlg.addEventListener('close', () => {
      if (self.pop === pop) self.pop = null;
      if (asks) asks.shut();
      mind.abort(); dlg.remove(); scrim.remove(); behind();
      const at = document.activeElement;
      if (!at || at === document.body) toRow(row.id);   // not when it's in the menu
    });

    async function fill() {
      inside.replaceChildren(h('p', { class: 'hint', role: 'status', i18n: 'common.loading' }));
      const r = await read(asked(s => rpc('admin_report_open', { p_id: row.id }, s)), { tries: 1 });
      const d = r.data, pg = upNow();
      if (!pg) return;
      if (r.state !== 'answered' || !d || !d.id) {
        console.error(r.error);
        const gone = !!r.error && r.error.code === 'P0002', no = notAllowed(r.error);
        if (gone) pg.isGone(row.id);
        if (!dlg.isConnected) return;
        inside.replaceChildren(h('div', { role: 'alert' }, h('p', { class: 'warn', i18n: gone ? 'reports.gone' : no ? 'aflags.not_allowed' : 'reports.open_failed' }),
          gone || no ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { x.focus(); fill(); } }))));
        return;
      }
      if (d.status === 'done') pg.isDone(row.id); else pg.isOpened(row);
      if (dlg.isConnected) { known = isDone ? { ...d, status: 'done' } : d; face(d); show(known); heard.textContent = t('reports.loaded'); }
    }

    function show(d) {
      if (ofHold(d)) return showHeld(d);
      const by = d.reporters, some = by && by < d.reported;   // fewer people than reports: how many it was. A database from before has no such key
      const times = some ? (d.reported === 2 ? t('reports.twice_by') : t('reports.times_by', { times: d.reported, count: by }))
        : d.reported === 2 ? t('reports.twice') : t('reports.times', { count: d.reported });
      const blocks = d.blocked_by ? t('reports.blocked_by', { count: d.blocked_by }) : t('reports.blocked_none');
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const done = h('button', { type: 'button', class: 'btn withsax', onclick: () => markDone(done, said) }, icon('sax', 20), h('span', { i18n: 'reports.mark_done' }));
      inside.replaceChildren(h('div', { class: 'lbl', i18n: 'reports.whats_wrong' }), h('strong', { text: reasonOf(d.reason) }),
        d.note ? h('p', { class: 'reportnote', text: t('reports.quote', { note: d.note }) }) : '',
        h('div', { class: 'hint small reportfrom', text: t('reports.from', { name: nameOf(d.from), when: timeOf(d.sent_at) }) }),
        h('div', { class: 'lbl', text: t('reports.about_person', { name: d.about_first || nameOf(d.about) }) }), h('div', { text: times + ' · ' + blocks }),
        ...repliesOf(d),
        d.status === 'done' ? h('p', { class: 'reportstate' }, statusOf(d)) : h('p', { class: 'hint small', i18n: 'reports.not_told' }),
        d.hold_until ? endsBox(d) : d.hold_since ? holdBox(d) : ended ? h('div', { class: 'reportsaid', role: 'status', tabindex: '-1', text: ended === 'kept' ? t('reports.kept_off') : t('reports.hold_off', { name: firstOf(d) }) }) : '',
        d.status === 'done' && !canHold(d) ? '' : h('div', { class: 'reportend' }, said, d.status !== 'done' ? noReply(d) : null, canHold(d) ? h('button', { type: 'button', class: 'btn ghost puthold', text: t('reports.hold_put', { name: firstOf(d) }), onclick: () => askHold(d) }) : null,
          d.status !== 'done' ? replyTo(d) : null,
          d.status === 'done' ? null : done));
    }

    // ---- on hold (new-look 58 part 4) ----
    // hold_since: when, or null. A database from before holds has no such key, and then nothing here offers one
    const firstOf = d => d.about_first || nameOf(d.about);
    const canHold = d => d.hold_since === null && !!d.about;
    // kept_months: how long the hold is kept after that, null when it won't be
    const goingLine = d => d.deleting_at ? h('p', { text: t(d.kept_months ? 'reports.hold_deleting_kept' : 'reports.hold_deleting', { name: firstOf(d), date: deletedOn(d.deleting_at), count: d.kept_months }) }) : null;
    const EMAILED = { waiting: 'reports.hold_emailing', sent: 'reports.hold_told' }, gap = () => locale() === 'ja' ? '' : ' ';
    const closer = d => h('button', { type: 'button', class: 'btn small ghost closeacct', i18n: 'reports.close', onclick: () => askClose(d) });
    const boxOf = () => inside.querySelector('.reporthold, .reportsaid');
    function holdBox(d) {
      const name = firstOf(d), said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const off = h('button', { type: 'button', class: 'btn small ghost', i18n: 'reports.hold_end', onclick: async () => {
        if (holding) return;
        holding = true; off.setAttribute('aria-busy', 'true'); said.hidden = true;
        const r = await sendSame(asked(s => rpc('admin_hold_end', { p_member: d.about_id }, s)));
        holding = false; off.removeAttribute('aria-busy');
        const words = holdSaid(r, false, d);
        if (words) { said.textContent = words; said.hidden = false; }
      } });
      return h('div', { class: 'saybox reporthold', role: 'status', tabindex: '-1' }, h('strong', { text: t('reports.hold_is', { name }) }),
        // the email is said to have gone only once it has. With none (no message), nothing is said of one
        h('p', { text: (isToday(d.hold_since) ? t('reports.hold_today', { name }) : t('reports.hold_since', { name, date: sinceDay(d.hold_since) }))
          + (EMAILED[d.hold_email] ? gap() + t(EMAILED[d.hold_email], { name }) : '') }),
        d.hold_email === 'not_sent' ? h('p', { class: 'warn notemailed', text: t(d.just_unsent ? 'reports.hold_no_email' : 'reports.hold_not_emailed', { name }) }) : null,
        goingLine(d), said, h('div', { class: 'btns' }, off, closer(d)));
    }
    // A kept hold, or an account that joined with its email: what was reported, why it was put on hold, and until when
    function showHeld(d) {
      const said = h('p', { class: 'warn', role: 'alert', hidden: true }), sent = d.reports || [];
      const done = h('button', { type: 'button', class: 'btn withsax', onclick: () => markDone(done, said) }, icon('sax', 20), h('span', { i18n: 'reports.mark_done' }));
      inside.replaceChildren(h('div', { class: 'lbl', i18n: 'reports.whats_wrong' }),
        ...(sent.length ? sent.map(r => h('div', { class: 'heldreport' }, h('strong', { text: reasonOf(r.reason) }), r.note ? h('p', { class: 'reportnote', text: t('reports.quote', { note: r.note }) }) : null,
          h('div', { class: 'hint small reportfrom', text: t('reports.from', { name: nameOf(r.from), when: dayMonth(r.sent_at) }) }))) : [h('div', { i18n: 'reports.kept_nobody' })]),
        ...(d.why ? [h('div', { class: 'lbl', i18n: 'reports.kept_why' }), h('p', { class: 'reportnote heldwhy', text: t('reports.quote', { note: d.why }) })] : []),
        endsBox(d), ...(isKept(d) ? [] : [d.status === 'done' ? h('p', { class: 'reportstate' }, statusOf(d)) : h('div', { class: 'reportend' }, said, done)]));
    }
    // The box of a hold with an end. Taking it off deletes what was kept, so it asks first
    function endsBox(d) {
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const off = h('button', { type: 'button', class: 'btn small ghost takeoff', i18n: isKept(d) ? 'reports.kept_end' : 'reports.hold_end', onclick: () => isKept(d) ? lookFirst(d, off, said) : askOff(d) });
      return h('div', { class: 'saybox reporthold', role: 'status', tabindex: '-1' }, h('strong', { text: isKept(d) ? t('reports.kept_until', { date: fullDay(d.hold_until) }) : t('reports.joined_is') }),
        h('p', { text: isKept(d) ? t('reports.kept_body', { date: fullDay(d.hold_since) }) : t('reports.joined_body', { date: fullDay(d.hold_until) }) }), goingLine(d),
        said, h('div', { class: 'btns' }, off, isKept(d) ? null : closer(d)));
    }
    // Somebody may have joined with a kept hold's email since the report was read, and the question says so: it's read again first
    async function lookFirst(d, off, said) {
      if (off.getAttribute('aria-busy')) return;
      off.setAttribute('aria-busy', 'true'); said.hidden = true;
      const r = await read(asked(s => rpc('admin_report_open', { p_id: row.id }, s)), { tries: 1 });
      off.removeAttribute('aria-busy');
      const pg = upNow();
      if (!pg) return;
      if (r.state === 'answered' && r.data && r.data.id) { if (off.isConnected) askOff(r.data); return; }
      console.error(r.error);
      const gone = !!r.error && r.error.code === 'P0002';
      if (gone) pg.isGone(row.id);
      said.textContent = t(gone ? 'reports.gone' : notAllowed(r.error) ? 'aflags.not_allowed' : 'reports.open_failed'); said.hidden = false;
    }
    let offLost = false;   // it was asked for, and no answer came: the list says whether it landed
    function askOff(d) {
      if (asks) return;
      const shade = h('div', { class: 'reportscrim over' }), said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const cancel = h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => asks && asks.leave() });
      const off = h('button', { type: 'button', class: 'btn danger', i18n: 'reports.kept_yes', onclick: async () => {
        if (holding) return;
        holding = true; off.setAttribute('aria-busy', 'true'); said.hidden = true;
        const r = await sendSame(asked(s => isKept(d) ? rpc('admin_kept_hold_end', { p_kept: d.id }, s) : rpc('admin_hold_end', { p_member: d.about_id }, s)));
        holding = false; off.removeAttribute('aria-busy');
        const wrong = ofHold(d) ? offSaid(r, d) : holdSaid(r, false, d);
        if (wrong) { said.textContent = wrong; said.hidden = false; }
      } });
      const ask = h('dialog', { class: 'reportdlg holdask holdoff', 'aria-labelledby': 'off-title' },
        h('h2', { id: 'off-title', text: isKept(d) ? t('reports.kept_ask') : t('reports.joined_ask', { name: firstOf(d) }) }),
        h('p', { text: isKept(d) ? t('reports.kept_ask_body') : t('reports.joined_ask_body', { name: firstOf(d) }) }),
        ...(isKept(d) ? d.joined || [] : []).map(name => h('p', { text: t('reports.kept_joined', { name }) })), h('div', { class: 'reportend' }, said, cancel, off));
      asks = { nodes: [shade, ask], kind: 'off', typed: () => holding, sent() {},
        shut() { asks = null; ask.remove(); shade.remove(); dlg.inert = false; },
        leave() { if (holding) return; this.shut(); land(inside.querySelector('.takeoff') || x); } };
      dlg.after(shade, ask); dlg.inert = true;
      ask.show(); skipDoubleTap(ask); cancel.focus();
    }
    // Off: the row and what was kept have gone, so whichever report is open on it closes, and the page says so
    function isOff(pg) {
      if (pg.pop && pg.pop.id === row.id) pg.pop.shut();
      ctx.flash(t('reports.kept_off'), 'ok long', 6000);
    }
    // The answer to taking one off, as holdSaid. An email address is never in what went wrong
    function offSaid(r, d) {
      const pg = upNow();
      if (!pg) return null;
      if (r.state === 'answered' && r.data && r.data.state === 'off_hold') { pg.isGone(row.id); isOff(pg); return null; }
      console.error(r.error);
      const gone = !!r.error && r.error.code === 'P0002';
      const words = gone ? t('reports.gone') : notAllowed(r.error) ? t('aflags.not_allowed') : r.state !== 'failed' ? t('bimp.save_failed')
        : d.about_first ? t('reports.hold_end_failed', { name: d.about_first }) : t('block.unsure');
      if (gone) pg.isGone(row.id); else if (r.state === 'failed') { offLost = true; pg.again(); }
      if (dlg.isConnected) return words;
      ctx.flash(words, 'bad'); return null;
    }
    // What an answer about a hold says. It goes to the page and the report that are up now, whichever asked. The words of what
    // went wrong come back to be shown where the press was, or are said over the page when that has closed; null when it worked.
    function holdSaid(r, on, d, sent) {
      const name = firstOf(d), pg = upNow(), ok = r.state === 'answered' && r.data && r.data.state === (on ? 'on_hold' : 'off_hold');
      if (!pg) return null;
      if (ok) {
        const there = dlg.isConnected;
        const unsent = on && r.data.email === 'not_sent';   // on hold all the same
        pg.isHeld(row.id, on, r.data.already ? null : pop, r.data.already ? null : sent, unsent);   // already: somebody else's hold, and what was written here wasn't sent
        if (unsent && !there) ctx.flash(t('reports.hold_no_email', { name }), 'bad long', 6000);   // else the report says it
        else if (!there) pg.heard.textContent = t(on ? 'reports.hold_is' : d.hold_until ? 'reports.kept_off' : 'reports.hold_off', { name });
        return null;
      }
      if (known && !!known.hold_since === on) { if (on) pop.isHeld(true, false, known.hold_message); return null; }   // the list has said so since, and whose hold it is
      console.error(r.error);
      const e = r.error || {}, gone = e.code === 'P0002';
      const words = gone ? t('reports.gone') : notAllowed(e) ? t('aflags.not_allowed') : /not this account/.test(e.message || '') ? t('reports.hold_never')
        : r.state !== 'failed' ? t('bimp.save_failed') : t(on ? 'reports.hold_failed' : 'reports.hold_end_failed', { name });
      if (gone) pg.isGone(row.id); else if (r.state === 'failed') pg.again();   // no answer: it may have been saved all the same
      if (dlg.isConnected) return words;
      ctx.flash(words, 'bad'); return null;
    }
    // What becomes of the businesses they run: with no other admin, nobody can run those meanwhile (only_admin: their names)
    function whoRuns(d) {
      const name = firstOf(d), alone = d.only_admin || [];
      return !alone.length ? t('reports.hold_admins', { name }) : alone.length === 1 ? t('reports.hold_alone', { name, business: alone[0] })
        : t('reports.hold_alone_more', { name, businesses: alone.length === 2 ? ctx.andList(alone) : t('reports.hold_businesses', { count: alone.length }) });
    }
    // "Put Kit on hold" asks first, over the report. There has to be a message, and it's guarded as a reply is (typing, below).
    // Nothing closes it while it's being sent, and no late answer closes it but its own: what changes meanwhile changes the
    // report behind it
    function askHold(d) {
      if (asks) return;
      const name = firstOf(d), shade = h('div', { class: 'reportscrim over' });
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const box = h('textarea', { id: 'hold-message', rows: 3, maxlength: MESSAGE_MOST, 'aria-describedby': 'hold-hint', oninput: () => ready() });
      const put = h('button', { type: 'button', class: 'btn', i18n: 'reports.hold_yes', onclick: async () => {
        const words = box.value.trim();
        if (holding || !words || over) return;
        const last = keep.draft;
        last.sent = words; holding = true; put.setAttribute('aria-busy', 'true'); box.readOnly = true; said.hidden = true;
        const r = await sendSame(asked(s => rpc('admin_hold_put', { p_member: d.about_id, p_report: d.id, p_message: words }, s)));
        holding = false; put.removeAttribute('aria-busy'); box.readOnly = false;
        if (r.state === 'answered' && r.data && r.data.already) last.sent = null; else if (r.state === 'answered') keep.over();
        const wrong = holdSaid(r, true, d, words);
        if (wrong) { said.textContent = wrong; said.hidden = false; }
      } });
      let over = false;   // on hold already, by another press
      const ready = () => put.setAttribute('aria-disabled', String(over || !box.value.trim()));
      const pop = h('dialog', { class: 'reportdlg holdask', 'aria-labelledby': 'hold-title' }, h('h2', { id: 'hold-title', text: t('reports.hold_ask', { name }) }),
        h('p', { text: t('reports.hold_body', { name }) + gap() + whoRuns(d) }), h('label', { class: 'lbl', for: 'hold-message', text: t('reports.hold_message', { name }) }), box,
        h('p', { class: 'hint small', id: 'hold-hint', i18n: 'reports.hold_hint' }),
        h('div', { class: 'reportend' }, said, h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => asks && asks.leave() }), put));
      asks = { nodes: [shade, pop], kind: 'hold', typed: () => holding || !!box.value.trim(),
        // on hold now, with this message: is it this question's own press, landed after all? Only when it's what was sent, word
        // for word, and still what's in the box. Anything else is somebody else's hold, and the words stay
        landed: message => !holding && !!keep.draft.sent && keep.draft.sent === message && message === box.value.trim(), sent: () => keep.over(),
        stands(on) { over = on; ready(); said.hidden = !on; said.textContent = on ? t('reports.hold_is', { name }) : ''; },
        shut() { asks = null; pop.remove(); shade.remove(); dlg.inert = false; },
        async leave() { if (holding || !await keep.letGo()) return; this.shut(); land(inside.querySelector('.puthold') || x); } };
      const keep = typing('hold', box, () => holding);
      ready();
      dlg.after(shade, pop); dlg.inert = true;
      pop.show(); skipDoubleTap(pop); box.focus();
    }

    // ---- closing the account, for good (new-look 58 part 4) ----
    // A box over the report. leave(): Cancel, OK or Escape
    function overReport(kind, title, parts, leave) {
      const shade = h('div', { class: 'reportscrim over' });
      const ask = h('dialog', { class: 'reportdlg holdask ' + kind, 'aria-labelledby': kind + '-title' }, h('h2', { id: kind + '-title', text: title }), ...parts);
      asks = { nodes: [shade, ask], kind, typed: () => closing, leave, shut() { asks = null; ask.remove(); shade.remove(); dlg.inert = false; } };
      dlg.after(shade, ask); dlg.inert = true;
      ask.show(); skipDoubleTap(ask);
    }
    // Something to read, and OK
    function sayOver(kind, title, body, after) {
      const ok = h('button', { type: 'button', class: 'btn', i18n: 'reports.ok', onclick: () => asks && asks.leave() });
      overReport(kind, title, [h('p', { text: body }), h('div', { class: 'reportend' }, ok)], () => { asks.shut(); after(); });
      ok.focus();
    }
    const toClose = () => land(inside.querySelector('.closeacct') || x);
    // alone: the businesses with nobody else to run them. Closing waits until each has another admin
    const closeWaits = (d, alone) => sayOver('waits', alone.length === 1 ? t('reports.close_alone', { names: alone[0] })
      : alone.length === 2 ? t('reports.close_alone_two', { names: ctx.andList(alone) }) : t('reports.close_alone_more', { count: alone.length }),
      t(alone.length === 1 ? 'reports.close_alone_body' : alone.length === 2 ? 'reports.close_alone_body_two' : 'reports.close_alone_body_more', { name: firstOf(d) }), toClose);
    // Asks for the name first. The reports about them go with the account, this one too, so OK at the end closes it.
    // Nothing closes the question while it's being sent
    function askClose(d) {
      if (asks || holding) return;
      if ((d.only_admin || []).length) return closeWaits(d, d.only_admin);
      const name = firstOf(d), said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const box = h('textarea', { id: 'close-name', rows: 3, autocomplete: 'off', autocorrect: 'off', spellcheck: 'false', 'aria-describedby': 'close-hint', oninput: () => ready() });
      const right = () => asTyped(box.value) === asTyped(d.about);
      const yes = h('button', { type: 'button', class: 'btn danger', i18n: 'reports.close', onclick: async () => {
        if (closing || !right()) return;
        closing = true; yes.setAttribute('aria-busy', 'true'); yes.textContent = t('reports.sending'); box.readOnly = true; said.hidden = true; ready();
        const r = await sendSame(asked(s => rpc('admin_account_close', { p_member: d.about_id, p_name: box.value }, s)));
        const now = r.state === 'failed' ? await stateNow() : closeState(r);
        closing = false; yes.removeAttribute('aria-busy'); yes.textContent = t('reports.close'); box.readOnly = false; ready();
        const wrong = closeSaid(now, r, d);
        if (wrong) { said.textContent = wrong; said.hidden = false; }
      } });
      const stop = h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => asks && asks.leave() });
      const ready = () => { yes.setAttribute('aria-disabled', String(closing || !right())); stop.setAttribute('aria-disabled', String(closing)); };
      ready();
      overReport('close', t('reports.close_ask', { name }), [h('p', { text: t('reports.close_body', { name }) }),
        h('label', { class: 'lbl', for: 'close-name', text: t('reports.close_type', { name: d.about }) }), box, h('p', { class: 'hint small', id: 'close-hint', text: t('reports.close_hint', { name }) }),
        h('div', { class: 'reportend' }, said, stop, yes)], () => { if (closing) return; asks.shut(); toClose(); });
      box.focus();
    }
    const closeState = r => r.state === 'answered' && r.data ? r.data.state : (r.error || {}).message === 'not on hold' ? 'off_hold' : null;
    // No answer: it may have worked. The report is read again, and it goes with the account. Null: still not known
    async function stateNow() {
      const r = await read(asked(s => rpc('admin_report_open', { p_id: row.id }, s)), { tries: 1 });
      if ((r.error || {}).code === 'P0002') return ofHold(row) ? null : 'closed';   // a joined-again row goes when it's taken off hold too
      return r.state === 'answered' && r.data && r.data.id && r.data.hold_since === null ? 'off_hold' : null;
    }
    // As holdSaid: the words of what went wrong come back, or are said over the page when the report has closed
    function closeSaid(now, r, d) {
      const name = firstOf(d), pg = upNow(), there = dlg.isConnected;
      if (!pg) return null;
      if (now === 'closed') {
        pg.isGone(row.id);
        const unsent = r.state === 'answered' && r.data.email === 'not_sent', title = t(unsent ? 'reports.closed_no_email' : 'reports.closed', { name });   // closed all the same
        if (there) { asks.shut(); sayOver('closed', title, t(unsent ? 'reports.closed_logged' : 'reports.closed_told', { name }), () => dlg.close()); }
        else if (unsent) ctx.flash(title, 'bad long', 6000);
        else pg.heard.textContent = title;
        return null;
      }
      if (now === 'off_hold' && ofHold(d)) {   // its row went with the hold
        pg.isGone(row.id); if (there) dlg.close();
        ctx.flash(t('reports.hold_off', { name }), 'ok'); return null;
      }
      if (now === 'off_hold') { pg.isHeld(row.id, false, null); return null; }   // somebody took it off: the report says so
      if (now === 'only_admin') {
        const alone = r.data.businesses || [];
        if (known) known = { ...known, only_admin: alone };
        if (there) { asks.shut(); if (known) show(known); closeWaits(d, alone); }
        return null;
      }
      console.error(r.error);
      const e = r.error || {}, gone = e.code === 'P0002';
      const words = t(gone ? 'reports.gone' : notAllowed(e) ? 'aflags.not_allowed' : r.state === 'failed' ? 'hold.not_deleting' : 'bimp.save_failed');
      if (gone) pg.isGone(row.id); else if (r.state === 'failed') pg.again();
      if (there) return words;
      ctx.flash(words, 'bad'); return null;
    }

    // ---- the reply to whoever sent it (new-look 58 part 4) ----
    // can_reply: false when they have left or their address doesn't work; a database from before replies has no such key
    const fromFirst = d => d.from_first || nameOf(d.from);
    // The button, or why there is none: that goes on its own line above the buttons, which keep their places
    const replyTo = d => d.can_reply ? h('button', { type: 'button', class: 'btn ghost replyto', text: t('reports.reply', { name: fromFirst(d) }), onclick: () => askReply(d) }) : null;
    const noReply = d => d.can_reply === false ? h('p', { class: 'hint small noreply', text: d.from ? t('reports.reply_no_address', { name: fromFirst(d) }) : t('reports.reply_left') }) : null;
    // What was written, what became of the email (r.email: 'waiting', 'sent' or 'not_sent'), and when
    const TOLD = { waiting: 'reports.reply_waiting', sent: 'reports.reply_sent', not_sent: 'reports.reply_not_sent' };
    const repliesOf = d => !(d.replies || []).length ? [] : [h('div', { class: 'lbl', i18n: d.replies.length > 1 ? 'reports.your_replies' : 'reports.your_reply' }),
      ...d.replies.map(r => h('div', { class: 'reportreply', tabindex: '-1', 'data-email': r.email },
        h('p', { class: 'reportnote', text: t('reports.quote', { note: r.message }) }),
        h('div', { class: 'hint small reportfrom' }, TOLD[r.email] ? [h('span', { class: r.email === 'not_sent' ? 'warn' : null, text: t(TOLD[r.email], { name: fromFirst(d) }) }), ' · '] : null, timeOf(r.sent_at))))];
    // A box over the report with words typed in it (el): they're never lost without asking. typed(): there are some, and they
    // aren't being sent. Every way out goes through letGo(), or through the page's own question (ctx.guard); drafts cover the rest.
    const typing = (kind, el, busy) => {
      const typed = () => !busy() && !!el.value.trim(), key = kind + ' ' + row.id;
      drafts.forEach((d, k) => { if (!d.mine()) drafts.delete(k); });
      const mine = drafts.get(key) || { words: '', mine: sameMember() };
      drafts.set(key, mine);
      let asking = false;
      el.value = mine.words;
      el.addEventListener('input', () => { mine.words = el.value; });
      ctx.guard(typed);
      return { typed, draft: mine, over() { ctx.guard(null, typed); if (drafts.get(key) === mine) drafts.delete(key); },
        async letGo() {
          if (asking) return false;
          asking = true;
          const yes = !typed() || await appDialog({ title: t('wedit.throw_away_confirm'), ok: t('wedit.throw_away'), cancel: t('reports.keep_writing'), danger: true, cls: 'overreport',
            okLast: true, opened: ({ ok }) => ok.previousElementSibling.focus() });   // Keep writing, the safe one, is first and has the focus
          asking = false;
          if (!el.isConnected) return false;   // the page went meanwhile
          if (!yes) { el.focus(); return false; }
          ctx.guard(null, typed); mine.words = '';   // the last send's id stays: the same words again are still that one
          return true;
        } };
    };
    // It's written over the report. Nothing closes it while it's being sent. A try with no answer is made again under the
    // same id, so it's one reply and one email; pressing Send again with the same words is still that one. Other words would be
    // a second email if the first went, so once they're changed it says to look first, and closing it reads the report again
    function askReply(d) {
      if (asks) return;
      let unsure = false, look = false;   // no answer to the last try; the report may not be as it's shown
      const name = fromFirst(d), shade = h('div', { class: 'reportscrim over' });
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const box = h('textarea', { id: 'reply-message', rows: 3, maxlength: MESSAGE_MOST, 'aria-describedby': 'reply-hint', oninput: () => { ready(); if (unsure) said.textContent = unsureSaid(); } });
      const unsureSaid = () => t(box.value.trim() === keep.draft.sent ? 'block.unsure' : 'reports.reply_look');
      const send = h('button', { type: 'button', class: 'btn', i18n: 'report.send', onclick: async () => {
        const words = box.value.trim();
        if (replying || !words) return;
        const last = keep.draft;
        if (last.sent !== words) { last.id = crypto.randomUUID(); last.sent = words; }
        replying = true; unsure = false; send.setAttribute('aria-busy', 'true'); send.textContent = t('reports.sending'); box.readOnly = true; said.hidden = true; ready();
        const r = await sendSame(asked(s => rpc('admin_report_reply', { p_id: last.id, p_report: d.id, p_message: words }, s)));
        replying = false; send.removeAttribute('aria-busy'); send.textContent = t('report.send'); box.readOnly = false; ready();
        unsure = r.state === 'failed'; look = look || unsure || noAddress(r);
        if (r.state === 'answered') keep.over();
        const wrong = replySaid(r, words, d);
        if (wrong) { said.textContent = wrong; said.hidden = false; }
      } });
      const stop = h('button', { type: 'button', class: 'btn ghost', i18n: 'common.cancel', onclick: () => asks && asks.leave() });
      const ready = () => { send.setAttribute('aria-disabled', String(replying || !box.value.trim())); stop.setAttribute('aria-disabled', String(replying)); };
      const ask = h('dialog', { class: 'reportdlg holdask', 'aria-labelledby': 'reply-title' }, h('h2', { id: 'reply-title', text: t('reports.reply', { name }) }),
        h('p', { class: 'hint small', i18n: 'reports.reply_body' }), h('label', { class: 'lbl', for: 'reply-message', i18n: 'feedback.col_message' }), box,
        h('p', { class: 'hint small', id: 'reply-hint', text: t('reports.reply_hint', { name, about: d.about_first || nameOf(d.about) }) }),
        h('div', { class: 'reportend' }, said, stop, send));
      asks = { nodes: [shade, ask], kind: 'reply', typed: () => replying || !!box.value.trim(),
        shut() { asks = null; ask.remove(); shade.remove(); dlg.inert = false; },
        async leave() { if (replying || !await keep.letGo()) return; this.shut(); if (look) { x.focus(); fill(); } else land(inside.querySelector('.replyto') || x); } };
      const keep = typing('reply', box, () => replying);
      ready();
      dlg.after(shade, ask); dlg.inert = true;
      ask.show(); skipDoubleTap(ask); box.focus();
    }
    const noAddress = r => r.state === 'refused' && (r.error || {}).message === 'no address';
    // What the answer says goes to the page and the report that are up now, whichever asked. The words of what went wrong come
    // back to be shown over the buttons, or are said over the page when the report has closed; null when it was sent.
    function replySaid(r, words, d) {
      const pg = upNow();
      if (r.state === 'answered' && r.data && r.data.state === 'sent') {
        if (pg && pg.pop && pg.pop.id === row.id) pg.pop.isReplied(words, pg.pop === pop);
        return null;
      }
      console.error(r.error);
      if (!pg) return null;
      const e = r.error || {}, gone = e.code === 'P0002';
      const wrong = noAddress(r) ? t('reports.reply_not_gone', { name: fromFirst(d) }) : t(gone ? 'reports.gone' : notAllowed(e) ? 'aflags.not_allowed' : r.state === 'refused' ? 'bimp.save_failed' : 'block.unsure');
      if (gone) pg.isGone(row.id);
      if (dlg.isConnected) return wrong;
      ctx.flash(wrong, 'bad'); return null;
    }

    // Marking one twice changes nothing, so a try with no answer is made again. The pop-up can be closed meanwhile.
    async function markDone(btn, said) {
      if (marking) return;
      marking = true; btn.setAttribute('aria-busy', 'true'); said.hidden = true;
      const r = await sendSame(asked(s => rpc('admin_report_done', { p_id: row.id }, s)));
      marking = false; btn.removeAttribute('aria-busy');
      if (isDone) return;   // an earlier press saved it, and the pop-up says so
      const ok = r.state === 'answered' && r.data && r.data.state === 'done';
      const pg = upNow();
      if (!pg) { if (ok) ctx.recount(); return; }
      if (ok) { dlg.dispatchEvent(new Event('saved')); pg.isDone(row.id); if (dlg.isConnected && !asks) dlg.close(); pg.heard.textContent = t('reports.marked'); return; }
      console.error(r.error);
      if (pg.status(row.id) === 'done') return;   // saved by another press
      const gone = !!r.error && r.error.code === 'P0002';
      const words = gone ? t('reports.gone') : notAllowed(r.error) ? t('aflags.not_allowed') : ofHold(row) ? t(r.state === 'failed' ? 'block.unsure' : 'bimp.save_failed') : t('reports.done_failed', { name: nameOf(row.about) });
      if (gone) pg.isGone(row.id); else if (r.state === 'failed') pg.again();   // no answer: it may have been saved all the same
      if (!dlg.isConnected) { ctx.flash(words, 'bad'); return; }
      said.textContent = words; said.hidden = false;
    }

    const pop = self.pop = { id: row.id, isDone() {
      isDone = true;
      if (!known || known.status === 'done') return;
      const at = inside.contains(document.activeElement);
      known = { ...known, status: 'done' }; show(known);
      if (at) x.focus();
    },
    isHeld(on, own, message, unsent) {   // own: this report's own press said so
      if (!known) return;
      const stop = !on && !!asks && asks.kind === 'close' && !closing;   // off hold: there's nothing to close from here
      if (stop) asks.shut();
      const mine = !!asks && (on ? asks.kind === 'hold' && (own || asks.landed(message)) : asks.kind === 'off'), said = !!known.hold_since === on;   // said: the list has said so since
      known = { ...known, hold_message: on && message || null, just_unsent: !!(on && unsent) };   // just_unsent: this press said so
      if (said && !mine) { if (stop) land(boxOf() || x); return; }
      const open = asks && !mine ? asks : null, at = !open && (stop || !!asks || inside.contains(document.activeElement));
      if (mine) { asks.sent(); asks.shut(); }
      if (!said) { ended = on ? false : mine && known.hold_until ? 'kept' : true; known = { ...known, hold_since: on ? new Date().toISOString() : null, hold_until: null, hold_email: on && mine ? unsent ? 'not_sent' : 'waiting' : null }; }
      show(known); skipDoubleTap(dlg);
      if (open) return open.kind === 'hold' ? open.stands(on) : undefined;
      if (at) boxOf().focus({ preventScroll: true });
      boxOf().scrollIntoView({ block: 'nearest' });
    },
    // the list was read again: if it says otherwise about the hold, the report follows (a press that had no answer had landed)
    shut() { dlg.close(); },
    listed(now, whole) {
      if (known && ofHold(known)) { if (!now && whole && offLost && !holding) isOff(self); return; }
      if (now && typeof now.on_hold === 'boolean' && known && known.hold_since !== undefined) pop.isHeld(now.on_hold, false, now.hold_message);
    },
    // own: this report's own press. Another's leaves what's being written here alone
    isReplied(message, own) {
      if (!known || (!own && (known.replies || []).some(r => r.message === message))) return;   // opened again since, and it was there
      if (asks && own) asks.shut();
      known = { ...known, replies: [...(known.replies || []), { message, sent_at: new Date().toISOString(), email: 'waiting' }] };
      const at = !asks && (own || inside.contains(document.activeElement));
      show(known); skipDoubleTap(dlg);
      const box = [...inside.querySelectorAll('.reportreply')].pop();
      if (at) box.focus({ preventScroll: true });
      if (!asks) box.scrollIntoView({ block: 'nearest' });
    } };
    face(row);
    heard.textContent = '';
    body.after(scrim, dlg);
    dlg.show(); behind(); x.focus();
    fill();
  }

  up = self;
  page(h('section', { class: 'card pinned wide reports' }, h('h1', { i18n: 'reports.heading' }), h('p', { i18n: 'reports.intro' }),
    h('div', { class: 'dt-chips', role: 'group', 'aria-label': t('table.status') }, STATUSES.map(k => chip[k])), body, heard));
  await load();
}
