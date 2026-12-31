// The admin screens: the join list, blocked addresses, directory requests, Tim's stats and the feedback inbox. Moved out
// of app.js (ticket 10) so only an admin's browser loads them: app.js imports this file with import() once Admin opens,
// after the code check. The News wire's admin screens are loaded the same way, from wire_admin.js.
import './release.js?v=20261231123531';   // first: stops here if this file is from a newer release than the app that asked
import { h, field, fullName, isFormer, icon, noSuchFn, backLink, appDialog, planName, planLine, planUntil } from './lib.js?v=20261231123531';
import { track } from './activity.js?v=20261231123531';
import { t, locale, formatDate } from './i18n.js?v=20261231123531';
import { avatar } from './media.js?v=20261231123531';
import { dataTable, statusPill, kv as tkv } from './table.js?v=20261231123531';
import { ROLES } from './boards.js?v=20261231123531';

// From app.js: { sb, rpc, here, fail, flash, isAdmin, isOffice, adminKind, user, shortDay, decidedLine, isoDay }. The
// date helpers stay in app.js, which the News wire's admin screens and a business's inbox share.
// Each screen takes its navigation with ctx.here() and draws with its page, so a screen that loads after the member has
// moved on draws nothing (review-fixes 39).
// sb and rpc are the database calls behind the 30-minute idle check (askFirst in admin_lock.js): never import the client here.
let ctx = null, sb = null, rpc = null;
export function initAdmin(c) { ctx = c; sb = c.sb; rpc = c.rpc; }
const fail = e => ctx.fail(e), flash = (...k) => ctx.flash(...k);
const adminKind = () => ctx.adminKind();   // a table's own ctx is a different thing, so the screens call this
const shortDay = d => ctx.shortDay(d), decidedLine = (by, at) => ctx.decidedLine(by, at), isoDay = d => ctx.isoDay(d);
const back = (href, key) => backLink(href, t(key));
const dayTime = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).format(new Date(d));
// An event's date as formatDate gives it, plus the year: private events are listed with no title, so two a year apart
// would look alike (review-fixes 66)
const eventDate = (d, timeZone) => {
  try {
    return new Intl.DateTimeFormat(locale(), { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric', hour: 'numeric', minute: '2-digit',
      timeZone: timeZone || undefined }).format(new Date(d));
  } catch (e) { return new Date(d).toLocaleString(); }
};

// Admin → Blocked addresses: bounced or marked as spam. Nothing is sent to them until cleared (super admin only;
// it can't be undone from here, so it's a red outline and never runs in bulk). Addresses come back partly hidden;
// Clear works by a key, so the full address never reaches the screen.
export async function adminBlockedView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  const clear = (b, ctx) => (adminKind() && adminKind() !== 'super') ? null : h('button', { type: 'button', class: 'btn small danger', i18n: 'blocked.clear', onclick: async e => {
    e.stopPropagation();
    if (!confirm(t('blocked.clear_confirm', { email: b.email }))) return;
    const { error } = await sb.rpc('admin_email_block_clear', { p_key: b.key });
    if (error) return fail(error); track('admin_block_clear'); ctx.close(); ctx.reload(); } });
  const why = b => b.reason === 'bounced' ? (b.why ? t('blocked.bounced_why', { why: b.why }) : t('blocked.bounced'))
    : b.reason === 'unsubscribed' ? t('blocked.unsubscribed') : t('blocked.spam');
  const table = dataTable({
    id: 'admin_blocked', user: ctx.user(),
    statuses: [{ key: 'blocked', label: t('blocked.st_blocked') }, { key: 'cleared', label: t('blocked.st_cleared') }, { key: 'all', label: t('admin.all') }],
    searchLabel: t('blocked.search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'email', label: t('blocked.col_address'), always: true, cell: b => h('strong', { text: b.email }) },
      { key: 'why', label: t('blocked.col_why'), sort: 'reason', cell: b => h('span', {}, why(b), b.muted ? h('div', { class: 'hint small', text: t('blocked.also_muted', { names: b.muted }) }) : null) },
      { key: 'when', label: t('blocked.col_when'), sort: 'created_at', dir: 'desc', cell: b => shortDay(b.created_at) },
      { key: 'status', label: t('table.status'), cell: b => h('div', {}, statusPill(b.status, t('blocked.st_' + b.status), b.status === 'blocked'), decidedLine(b.cleared_by, b.cleared_at)) }],
    fetch: async q => { const { data, error } = await sb.rpc('admin_email_blocks_page', { p_status: q.status, p_q: q.q || null, p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset }); if (error) throw error; return data; },
    rowId: b => b.key, rowName: b => b.email,
    actions: (b, ctx) => b.status === 'blocked' ? clear(b, ctx) : null,
    phone: b => h('div', { class: 'hint', text: [why(b), shortDay(b.created_at)].join(' · ') }),
    panel: (b, ctx) => h('div', {}, statusPill(b.status, t('blocked.st_' + b.status), b.status === 'blocked'),
      h('h2', { class: 'h2', text: b.email }),
      tkv(t('blocked.col_why'), why(b)), tkv(t('blocked.col_when'), dayTime(b.created_at)),
      b.muted ? tkv(t('blocked.muted'), b.muted) : null,
      b.cleared_at ? tkv(t('blocked.st_cleared'), [b.cleared_by, dayTime(b.cleared_at)].filter(Boolean).join(' · ')) : null,
      b.status === 'blocked' ? h('div', { class: 'btns' }, clear(b, ctx)) : null,
      b.status === 'blocked' ? h('p', { class: 'hint', i18n: (adminKind() && adminKind() !== 'super') ? 'blocked.super_only' : 'blocked.clear_hint' }) : null),
    empty: q => t(q.q ? 'table.none_match' : q.status === 'blocked' ? 'blocked.none' : 'table.empty') });
  page(h('section', { class: 'card pinned blocked wide' },
    h('h1', { i18n: 'blocked.heading' }), h('p', { class: 'hint', i18n: 'blocked.intro' }), table));
}

