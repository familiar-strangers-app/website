// App admin → Reports (new-look 58 part 3): what members report about each other. The app owner's account only: a staff
// admin has no line in the menu and is sent to Join requests, as from Private events. app.js loads this file with
// import() once the page opens, after the code check.
import './release.js?v=20261231035110';   // first: stops here if this file is from a newer release than the app that asked
import { appDialog, h, icon, land, skipDoubleTap } from './lib.js?v=20261231035110';
import { t } from './i18n.js?v=20261231035110';
import { avatar } from './media.js?v=20261231035110';
import { read, sameMember, sendSame } from './db.js?v=20261231035110';
import { dayMonth, shortTime } from './pubhead.js?v=20261231035110';

// From app.js: { rpc, here, flash, isAdmin, isOffice, openReports, recount, guard }. rpc(fn, args, signal) is the database call
// behind the 30-minute idle check: never import the client here. openReports(n) is the number beside Reports in the menu
// (null: not known), recount() reads it again. guard(f): leaving the page asks first while f() is true; guard(null, f) stops that.
let ctx = null, rpc = null;
export function initReports(c) { ctx = c; rpc = c.rpc; }

const SIZE = 50, MOST = 200, STATUSES = ['open', 'done', 'all'], MESSAGE_MOST = 2000, REASONS = ['unwanted', 'unsafe', 'pretending', 'other'];
const PHONE = '(max-width: 700px)', MENU = '(min-width: 900px)';   // MENU: the menu is beside the page
const nameOf = n => n || t('net.former_member');
const reasonOf = r => t('reports.reason_' + (REASONS.includes(r) ? r : 'other'));
const isToday = d => new Date(d).toDateString() === new Date().toDateString();
const dayOf = d => isToday(d) ? t('cal.today') : dayMonth(d);
const timeOf = d => isToday(d) ? t('reports.today_at', { time: shortTime(d) }) : t('reports.day_at', { date: dayMonth(d), time: shortTime(d) });
const statusOf = r => h('span', { class: 'pill small', 'data-st': r.status, i18n: 'reports.st_' + r.status });
const marks = r => h('span', { class: 'reportmarks' }, statusOf(r), r.new ? [' ', h('span', { class: 'bdg', i18n: 'feedback.new' })] : null);
const notAllowed = e => !!e && (e.code === '42501' || /not allowed|admins only/i.test(e.message || ''));

// The Reports page that is up now, with the report open on it (pop). An answer that comes late goes to this one, whichever
// page or pop-up asked for it.
let up = null;
// What's being written in a box over a report, { box, report, words, mine }, kept until it's sent or let go: the idle lock takes the
// page without asking. id and sent: the last send's own id, and its words
let draft = null;
const upNow = () => up && up.live() ? up : null;