// Admin → Directory requests (ticket 20): members who hit the daily request limit on several days in a week, or whose
// last requests were mostly ignored or declined. admin_request_flags() (contract: the header of
// supabase/migrations/20261209153442_directory_no_spam.sql) answers the whole list and the rules at once; chips, search, sort and
// paging are done here. Counts only: never a message anyone wrote.
const FLAG_KINDS = ['daily_limit', 'ignored_or_declined'];
export async function adminFlagsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  track('admin_request_flags');
  const rules = h('p', { class: 'hint aflags-rules' });
  const flagPills = m => h('span', { class: 'pills' }, (m.flags || []).filter(f => FLAG_KINDS.includes(f)).map(f => h('span', { class: 'pill small aflag', 'data-flag': f, text: t('aflags.flag_' + f) })));
  const lastLine = m => { const l = m.last_requests || {};
    return t('aflags.last_line', { considered: l.considered || 0, ignored: l.ignored || 0, declined: l.declined || 0, accepted: l.accepted || 0 }); };
  const nameOf = m => m.name || [m.first_name, m.last_name].filter(Boolean).join(' ') || '@' + m.handle;
  let all = null, refused = false;
  const read = async () => {
    let r = await sb.rpc('admin_request_flags');
    if (r.error && r.error.code !== '42501' && !noSuchFn(r.error)) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('admin_request_flags'); }
    return r;
  };
  const table = dataTable({
    id: 'admin_flags', user: ctx.user(),
    statuses: [{ key: 'all', label: t('admin.all') }, ...FLAG_KINDS.map(k => ({ key: k, label: t('aflags.flag_' + k) }))],
    searchLabel: t('aflags.search'), sort: { key: 'limit_days', dir: 'desc' },
    columns: [
      { key: 'name', label: t('admin.col_name'), sort: 'name', always: true, cell: m => h('span', { class: 'ct-who' }, h('strong', { text: nameOf(m) }),   // the row opens the panel, which links to their page
        m.handle ? h('span', { class: 'sub hint', text: ' @' + m.handle }) : null) },
      { key: 'flags', label: t('aflags.col_flags'), cell: flagPills },
      { key: 'limit_days', label: t('aflags.col_limit_days'), sort: 'limit_days', dir: 'desc', cell: m => String(m.limit_days || 0) },
      { key: 'sent_7d', label: t('aflags.col_sent'), sort: 'sent_7d', dir: 'desc', cell: m => String(m.sent_7d || 0) },
      { key: 'last', label: t('aflags.col_last'), cell: m => h('span', { class: 'small', text: lastLine(m) }) }],
    rowName: nameOf,
    phone: m => h('div', {}, flagPills(m), h('p', { class: 'hint', text: t('aflags.phone_line', { days: m.limit_days || 0, sent: m.sent_7d || 0 }) }), h('p', { class: 'hint', text: lastLine(m) })),
    panel: m => h('div', {}, flagPills(m), h('h2', { class: 'h2', text: nameOf(m) }),
      tkv(t('aflags.col_limit_days'), String(m.limit_days || 0)), tkv(t('aflags.col_sent'), String(m.sent_7d || 0)), tkv(t('aflags.col_last'), lastLine(m)),
      m.handle ? h('p', { class: 'btns' }, h('a', { class: 'btn small ghost', href: '#/m/' + encodeURIComponent(m.handle), i18n: 'aflags.open_card' })) : null),
    fetch: async s => {
      if (!all) {   // read once (each call is logged in the admin audit); chips, search and sort work on that
        const { data, error } = await read();
        if (error) { console.error(error); refused = error.code === '42501'; return null; }
        all = data || {};
        const r = all.rules || {};
        rules.textContent = all.rules ? t('aflags.rules', { daily_limit: r.daily_limit ?? 20, limit_days: r.limit_days ?? 2, window_days: r.window_days ?? 7, last: r.last ?? 20, min: r.min ?? 6, ignored_after_days: r.ignored_after_days ?? 7 }) : '';
      }
      let list = Array.isArray(all.members) ? all.members.slice() : [];
      const q = (s.q || '').toLowerCase();
      if (q) list = list.filter(m => [nameOf(m), m.handle].join(' ').toLowerCase().includes(q));
      const counts = { all: list.length }; FLAG_KINDS.forEach(k => { counts[k] = list.filter(m => (m.flags || []).includes(k)).length; });
      if (s.status && s.status !== 'all') list = list.filter(m => (m.flags || []).includes(s.status));
      const key = { name: m => nameOf(m).toLowerCase(), limit_days: m => m.limit_days || 0, sent_7d: m => m.sent_7d || 0 }[s.sort] || (m => nameOf(m).toLowerCase()), dir = s.dir === 'asc' ? 1 : -1;
      list.sort((x, y) => { const a = key(x), b = key(y); return (a < b ? -1 : a > b ? 1 : 0) * dir || nameOf(x).localeCompare(nameOf(y)); });
      return { counts, total: list.length, rows: list.slice(s.offset, s.offset + s.limit) };
    },
    failed: retry => h('div', { role: 'alert' }, h('p', { class: 'typed', i18n: refused ? 'aflags.not_allowed' : 'aflags.load_failed' }),
      refused ? null : h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => { all = null; retry(); } })),
    empty: s => t(s.q ? 'table.none_match' : 'aflags.none') });
  page(h('section', { class: 'card pinned wide aflags' },
    h('h1', { i18n: 'aflags.heading' }), h('p', { class: 'hint', i18n: 'aflags.intro' }), rules, table));
}

// Admin → Jobs and emails (tickets 16 and 17): read only. admin_jobs() (contract: Part 3 of the tickets' design) answers
// each scheduled job's latest answer, the problems of the last 30 days, the emails that gave up and the open failed
// deletions, in one call. Nothing in it names a member; the problem and reason texts are the database's own English.
// Nothing here changes anything: no send again, no clear.
const JOB_NAMES = ['emails', 'reminders', 'account-delete', 'wire-process'];
const EMAIL_KINDS = ['invite', 'guest_invite', 'confirm', 'work_confirm', 'thanks', 'cover_reminder', 'wire_approval', 'wire_claim', 'reminder', 'account'];
const DELETE_STEPS = ['database', 'pictures'];
export async function adminJobsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  track('admin_jobs');
  const named = (list, prefix, v) => list.includes(v) ? t(prefix + String(v).replace(/-/g, '_')) : String(v ?? '—');   // an unknown name shows as it is
  const when = d => d ? dayTime(d) : '—';
  const body = h('div', { class: 'ajobs-body' }, h('p', { class: 'hint', i18n: 'common.loading' }));
  page(h('section', { class: 'card pinned wide ajobs' },
    h('h1', { i18n: 'admin.jobs_heading' }), h('p', { class: 'hint', i18n: 'admin.jobs_intro' }), body));
  const read = async () => {
    let r = await sb.rpc('admin_jobs');
    if (r.error && r.error.code !== '42501' && !noSuchFn(r.error)) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('admin_jobs'); }
    return r;
  };
  const { data, error } = await read();
  if (!body.isConnected) return;   // they went elsewhere while it loaded
  if (error) {   // a refusal says so; anything else (a database without admin_jobs() included) is the usual error, with Try again
    console.error(error);
    const refused = error.code === '42501';
    return body.replaceChildren(h('div', { role: 'alert', class: 'ajobs-failed' }, h('p', { class: 'typed', i18n: refused ? 'aflags.not_allowed' : 'common.error' }),
      refused ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(adminJobsView) }))));
  }
  const d = data || {}, arr = k => Array.isArray(d[k]) ? d[k] : [];
  const part = (key, rows, emptyKey, line) => h('section', { class: 'ajobs-part', 'data-part': key }, h('h2', { class: 'h2', i18n: 'admin.jobs_' + key }),
    rows.length ? h('ul', { class: 'plain ajobs-list' }, rows.map(line)) : h('p', { class: 'hint ajobs-empty', i18n: emptyKey }));
  const jobs = part('scheduled', arr('jobs'), 'admin.jobs_none', j => h('li', { 'data-job': j.job },
    h('div', { class: 'ajobs-head' }, h('strong', { text: named(JOB_NAMES, 'admin.job_', j.job) }), ' ',
      j.ok ? statusPill('ok', t('admin.jobs_fine')) : statusPill('problem', t('admin.jobs_problem'), true)),
    h('p', { class: 'hint small', text: j.answered_at ? t('admin.jobs_answered', { when: when(j.answered_at) }) : t('admin.jobs_never') }),
    j.ok ? null : h('p', { class: 'ajobs-why', text: j.problem || '—' })));
  const problems = h('div', { class: 'ajobs-sub', 'data-part': 'problems' }, h('h3', { i18n: 'admin.jobs_problems' }),
    arr('problems').length ? h('ul', { class: 'plain ajobs-list' }, arr('problems').map(p => h('li', {},
      h('div', { class: 'ajobs-head' }, h('strong', { text: named(JOB_NAMES, 'admin.job_', p.job) })),
      h('p', { class: 'ajobs-why', text: p.problem || '—' }),
      h('p', { class: 'hint small', text: t('admin.jobs_problem_line', { first: when(p.first_at), last: when(p.last_at), times: p.times ?? 1 }) }))))
      : h('p', { class: 'hint ajobs-empty', i18n: 'admin.jobs_problems_none' }));
  jobs.append(problems);
  const stuck = part('stuck', arr('stuck'), 'admin.jobs_stuck_none', s => h('li', {},
    h('div', { class: 'ajobs-head' }, h('strong', { text: named(EMAIL_KINDS, 'admin.kind_', s.kind) })),
    h('p', { class: 'hint small', text: t('admin.jobs_stuck_line', { tries: s.tries ?? 0, when: when(s.last_try_at) }) }),
    s.reason ? h('p', { class: 'ajobs-why', text: s.reason }) : null));
  const deletions = part('deletions', arr('deletions'), 'admin.jobs_deletions_none', x => h('li', {},
    h('div', { class: 'ajobs-head' }, h('strong', { text: named(DELETE_STEPS, 'admin.step_', x.step) })),
    h('p', { class: 'hint small', text: when(x.failed_at) }),
    x.error ? h('p', { class: 'ajobs-why', text: x.error }) : null));
  body.replaceChildren(jobs, stuck, deletions);
}

// Admin → Private events (hidden events 12): the office account only. A list with no titles (admin_hidden_events()), and
// "Open", which reads one event (admin_event_open()) and which the database writes in the admin log. So Open is asked
// once per press and never tried again by itself, and what comes back is kept nowhere but on the screen: it isn't in the
// address, so a reload, a new language or the way back shows the list, and another look is another press.
// Read only, and no link to #/event/<id>: the office account isn't one of the event's readers.
const refusedCall = e => e.code === '42501' || /not allowed/i.test(e.message || '');
const answerOf = s => !s || s === 'invited' ? t('invites.no_reply') : ['going', 'maybe', 'not_going'].includes(s) ? t('rsvp.' + s) : String(s);
export async function adminPrivateView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  if (!ctx.isOffice()) { location.hash = '#/admin'; return; }
  const body = h('div', {}, h('p', { class: 'hint', i18n: 'common.loading' }));
  page(h('section', { class: 'card pinned wide aprivate' },
    h('h1', { i18n: 'admin.private_heading' }), h('p', { class: 'hint', i18n: 'admin.private_sub' }), body));
  let r = await sb.rpc('admin_hidden_events');
  if (r.error && !refusedCall(r.error) && !noSuchFn(r.error)) { await new Promise(ok => setTimeout(ok, 1200)); r = await sb.rpc('admin_hidden_events'); }
  if (!body.isConnected) return;   // they went elsewhere while it loaded
  if (r.error) {
    console.error(r.error);
    const refused = refusedCall(r.error);
    return body.replaceChildren(h('div', { role: 'alert' }, h('p', { class: 'typed', i18n: refused ? 'aflags.not_allowed' : 'common.error' }),
      refused ? null : h('p', { class: 'btns' }, h('button', { type: 'button', class: 'btn small', i18n: 'common.try_again', onclick: () => nav.run(adminPrivateView) }))));
  }
  const list = Array.isArray(r.data) ? r.data : [];
  if (!list.length) return body.replaceChildren(h('p', { class: 'hint', i18n: 'admin.private_none' }));
  let opening = false;
  const row = e => {
    const said = h('p', { class: 'typed', role: 'alert', hidden: true });
    const say = key => { said.textContent = key ? t(key) : ''; said.hidden = !key; };
    const open = async () => {
      if (opening) return;
      opening = true; say(null);
      const { data: d, error } = await sb.rpc('admin_event_open', { p_event: e.id });
      opening = false;
      if (error) { console.error(error); return say(refusedCall(error) ? 'aflags.not_allowed' : 'common.error'); }
      if (d && d.status === 'ok' && d.event) { if (page(privateEventCard(d, () => nav.run(adminPrivateView)))) window.scrollTo(0, 0); return; }
      say(d && d.status === 'not_found' ? 'admin.private_gone' : d && d.status === 'not_hidden' ? 'admin.private_not_private' : 'common.error');
    };
    return h('li', { 'data-id': e.id }, h('div', { class: 'ajobs-head' }, h('strong', { text: e.business || '—' }), h('span', { class: 'hint', text: eventDate(e.starts_at, e.timezone) }),
      e.cancelled ? h('span', { class: 'pill', i18n: 'series.cancelled' }) : null,
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'admin.private_open', onclick: open })), said);
  };
  body.replaceChildren(h('ul', { class: 'plain ajobs-list' }, list.map(row)));
}
// What admin_event_open() answered, to read. An anonymous answer has no name: "—", as the app shows a person it can't name.
function privateEventCard(d, toList) {
  const e = d.event, arr = k => Array.isArray(d[k]) ? d[k] : [];
  const nameOf = p => p.anonymous || (p.first_name == null && p.last_name == null) ? '—' : fullName(p);
  const dayKey = x => new Intl.DateTimeFormat('en-CA', { timeZone: e.timezone || undefined, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(x));
  const end = !e.ends_at ? '' : dayKey(e.ends_at) === dayKey(e.starts_at)   // as the event page: just the time on the same day
    ? new Intl.DateTimeFormat(locale(), { timeZone: e.timezone || undefined, hour: 'numeric', minute: '2-digit' }).format(new Date(e.ends_at)) : eventDate(e.ends_at, e.timezone);
  const people = (part, key, rows) => h('section', { class: 'ajobs-part', 'data-part': part }, h('h2', { class: 'h2', i18n: key }),
    rows.length ? h('ul', { class: 'plain ajobs-list' }, rows.map(([name, status]) => h('li', { class: 'ajobs-head' }, h('span', { text: name }),
      h('span', { class: 'pill' + (status === 'going' ? ' on' : ''), text: answerOf(status) })))) : h('p', { class: 'hint', i18n: 'invites.none_here' }));
  const up = back('#/admin/private', 'admin.private_heading');
  up.addEventListener('click', ev => { ev.preventDefault(); toList(); });   // the address is already the list's
  return h('section', { class: 'card pinned wide aprivate-event' }, up,
    h('p', { class: 'hint', role: 'status', text: t('admin.private_opened', { time: dayTime(d.opened_at) }) }),
    h('h1', { text: e.title || '—' }),
    h('p', { class: 'when strong', text: eventDate(e.starts_at, e.timezone) + (end ? ' – ' + end : '') }),
    e.series_id ? h('p', {}, h('span', { class: 'pill', i18n: 'series.repeats_chip' })) : null,
    e.cancelled ? h('p', { class: 'banner', i18n: 'evpage.cancelled' }) : null,
    h('p', { class: 'hint', i18n: 'admin.private_readonly' }),
    tkv(t('stats.business'), e.business && e.business.name),
    tkv(t('events.organizers'), arr('organizers').map(nameOf).join(', ')),
    tkv(t('events.venue'), e.venue), tkv(t('events.address'), e.address), tkv(t('events.city'), e.city),
    tkv(t('events.visibility'), t('events.visibility_' + e.visibility)),
    tkv(t('events.email_guests'), t(e.email_guests === false ? 'events.email_guests_no' : 'events.email_guests_yes')),   // null means yes
    e.description ? tkv(t('events.description'), h('p', { class: 'typed pre', text: e.description })) : null,
    people('people', 'admin.private_people', arr('people').map(p => [nameOf(p), p.status])),
    people('guests', 'admin.private_guests', arr('guests').map(g => [g.name || '—', g.status])));
}

// Admin → Join requests (canvas "Admin → Join requests as a table"). Waiting first; approved and declined rows stay
// with who decided and when, and can be undone (an approval only until they've joined). Approving sends the welcome
// email; declining sends nothing. Each row says how they came in; a card link that brought 20 or more sign-ups in a
// week shows HELD (the spam watch).
const JOIN_STATUSES = ['waiting', 'approved', 'declined', 'all'];
const VIAS = ['website', 'card', 'share', 'event', 'event_invite', 'invite_link', 'news_wire'];
// No event to name: a hidden event this admin isn't a reader of (hidden events 07). It says "Private" (Tim, 22 Dec).
function cameThrough(r) {
  const who = r.brought_by && r.brought_by.name;
  return h('span', { class: 'came' }, t('admin.via_' + (VIAS.includes(r.came_via) ? r.came_via : 'website'), { name: who || '?', event: (r.event && r.event.title) || t('admin.via_private') }),
    r.held ? h('span', { class: 'tag held', title: t('admin.held_hint', { count: r.card_week }), i18n: 'admin.held' }) : null);
}
async function sendWelcome(id) {
  const { data, error } = await sb.functions.invoke('welcome', { body: { signup_id: id } });
  return !error && data && data.ok;
}
async function decideSignups(ids, decision) {
  const { data, error } = await sb.rpc('admin_signup_decide', { p_ids: ids, p_decision: decision });
  if (error) { fail(error.message && error.message.includes('already joined') ? t('admin.undo_joined') : error); return false; }
  const changed = data || [];
  track('admin_signup_' + decision, String(changed.length));
  if (decision === 'approve') {
    let sent = 0;
    for (const id of changed) if (await sendWelcome(id)) sent++;
    flash(changed.length === 1 ? t(sent ? 'admin.approved_sent' : 'admin.approved_not_sent') : t('admin.approved_many', { count: changed.length, sent }), sent === changed.length ? 'ok' : null);
  } else if (decision === 'decline') flash(t(changed.length === 1 ? 'admin.declined_flash' : 'admin.declined_many', { count: changed.length }));
  else flash(t('admin.undone_flash'));
  return true;
}

export async function adminView(arg) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  const statusLabel = r => t('admin.st_' + r.status);
  const pill = r => statusPill(r.status, statusLabel(r), r.status === 'waiting');
  const act = (r, ctx) => {
    const go = (decision, ev) => async e => { if (ev) ev(e); e.stopPropagation(); e.target.disabled = true; if (await decideSignups([r.id], decision)) ctx.reload(); else e.target.disabled = false; };
    if (r.status === 'waiting') return [h('button', { type: 'button', class: 'btn small', i18n: 'admin.approve', onclick: go('approve') }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'admin.decline', onclick: go('decline') })];
    if (r.status === 'approved' && r.has_card) return h('span', { class: 'hint small', text: t('admin.joined', { handle: r.handle }) });
    return h('button', { type: 'button', class: 'linkbtn', i18n: 'admin.undo', onclick: go('undo') });
  };
  const table = dataTable({
    id: 'admin_joins', user: ctx.user(), status: JOIN_STATUSES.includes(arg) ? arg : null,
    statuses: JOIN_STATUSES.map(k => ({ key: k, label: t('admin.' + k) })),
    filters: [
      { key: 'via', label: t('admin.col_came'), options: d => (d.vias || []).filter(v => VIAS.includes(v)).map(v => [v, t('admin.via_short_' + v)]) },
      { key: 'city', label: t('admin.col_city'), options: d => (d.cities || []).map(c => [c, c]) }],
    searchLabel: t('admin.search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'name', label: t('admin.col_name'), sort: 'name', always: true, cell: r => h('span', { class: 'withpic' }, h('span', { class: 'av sm', 'aria-hidden': 'true', text: ((r.first_name || '?')[0] + (r.last_name || '')[0] || '').toUpperCase() }), h('strong', { text: `${r.first_name} ${r.last_name}` })) },
      { key: 'email', label: t('admin.email'), sort: 'email', cell: r => h('span', { class: 'small', text: r.email }) },
      { key: 'city', label: t('admin.col_city'), sort: 'city', cell: r => r.city || '—' },
      { key: 'role', label: t('person.role'), cell: r => r.roles || '—' },
      { key: 'business', label: t('admin.col_business'), cell: r => r.company || '—' },
      { key: 'came', label: t('admin.col_came'), sort: 'came_via', cell: cameThrough },
      { key: 'heard', label: t('admin.heard'), hidden: true, cell: r => h('span', { class: 'hint', text: r.heard_about || '—' }) },
      { key: 'signed', label: t('admin.col_signed'), sort: 'created_at', dir: 'desc', cell: r => shortDay(r.created_at) },
      { key: 'status', label: t('table.status'), sort: 'status', cell: r => h('div', {}, pill(r), r.status !== 'waiting' ? decidedLine(r.decided_by, r.decided_at) : null) }],
    fetch: async q => {
      const { data, error } = await sb.rpc('admin_signups_page', { p_status: q.status, p_q: q.q || null, p_via: q.filters.via || null, p_city: q.filters.city || null,
        p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return data; },
    rowName: r => `${r.first_name} ${r.last_name}`,
    bulk: [
      { key: 'approve', primary: true, label: n => t('admin.approve_n', { count: n }), applies: r => r.status === 'waiting', run: rs => decideSignups(rs.map(r => r.id), 'approve') },
      { key: 'decline', label: n => t('admin.decline_n', { count: n }), applies: r => r.status === 'waiting', run: rs => decideSignups(rs.map(r => r.id), 'decline') }],
    actions: act,
    phone: r => h('div', {}, h('div', { class: 'hint', text: [r.roles, r.company, r.city].filter(Boolean).join(' · ') }),
      h('div', { class: 'hint small' }, cameThrough(r), ' · ', shortDay(r.created_at)), r.status !== 'waiting' ? h('div', {}, pill(r), decidedLine(r.decided_by, r.decided_at)) : null),
    panel: (r, ctx) => h('div', { class: 'joinpanel' }, pill(r),
      h('h2', { class: 'h2', text: `${r.first_name} ${r.last_name}` }),
      h('div', { class: 'hint', text: [r.roles, r.company].filter(Boolean).join(' · ') }),
      tkv(t('admin.col_signed'), h('span', {}, dayTime(r.created_at), ' · ', cameThrough(r))),
      tkv(t('admin.email'), r.email), tkv(t('profile.work_email'), r.work_email), tkv(t('admin.col_city'), r.city),
      r.linkedin ? tkv(t('admin.link'), /^https?:\/\//i.test(r.linkedin) ? h('a', { href: r.linkedin, target: '_blank', rel: 'noopener noreferrer nofollow', text: r.linkedin.replace(/^https?:\/\//i, '') }) : r.linkedin) : null,
      tkv(t('admin.heard'), r.heard_about),
      r.status !== 'waiting' && r.decided_at ? tkv(t('admin.decided'), [r.decided_by, dayTime(r.decided_at)].filter(Boolean).join(' · ')) : null,
      r.status === 'approved' ? tkv(t('admin.welcome'), r.has_card ? t('admin.has_card', { handle: r.handle }) : r.welcome_sent_at ? t('admin.welcome_sent', { date: formatDate(r.welcome_sent_at) }) : t('admin.welcome_not_sent')) : null,
      h('div', { class: 'btns' }, act(r, ctx),
        r.status === 'approved' && !r.has_card ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'admin.resend', onclick: async e => {
          e.target.disabled = true; flash(t(await sendWelcome(r.id) ? 'admin.resent' : 'admin.approved_not_sent')); ctx.reload(); } }) : null),
      r.status === 'waiting' ? h('p', { class: 'hint', i18n: 'admin.decide_hint' }) : null),
    empty: q => t(q.q || Object.keys(q.filters).length ? 'table.none_match' : q.status === 'waiting' ? 'admin.empty_waiting' : 'admin.empty') });
  page(h('section', { class: 'card pinned wide' },
    h('div', { class: 'headrow' }, h('h1', { i18n: 'admin.heading' }), h('span', { class: 'tag', i18n: 'admin.two_factor_tag' })),
    h('p', { class: 'hint', i18n: 'admin.intro' }), table));
}