export async function reportsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  if (!ctx.isOffice()) { location.hash = '#/admin'; return; }
  const st = { status: 'all', sort: 'sent_at', dir: 'desc' };
  // rows, total and counts are always one answer from the database, never counted by hand. `asking` is the read on its way:
  // { want: how many rows, more: from Show more, must: what's on screen is known to be old }
  let rows = [], total = 0, counts = {}, turn = 0, ready = false, asking = null, moreSaid = '';
  const heard = h('p', { class: 'sr-only', role: 'status' });   // read out, not shown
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
    let asks = null, replying = false;   // the reply being written, over the report; on its way
    const mind = new AbortController(), scrim = h('div', { class: 'reportscrim' }), beside = window.matchMedia(MENU);
    const who = h('div', { class: 'reportwho' }), inside = h('div', {});
    const x = h('button', { type: 'button', class: 'iconbtn dlgx', 'aria-label': t('common.close'), onclick: () => dlg.close() }, icon('x', 16));
    const dlg = h('dialog', { class: 'reportdlg', 'aria-labelledby': 'report-about' }, h('div', { class: 'reporttop' }, who, x), inside);
    const face = d => who.replaceChildren(avatar({ name: d.about, avatar_path: d.avatar_path }), h('div', {}, h('h2', { id: 'report-about', text: nameOf(d.about) }),
      d.about_line ? h('div', { class: 'hint small', text: d.about_line }) : null));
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
    on(window, 'beforeunload', e => { if (replying) { e.preventDefault(); e.returnValue = ''; } });   // reloading while it's being sent: did it go?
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
      const times = d.reported === 2 ? t('reports.twice') : t('reports.times', { count: d.reported });
      const blocks = d.blocked_by ? t('reports.blocked_by', { count: d.blocked_by }) : t('reports.blocked_none');
      const said = h('p', { class: 'warn', role: 'alert', hidden: true });
      const done = h('button', { type: 'button', class: 'btn withsax', onclick: () => markDone(done, said) }, icon('sax', 20), h('span', { i18n: 'reports.mark_done' }));
      inside.replaceChildren(h('div', { class: 'lbl', i18n: 'reports.whats_wrong' }), h('strong', { text: reasonOf(d.reason) }),
        d.note ? h('p', { class: 'reportnote', text: t('reports.quote', { note: d.note }) }) : '',
        h('div', { class: 'hint small reportfrom', text: t('reports.from', { name: nameOf(d.from), when: timeOf(d.sent_at) }) }),
        h('div', { class: 'lbl', text: t('reports.about_person', { name: d.about_first || nameOf(d.about) }) }), h('div', { text: times + ' · ' + blocks }),
        ...repliesOf(d),
        ...(d.status === 'done' ? [h('p', { class: 'reportstate' }, statusOf(d))]
          : [h('p', { class: 'hint small', i18n: 'reports.not_told' }), h('div', { class: 'reportend' }, said, replyTo(d), done)]));
    }

    // ---- the reply to whoever sent it (new-look 58 part 4) ----
    // can_reply: false when they have left or their address doesn't work; a database from before replies has no such key
    const fromFirst = d => d.from_first || nameOf(d.from);
    // The button, or why there is none
    const replyTo = d => d.can_reply ? h('button', { type: 'button', class: 'btn ghost replyto', text: t('reports.reply', { name: fromFirst(d) }), onclick: () => askReply(d) })
      : d.can_reply === false ? h('p', { class: 'hint small noreply', text: d.from ? t('reports.reply_no_address', { name: fromFirst(d) }) : t('reports.reply_left') }) : null;
    // What was written, what became of the email (r.email: 'waiting', 'sent' or 'not_sent'), and when
    const TOLD = { waiting: 'reports.reply_waiting', sent: 'reports.reply_sent', not_sent: 'reports.reply_not_sent' };
    const repliesOf = d => !(d.replies || []).length ? [] : [h('div', { class: 'lbl', i18n: d.replies.length > 1 ? 'reports.your_replies' : 'reports.your_reply' }),
      ...d.replies.map(r => h('div', { class: 'reportreply', tabindex: '-1', 'data-email': r.email },
        h('p', { class: 'reportnote', text: t('reports.quote', { note: r.message }) }),
        h('div', { class: 'hint small reportfrom' }, TOLD[r.email] ? [h('span', { class: r.email === 'not_sent' ? 'warn' : null, text: t(TOLD[r.email], { name: fromFirst(d) }) }), ' · '] : null, timeOf(r.sent_at))))];
    // A box over the report with words typed in it (el): they're never lost without asking. typed(): there are some, and they
    // aren't being sent. Every way out goes through letGo(), or through the page's own question (ctx.guard); draft covers the rest.
    const typing = (kind, el, busy) => {
      const typed = () => !busy() && !!el.value.trim();
      if (!draft || draft.box !== kind || draft.report !== row.id || !draft.mine()) draft = { box: kind, report: row.id, words: '', mine: sameMember() };
      const mine = draft;
      let asking = false;
      el.value = mine.words;
      el.addEventListener('input', () => { mine.words = el.value; });
      ctx.guard(typed);
      return { typed, draft: mine, over() { ctx.guard(null, typed); if (draft === mine) draft = null; },
        async letGo() {
          if (asking) return false;
          asking = true;
          const yes = !typed() || await appDialog({ title: t('wedit.throw_away_confirm'), ok: t('wedit.throw_away'), cancel: t('reports.keep_writing'), danger: true });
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
      asks = { nodes: [shade, ask], typed: () => replying || !!box.value.trim(),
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
      if (ok) { pg.isDone(row.id); if (dlg.isConnected && !asks) dlg.close(); pg.heard.textContent = t('reports.marked'); return; }
      console.error(r.error);
      if (pg.status(row.id) === 'done') return;   // saved by another press
      const gone = !!r.error && r.error.code === 'P0002';
      const words = gone ? t('reports.gone') : notAllowed(r.error) ? t('aflags.not_allowed') : t('reports.done_failed', { name: nameOf(row.about) });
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