// ---------- Tim's stats: totals only, never who did what ----------
export async function statsView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  const st = statsView.state = statsView.state || { period: 'month', city: '' };
  const today = new Date(), iso = isoDay;   // local dates: toISOString() would start NZ's month a day early
  const ranges = {
    month: [new Date(today.getFullYear(), today.getMonth(), 1), today],
    last_month: [new Date(today.getFullYear(), today.getMonth() - 1, 1), new Date(today.getFullYear(), today.getMonth(), 0)],
    year: [new Date(today.getFullYear(), today.getMonth() - 11, 1), today],
    all: [new Date(2020, 0, 1), today]
  };
  const [from, to] = ranges[st.period];
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const pFrom = iso(from), pTo = iso(to), pCity = st.city || null;   // kept, so the file asks for just what this page shows
  const { data: d, error } = await sb.rpc('admin_stats', { p_from: pFrom, p_to: pTo, p_city: pCity });
  if (error) return fail(error);
  const nf = new Intl.NumberFormat(locale());
  const pct = (a, b) => b ? Math.round(a / b * 100) + '%' : '—';
  const sel = (key, opts, val, on) => h('label', { class: 'f inline' }, h('span', { i18n: key }),
    h('select', { onchange: e => on(e.target.value) }, opts.map(([v, label]) => h('option', { value: v, selected: v === val, text: label }))));
  const tl = d.tiles;
  const tile = (key, n, sub) => h('div', { class: 'stile' }, h('p', { class: 'label', i18n: key }), h('p', { class: 'n', text: nf.format(n) }), sub ? h('p', { class: 'hint small', text: sub }) : null);
  const panel = (key, sub, ...kids) => h('section', { class: 'spanel' }, h('h2', { i18n: key }), sub ? h('p', { class: 'hint small', text: sub }) : null, ...kids);
  const table = (heads, rows) => h('div', { class: 'tablewrap' }, h('table', { class: 'stable' },
    h('thead', {}, h('tr', {}, heads.map(k => h('th', { i18n: k })))), h('tbody', {}, rows)));
  // after signing in
  const af = d.after || {}, act = af.active || 0;
  const afterRows = [['share', 'stats.did_share'], ['rsvp', 'stats.did_rsvp'], ['contact', 'stats.did_contact'], ['conversation', 'stats.did_conversation'],
    ['follow', 'stats.did_follow'], ['help', 'stats.did_help'], ['nothing', 'stats.did_nothing']].map(([k, label]) => {
    const p = act ? Math.round((af[k] || 0) / act * 100) : 0;
    return h('div', { class: 'sbar', title: `${t(label)}: ${af[k] || 0} / ${act}` }, h('span', { i18n: label }),
      h('span', { class: 'track' }, h('span', { class: 'fill' + (k === 'nothing' ? ' grey' : ''), style: `width:${p}%` })), h('span', { class: 'num', text: p + '%' }));
  });
  // connections by kind, per week
  const weeks = d.weeks || [], maxW = Math.max(1, ...weeks.map(w => w.scan + w.request + w.intro));
  const wk = w => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' }).format(new Date(w.week + 'T00:00:00'));
  const weekChart = weeks.length ? h('div', { class: 'swk' }, weeks.slice(-16).map(w => h('div', { class: 'wcol', title: `${wk(w)} · ${t('stats.scan')} ${w.scan}, ${t('stats.request')} ${w.request}, ${t('stats.intro')} ${w.intro}` },
    h('span', { class: 'tot', text: String(w.scan + w.request + w.intro) }),
    h('span', { class: 'wseg intro', style: `height:${w.intro / maxW * 150}px` }), h('span', { class: 'wseg request', style: `height:${w.request / maxW * 150}px` }),
    h('span', { class: 'wseg scan', style: `height:${w.scan / maxW * 150}px` }), h('span', { class: 'wl', text: wk(w) })))) : h('p', { class: 'hint', i18n: 'stats.none' });
  // shares
  const shares = d.shares || [], sum = k => shares.reduce((n, s) => n + (s[k] || 0), 0);
  const methodLabel = m => t('stats.m_' + m);
  // members per month
  const mm = d.members_by_month || [], maxM = Math.max(1, ...mm.map(m => m.total));
  const X = i => 40 + i * (420 / Math.max(1, mm.length - 1)), Y = v => 140 - v / maxM * 120;
  const NS = 'http://www.w3.org/2000/svg', svgEl = (tag, attrs, text) => { const e = document.createElementNS(NS, tag); for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v); if (text != null) e.textContent = text; return e; };
  const svg = svgEl('svg', { viewBox: '0 0 470 170', class: 'sline', role: 'img', 'aria-label': t('stats.members_chart') });
  svg.append(svgEl('line', { x1: 30, y1: 140, x2: 465, y2: 140, stroke: '#999' }),
    svgEl('text', { x: 0, y: 144, 'font-size': 11, fill: '#555' }, '0'), svgEl('text', { x: 0, y: 24, 'font-size': 11, fill: '#555' }, nf.format(maxM)),
    svgEl('polyline', { points: mm.map((m, i) => X(i) + ',' + Y(m.total)).join(' '), fill: 'none', stroke: '#be185d', 'stroke-width': 2 }));
  mm.forEach((m, i) => {
    const c = svgEl('circle', { cx: X(i), cy: Y(m.total), r: 4, fill: '#be185d', stroke: '#fff', 'stroke-width': 2 });
    const label = new Intl.DateTimeFormat(locale(), { month: 'short' }).format(new Date(m.month));
    c.append(svgEl('title', {}, label + ': ' + m.total)); svg.append(c);
    if (i % 2 === mm.length % 2 || i === mm.length - 1) svg.append(svgEl('text', { x: X(i), y: 162, 'font-size': 11, fill: '#555', 'text-anchor': 'middle' }, label));
  });
  const fbk = d.feedback || {};
  // The file, for the super admin only (new-look 126 part 20a). It's made from admin_stats_file's own answer, never from
  // the numbers on screen: that call writes the download in the admin log, so no answer means no file.
  // A cell a spreadsheet would run (= + - @, a tab or a line break first) gets a ' before it, as wire_sender.js
  // does; a real number is left alone.
  const cell = v => { const s = String(v ?? ''); return '"' + (typeof v !== 'number' && /^[=+\-@\t\r\n]/.test(s) ? "'" : '') + s.replace(/"/g, '""') + '"'; };
  const download = async e => {
    const btn = e.currentTarget; btn.disabled = true;
    const { data: f, error } = await sb.rpc('admin_stats_file', { p_from: pFrom, p_to: pTo, p_city: pCity });
    btn.disabled = false;
    if (error) return fail(error);
    const rows = [['section', 'item', 'value', 'value 2', 'value 3', 'value 4']];
    Object.entries(f.tiles).forEach(([k, v]) => rows.push(['tiles', k, v]));
    Object.entries(f.after || {}).forEach(([k, v]) => rows.push(['after signing in', k, v]));
    (f.weeks || []).forEach(w => rows.push(['connections by week', w.week, w.scan, w.request, w.intro]));
    (f.shares || []).forEach(s => rows.push(['shares', s.method, s.shares, s.opened, s.connected, s.joined]));
    (f.events || []).forEach(e => rows.push(['events', e.title, e.rsvps, e.checked_in, e.connections, e.business || '']));
    (f.members_by_month || []).forEach(m => rows.push(['members by month', m.month, m.total]));
    (f.help || []).forEach(x => rows.push(['help', x.slug, x.readers, x.did_after, x.not_helpful, x.anon_reads]));
    (f.missed || []).forEach(x => rows.push(['help searches with no results', x.q, x.n]));
    const text = rows.map(r => r.map(cell).join(',')).join('\n');
    const a = h('a', { href: URL.createObjectURL(new Blob([text], { type: 'text/csv' })), download: `familiar-strangers-stats-${pFrom}-${pTo}.csv` });
    document.body.append(a); a.click(); a.remove();
  };
  page(h('section', { class: 'card pinned stats' },
    h('nav', { class: 'crumbs' }, h('a', { href: '#/admin', i18n: 'admin.heading' }), h('span', { text: ' › ' }), h('span', { i18n: 'stats.heading' })),
    h('div', { class: 'headrow' }, h('div', {}, h('h1', { i18n: 'stats.heading' }), h('p', { class: 'hint', i18n: 'stats.only_you' })),
      h('div', { class: 'btns' },
        sel('stats.period', [['month', t('stats.p_month')], ['last_month', t('stats.p_last_month')], ['year', t('stats.p_year')], ['all', t('stats.p_all')]], st.period, v => { st.period = v; nav.run(statsView); }),
        sel('stats.city', [['', t('stats.all_cities')], ...(d.cities || []).map(c => [c, c])], st.city, v => { st.city = v; nav.run(statsView); }),
        adminKind() === 'super' ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'stats.csv', onclick: download }) : null)),
    h('div', { class: 'stiles' },
      tile('stats.active', tl.active, t('stats.of_members', { n: nf.format(tl.members), pct: pct(tl.active, tl.members) })),
      tile('stats.new_members', tl.new_members, t('stats.invited', { n: tl.new_invited })),
      tile('stats.connections', tl.connections, t('stats.by_scan', { n: tl.by_scan })),
      tile('stats.events', tl.events, t('stats.by_businesses', { n: tl.event_businesses })),
      tile('stats.checked_in', tl.checked_in, t('stats.from_rsvps', { n: tl.rsvps }))),
    h('div', { class: 'sgrid' },
      panel('stats.after_heading', t('stats.after_sub', { n: act }), h('div', { class: 'sbars' }, afterRows)),
      panel('stats.weeks_heading', t('stats.weeks_sub', { n: tl.checked_in }),
        h('div', { class: 'skey' }, ['scan', 'request', 'intro'].map(k => h('span', {}, h('span', { class: 'sw ' + k }), t('stats.' + k)))), weekChart)),
    panel('stats.shares_heading', t('stats.shares_sub'),
      h('div', { class: 'sfunnel' }, [['stats.f_shares', sum('shares'), null], ['stats.f_opened', sum('opened'), pct(sum('opened'), sum('shares'))],
        ['stats.f_connected', sum('connected'), pct(sum('connected'), sum('opened'))], ['stats.f_joined', sum('joined'), null]].map(([k, n, p]) =>
        h('div', {}, h('p', { class: 'label', i18n: k }), h('p', { class: 'n', text: nf.format(n) }), p ? h('p', { class: 'hint small', text: p }) : null))),
      shares.length ? table(['stats.way', 'stats.f_shares', 'stats.f_opened', 'stats.f_connected', 'stats.f_joined', 'stats.open_to_connect'],
        shares.map(s => h('tr', {}, h('td', { text: methodLabel(s.method) }), [s.shares, s.opened, s.connected, s.joined].map(v => h('td', { text: nf.format(v) })), h('td', {}, h('strong', { text: pct(s.connected, s.opened) })))))
        : h('p', { class: 'hint', i18n: 'stats.none' })),
    panel('stats.events_heading', t('stats.events_sub', { rate: pct(tl.checked_in, tl.rsvps) }),
      (d.events || []).length ? table(['stats.event', 'stats.business', 'stats.rsvps', 'stats.checked_in', 'stats.rate', 'stats.made'],
        d.events.map(e => h('tr', {}, h('td', {}, h('a', { href: '#/event/' + e.id, text: e.title })), h('td', { text: e.business || '—' }),
          h('td', { text: nf.format(e.rsvps) }), h('td', { text: nf.format(e.checked_in) }), h('td', { text: pct(e.checked_in, e.rsvps) }), h('td', {}, h('strong', { text: nf.format(e.connections) }))))) : h('p', { class: 'hint', i18n: 'stats.none' })),
    h('div', {},
      panel('stats.members_heading', t('stats.members_sub'), svg),
      panel('stats.help_heading', t('stats.help_sub'),
        (d.help || []).length ? table(['stats.article', 'stats.readers', 'stats.then_did', 'stats.didnt_read', 'stats.not_helpful'],
          d.help.map(x => h('tr', {}, h('td', {}, h('a', { href: '#/help/' + x.slug, text: x.title || x.slug })),
            h('td', { text: nf.format(x.readers) + (x.anon_reads ? ` (+${x.anon_reads})` : '') }),
            h('td', {}, h('strong', { text: pct(x.did_after, x.readers) })), h('td', { text: pct(x.did_without, x.not_readers) }), h('td', { text: nf.format(x.not_helpful) }))))
          : h('p', { class: 'hint', i18n: 'stats.none' }),
        (d.missed || []).length ? h('p', { class: 'small' }, t('stats.missed') + ' ', d.missed.map((m, i) => [i ? ', ' : null, h('strong', { text: `"${m.q}"` }), m.n > 1 ? ` ×${m.n}` : null])) : null)),
    panel('stats.feedback_heading', null,
      h('p', {}, t('stats.fb_line', { unread: fbk.unread || 0, bugs: fbk.bugs || 0 }), ' ', h('a', { href: '#/admin/feedback', i18n: 'stats.fb_open' })),
      (fbk.top || []).length ? h('ol', { class: 'stop' }, fbk.top.map(x => h('li', {}, h('span', { text: x.name }), h('span', { class: 'hint', text: ' · ' + t('stats.fb_members', { n: x.members }) })))) : h('p', { class: 'hint', i18n: 'stats.none' }))));
}

// Admin → Feedback, on the shared table part: Open first, then Planned and Done. The side panel holds the message,
// its tags, the status, Mark as read (the member then sees "Tim read your feedback") and Reply by email. Tags rank
// the most-requested features by number of members (the Tag filter lists them in that order).
export async function feedbackInboxView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  let tags = [];
  const day = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short' }).format(new Date(d));
  const whoOf = m => m.member ? fullName(m.member) : (m.email || '—');
  const setFb = async (id, args) => { const { error } = await sb.rpc('admin_feedback_set', Object.assign({ p_id: id }, args)); if (error) { fail(error); return false; } return true; };
  const tidyBox = h('div', { class: 'tidybox' });
  const drawTidy = () => tidyBox.replaceChildren(tags.length ? h('details', { class: 'tidy' }, h('summary', { i18n: 'feedback.tidy_tags' }),
    tags.map(tg => h('div', { class: 'tidyrow' }, h('span', { text: tg.name }),
      h('select', { 'aria-label': t('feedback.tag_kind'), onchange: async e => { const { error } = await sb.rpc('admin_feedback_tag_edit', { p_tag: tg.id, p_kind: e.target.value }); if (error) return fail(error); table.reload(); } },
        ['feature', 'subject'].map(k => h('option', { value: k, selected: tg.kind === k, i18n: 'feedback.kind_' + k }))),
      h('select', { 'aria-label': t('feedback.merge_into'), onchange: async e => { if (!e.target.value) return;
          const { error } = await sb.rpc('admin_feedback_tag_edit', { p_tag: tg.id, p_merge_into: e.target.value }); if (error) return fail(error); table.reload(); } },
        h('option', { value: '', i18n: 'feedback.merge_into' }), tags.filter(o => o.id !== tg.id).map(o => h('option', { value: o.id, text: o.name })))))) : '');
  const ranked = () => [...tags].sort((a, b) => (a.kind === b.kind ? 0 : a.kind === 'feature' ? -1 : 1) || b.members - a.members || a.name.localeCompare(b.name));
  const statusOf = m => h('div', {}, statusPill(m.status, t('feedback.status_' + m.status), m.status === 'open'), m.read_at ? null : [' ', h('span', { class: 'chip new', i18n: 'feedback.new' })]);
  const panel = (m, ctx) => {
    const again = () => ctx.reload();
    const meta = [m.member ? [m.member.roles, m.member.company].filter(Boolean).join(', ') : null,
      m.source === 'email' ? t('feedback.by_email') : t('feedback.from_app', { page: m.page || '—' }), m.locale].filter(Boolean).join(' · ');
    const adding = h('form', { class: 'addtag', hidden: true, onsubmit: async e => {
      e.preventDefault(); const name = adding.querySelector('input').value.trim(); if (!name) return;
      const { error } = await sb.rpc('admin_feedback_tag', { p_id: m.id, p_name: name, p_kind: adding.querySelector('select').value });
      if (error) return fail(error); again(); } },
      h('input', { list: 'fbtags', maxlength: 60, 'aria-label': t('feedback.tag_name') }),
      h('select', { 'aria-label': t('feedback.tag_kind') }, ['feature', 'subject'].map(k => h('option', { value: k, i18n: 'feedback.kind_' + k }))),
      h('button', { type: 'submit', class: 'btn small', i18n: 'feedback.add_tag' }));
    const quoted = '\n\n' + m.body.split('\n').map(l => '> ' + l).join('\n');
    return h('article', { class: 'fbmsg' + (m.read_at ? '' : ' unread') }, statusOf(m),
      h('div', { class: 'withpic', style: 'margin-top:12px' }, m.member ? avatar(m.member, 'sm') : null,
        h('div', {}, m.member ? h('a', { href: '#/m/' + encodeURIComponent(m.member.handle) }, h('strong', { text: whoOf(m) })) : h('strong', { text: whoOf(m) }),
          h('div', { class: 'hint', text: meta }))),
      tkv(t('feedback.col_sent'), dayTime(m.created_at)),
      h('p', { class: 'pre', text: m.body }),
      h('div', { class: 'tagchips' }, (m.tags || []).map(tg => h('span', { class: 'chip' + (tg.kind === 'feature' ? ' feature' : '') }, tg.name,
          h('button', { type: 'button', class: 'x', 'aria-label': t('common.remove'), onclick: async () => {
            const { error } = await sb.rpc('admin_feedback_tag', { p_id: m.id, p_name: tg.name, p_on: false }); if (error) return fail(error); again(); } }, '×'))),
        h('button', { type: 'button', class: 'chip add', text: '+ ' + t('feedback.tag'), onclick: () => { adding.hidden = !adding.hidden; if (!adding.hidden) adding.querySelector('input').focus(); } })),
      adding,
      h('div', { class: 'btns' },
        h('select', { 'aria-label': t('feedback.status'), onchange: async e => { if (await setFb(m.id, { p_status: e.target.value })) again(); } },
          ['open', 'planned', 'done'].map(v => h('option', { value: v, selected: m.status === v, i18n: 'feedback.status_' + v }))),
        h('button', { type: 'button', class: 'btn small' + (m.read_at ? ' ghost' : ''), onclick: async () => { if (await setFb(m.id, { p_read: !m.read_at })) again(); } },
          icon('check', 14), h('span', { i18n: m.read_at ? 'feedback.read_they_know' : 'feedback.mark_read' })),
        m.email ? h('a', { class: 'btn small ghost', href: 'mailto:' + m.email + '?subject=' + encodeURIComponent(t('feedback.reply_subject')) + '&body=' + encodeURIComponent(quoted),
          onclick: () => { sb.rpc('admin_feedback_set', { p_id: m.id, p_replied: true }); } }, h('span', { i18n: 'feedback.reply' })) : null),
      m.replied_at ? h('p', { class: 'hint', text: t('feedback.you_replied', { date: day(m.replied_at) }) }) : null);
  };
  const datalist = h('datalist', { id: 'fbtags' });
  const table = dataTable({
    id: 'admin_feedback', user: ctx.user(),
    statuses: ['open', 'planned', 'done', 'all'].map(k => ({ key: k, label: t('feedback.status_' + k) })),
    filters: [
      { key: 'source', label: t('feedback.from'), options: () => [['app', t('feedback.from_app_only')], ['email', t('feedback.from_email_only')]] },
      { key: 'tag', label: t('feedback.col_tag'), options: () => ranked().map(tg => [tg.id, `${tg.name} (${tg.members})`]) }],
    searchLabel: t('feedback.search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'from', label: t('feedback.from'), sort: 'from', always: true, cell: m => h('strong', { text: whoOf(m) }) },
      { key: 'page', label: t('feedback.col_page'), cell: m => h('span', { class: 'small', text: m.source === 'email' ? t('feedback.by_email') : (m.page || '—') }) },
      { key: 'message', label: t('feedback.col_message'), cell: m => h('span', { class: 'small', text: m.body.length > 90 ? m.body.slice(0, 88) + '…' : m.body }) },
      { key: 'tags', label: t('feedback.col_tag'), hidden: true, cell: m => (m.tags || []).map(tg => h('span', { class: 'chip' + (tg.kind === 'feature' ? ' feature' : ''), text: tg.name })) },
      { key: 'sent', label: t('feedback.col_sent'), sort: 'created_at', dir: 'desc', cell: m => day(m.created_at) },
      { key: 'status', label: t('table.status'), sort: 'read', dir: 'asc', cell: statusOf }],
    fetch: async q => {
      const { data, error } = await sb.rpc('admin_feedback_page', { p_status: q.status, p_source: q.filters.source || null, p_tag: q.filters.tag || null,
        p_q: q.q || null, p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return data; },
    onData: d => { tags = d.tags || []; datalist.replaceChildren(...tags.map(x => h('option', { value: x.name }))); drawTidy(); },
    rowName: whoOf,
    bulk: [{ key: 'read', primary: true, label: n => t('feedback.mark_read_n', { count: n }), applies: m => !m.read_at,
      run: async ms => { for (const m of ms) if (!await setFb(m.id, { p_read: true })) return; flash(t('feedback.marked_read', { count: ms.length }), 'ok'); } }],
    phone: m => h('div', {}, h('div', { class: 'hint small', text: m.body.length > 90 ? m.body.slice(0, 88) + '…' : m.body }), h('div', { class: 'hint small', text: day(m.created_at) }), statusOf(m)),
    panel,
    empty: q => t(q.q || Object.keys(q.filters).length ? 'table.none_match' : 'feedback.empty') });
  page(h('section', { class: 'card pinned wide' },
    h('h1', { i18n: 'feedback.inbox' }), h('p', { class: 'hint', i18n: 'feedback.inbox_intro' }), datalist, table, tidyBox));
}

// How a person's plan stands (new-look 81), from their newest row in admin_plans() or null. One whose end has passed reads
// as none set by hand.
function planNow(line) {
  const live = !!(line && line.plan && (!line.until || new Date(line.until) > new Date()));
  return { plan: live ? line.plan : '', how: live ? line.how : null, until: (live && line.until) || null, biz: (line && line.extra_businesses) || 0, team: (line && line.extra_team_places) || 0 };
}
// The box on their Member roles row: the plan, if one is set, and Change at the right edge. change() opens the pop-up.
function planBox(p, now, change) {
  const more = [now.plan ? planUntil(now) : null,
    [now.biz ? t('plan.extra_businesses_n', { count: now.biz }) : null, now.team ? t('plan.extra_team_n', { count: now.team }) : null].filter(Boolean).join(', ')].filter(Boolean);
  return [h('div', { class: 'planrow' },
    h('p', {}, h('span', { class: 'hint', i18n: 'plan.label' }), now.plan ? [' ', h('strong', { text: planLine(now) })] : null),
    h('button', { type: 'button', class: 'btn small ghost', i18n: 'settings.change', 'aria-label': t('plan.change_title', { name: p.name || p.handle }), onclick: change })),
  ...more.map(text => h('p', { class: 'hint', text }))];
}
// Change a person's plan and extras. Answers true once something was saved.
function planDialog(p, now, plans) {
  const name = (p.name || p.handle).split(' ')[0];   // admin_member_roles gives the whole name only
  const radio = (value, text) => h('label', { class: 'radiorow' }, h('input', { type: 'radio', name: 'plan', value, checked: value === now.plan }), h('span', { text }));
  const pick = h('div', { class: 'radios', role: 'radiogroup', 'aria-label': t('plan.label') },
    plans.map(k => radio(k, planName(k) || k)));
  const picked = () => (pick.querySelector('input:checked') || { value: '' }).value;   // nothing picked: no plan set by hand
  // Every plan given by hand is at no cost until charging starts, so there is no box to tick yet
  const sees = h('p', { class: 'hint plansees' });
  const day = now.until ? isoDay(now.until) : '';
  const ends = h('input', { type: 'date', min: isoDay(new Date()), value: day }), noEnd = h('span', { class: 'noend', i18n: 'plan.no_end' });
  const until = field('plan.until', h('span', { class: 'enddate' }, ends, noEnd));
  const count = v => h('input', { type: 'number', min: 0, max: 100, step: 1, required: true, value: v });
  const biz = count(now.biz), team = count(now.team);
  // the plan lasts through the day picked; an end nobody touched goes back as it came
  const end = () => !picked() || !ends.value ? null : ends.value === day ? now.until : new Date(ends.value + 'T23:59:59').toISOString();
  const planChanged = () => picked() !== now.plan || end() !== now.until, extrasChanged = () => +biz.value !== now.biz || +team.value !== now.team;
  let okBtn = null, watch = null, saved = false, taking = false;
  const fit = () => {
    sees.hidden = until.hidden = ends.disabled = !picked();   // no plan: nothing to see, and no end
    sees.textContent = picked() ? t('plan.sees', { name, plan: planLine({ plan: picked(), how: 'comp' }) }) : '';
    noEnd.hidden = !!ends.value; ends.classList.toggle('empty', !ends.value);
    if (okBtn) okBtn.disabled = !planChanged() && !extrasChanged() && ends.checkValidity();
  };
  const form = h('div', { oninput: fit, onchange: fit }, pick, sees, until,
    h('div', { class: 'planextra' }, field('plan.extra_businesses', biz), field('plan.extra_team', team)), h('p', { class: 'hint', i18n: 'plan.extra_hint' }));
  const opener = document.activeElement;
  return appDialog({ title: t('plan.change_title', { name }), cls: 'plandlg', ok: t('plan.change_it'), body: form,
    returnTo: () => document.getElementById('lock-code') || opener,
    opened: o => {
      okBtn = o.ok; fit();
      const dlg = okBtn.closest('dialog');
      // as drawn: Cancel, then Change it, at the app's ordinary button size
      const btns = okBtn.parentNode;
      const logged = h('p', { class: 'hint', i18n: 'plan.logged' });
      btns.append(okBtn); btns.after(logged);
      btns.querySelectorAll('.btn').forEach(x => x.classList.remove('small'));
      // last, under its own line, only for someone who has one: one press, no second question
      if (now.plan) {
        // sent as the form's own save, so Cancel, Escape and Change it wait for it like any other
        const away = h('button', { type: 'button', class: 'btn ghost', i18n: 'plan.take_away',
          onclick: () => { if (o.busy()) return; taking = true; okBtn.closest('form').requestSubmit(); } });
        logged.after(h('div', { class: 'planaway' }, away));
      }
      (pick.querySelector('input:checked') || pick.querySelector('input')).focus();
      // Idle for 30 minutes: the lock takes the screen's place and the save never answers (askFirst), so the pop-up goes with it
      watch = new MutationObserver(() => { if (dlg.isConnected && !opener.isConnected) dlg.close(); if (!dlg.isConnected) watch.disconnect(); });
      watch.observe(document.body, { childList: true, subtree: true });
    },
    submit: async () => {
      if (taking) {   // Take this plan away: the plan alone, whatever else the form holds
        taking = false;
        const { error } = await sb.rpc('admin_plan_set', { p_profile: p.id, p_plan: null, p_until: null });
        if (error) { console.error(error); return 'common.error'; }
        Object.assign(now, { plan: '', until: null }); saved = true;
        return true;
      }
      const wrong = [ends, biz, team].find(x => !x.checkValidity());   // a disabled box is always fine
      if (wrong) { wrong.reportValidity(); return false; }
      if (planChanged()) {
        const to = { plan: picked(), until: end() };
        const { error } = await sb.rpc('admin_plan_set', { p_profile: p.id, p_plan: to.plan || null, p_until: to.until });
        if (error) { console.error(error); return 'common.error'; }
        Object.assign(now, to); saved = true;   // sent once, even if the extras below have to be tried again
      }
      if (extrasChanged()) {
        const { error } = await sb.rpc('admin_plan_extra_set', { p_profile: p.id, p_businesses: +biz.value, p_team_places: +team.value });
        if (error) { console.error(error); return 'common.error'; }
        saved = true;
      }
      return true;
    } }).then(() => saved);
}

// Admin → Member roles (internal, Tim only). Moved from boards.js (ticket 10).
export async function adminRolesView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  const q = h('input', { type: 'search', maxlength: 80, placeholder: t('roles.search_ph'), 'aria-label': t('roles.search') });
  const list = h('ul', { class: 'plain roleslist' });
  let seq = 0;
  const load = async () => {
    const my = ++seq;
    const { data, error } = await rpc('admin_member_roles', { q: q.value.trim() || null });
    if (my !== seq) return;
    if (error) return fail(error);
    const spots = new Map();   // where each person's plan goes, once it's read
    const spot = p => { const el = h('div', { class: 'planbox' }); if (!isFormer(p)) spots.set(p, el); return el; };
    list.replaceChildren(...(data || []).map(p => h('li', { class: 'contact withpic grow' }, avatar(p),
      h('div', {}, isFormer(p) ? h('strong', { text: t('net.former_member') }) : h('a', { href: '#/m/' + p.handle }, h('strong', { text: p.name || p.handle })),
        h('div', { class: 'hint', text: [p.roles, p.city].filter(Boolean).join(' · ') }),
        spot(p),
        h('div', { class: 'chips' }, ROLES.map(r => {
          const on = (p.member_roles || []).includes(r);
          return h('button', { type: 'button', class: 'chip' + (on ? ' on' : ''), 'aria-pressed': String(on), i18n: 'roles.' + r, onclick: async e => {
            e.target.disabled = true;
            const { error } = await sb.rpc('admin_set_role', { p_profile: p.id, p_role: r, p_on: !on });
            e.target.disabled = false;
            if (error) return fail(error);
            load(); } });
        }))))));
    if (!(data || []).length) list.append(h('li', { class: 'typed', i18n: 'roles.none' }));
    // The plans, after the names. If they can't be read the rows stand without them, and without Change: the pop-up has
    // to start from how things are.
    if (!spots.size) return;
    const { data: got, error: noPlans } = await rpc('admin_plans', { p_profiles: [...spots.keys()].map(p => p.id) });
    if (my !== seq) return;
    if (noPlans) return fail(noPlans);
    const lines = new Map(got.people.map(x => [x.profile_id, x]));
    for (const [p, el] of spots) {
      if (got.none.includes(p.id)) continue;   // the office account, or someone who has left
      const now = planNow(lines.get(p.id));
      el.dataset.id = p.id;
      el.append(...planBox(p, now, async () => {
        if (!await planDialog(p, { ...now }, got.plans)) return;
        flash(t('common.saved'), 'ok');
        await load();
        const again = list.querySelector('.planbox[data-id="' + p.id + '"] button'); if (again) again.focus();
      }));
    }
  };
  let timer = null;
  q.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(load, 300); });
  page(back('#/admin', 'nav.admin'), h('section', { class: 'card pinned' }, h('h1', { i18n: 'roles.heading' }),
    h('p', { class: 'hint', i18n: 'roles.intro' }),
    h('dl', { class: 'rolekey' }, ROLES.map(r => [h('dt', { i18n: 'roles.' + r }), h('dd', { class: 'hint', i18n: 'roles.' + r + '_about' })])),
    q, h('p', { class: 'hint', i18n: 'plan.about' }), list));
  load();
}
