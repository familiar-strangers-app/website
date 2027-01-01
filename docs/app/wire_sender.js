// News wire, batch W5a: for senders.
//  - Claiming (#/wire/claim/<sender>[/<token>]): a member says a sending address belongs to their business.
//    Three ways: the link in our approval email (proves the inbox at once), a confirm link we email to the sending
//    address, or asking the business's admins / Familiar Strangers. The database decides what's enough: a matching
//    domain plus the inbox goes straight through; anything else waits for Tim. Ticking the sender terms is required.
//    With the approval email's link, "This isn't us" takes the promos down and blocks the sender.
//  - Sender stats (#/b/<handle>/stats[/<promo>]): the business's team only. Numbers per promo, where it went, tracks,
//    links, who was into it and who wrote a note (names and profile line, never emails; Not for me is a count only).
//    Three CSV exports, built in the browser from wire_stats_export.
// Everything a sender or member wrote is drawn with h(), as text.
import { sb, h, icon, backLink, dropPendingCard, dropSearches } from './lib.js?v=20270102101145';
import { t, formatDate, locale } from './i18n.js?v=20270102101145';
import { track } from './activity.js?v=20270102101145';
import { avatar } from './media.js?v=20270102101145';

let ctx = null;   // { here, fail, flash, me } from app.js. Each screen takes its navigation with ctx.here() and draws
                  // with its page, so a screen that loads after the member has moved on draws nothing (review-fixes 39)
export function initWireSender(c) { ctx = c; }

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TOKEN = /^[0-9a-f]{64}$/;
const loading = page => page(h('p', { class: 'hint', i18n: 'common.loading' }));
const day = d => d ? new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(d)) : '';
const num = n => new Intl.NumberFormat(locale()).format(n || 0);

// Loads retry, so a dropped connection never looks like a missing sender
async function rpc(fn, args) {
  let r = await sb.rpc(fn, args);
  for (let k = 0; k < 2 && r.error && !/not signed in|admins only|team only|bad /.test(r.error.message || ''); k++) {
    await new Promise(x => setTimeout(x, 1200)); r = await sb.rpc(fn, args);
  }
  return r;
}

// ---------- claiming ----------
const CLAIM_ERRORS = ['terms', 'not available', 'already claimed', 'no business', 'you are an admin', 'link expired', 'slow down', 'already waiting'];
const claimError = e => { const m = (e && e.message) || ''; const k = CLAIM_ERRORS.find(x => m.includes(x)); return k ? t('claim.err_' + k.replace(/ /g, '_')) : t('common.error'); };

// The sender terms, short, as in App/News wire sender terms.md section 2
const termsBox = () => h('details', { class: 'claimterms' }, h('summary', { i18n: 'claim.terms_link' }),
  ['agree', 'what', 'downloads', 'limited', 'down', 'forwards'].map(k => [h('h3', { i18n: 'claim.terms_' + k + '_h' }), h('p', { i18n: 'claim.terms_' + k })]));

// Who's claiming: the link may open on a shared computer, signed in as someone else. "Not you?" signs out and goes to
// the signed-out claim page for the same link (or the sign-in page when there's no code), so the right person can carry on.
function whoLine(me, sender, tk) {
  if (!me) return null;
  const who = me.handle ? '@' + me.handle : [me.first_name, me.last_name].filter(Boolean).join(' ');
  return h('p', { class: 'hint claimwho' }, h('span', { text: t('claim.signed_in_as', { who }) }), ' ',
    h('button', { type: 'button', class: 'link', i18n: 'claim.not_you', onclick: async () => {
      try { const { error } = await sb.auth.signOut() || {}; if (!error) { dropPendingCard(); dropSearches(); } } catch (e) {}
      location.replace(tk ? 'claim.html?s=' + sender + '&k=' + tk : './');
    } }));
}

export async function wireClaimView(sender, token) {
  const nav = ctx.here(), { page } = nav;
  if (!UUID.test(sender || '')) { location.hash = '#/wire'; return; }
  const tk = TOKEN.test(token || '') ? token : null;
  loading(page);
  const me = ctx.me();
  const [{ data: d, error }, { data: mine }] = await Promise.all([
    rpc('wire_claim_page', { p_sender: sender, p_token: tk }),
    sb.from('business_members').select('business_id,role').eq('profile_id', me.id)]);
  const back = backLink('#/wire', t('nav.wire'));
  if (error) return page(h('section', { class: 'card pinned claim' }, back, h('p', { class: 'typed', i18n: 'wire.load_failed' }),
    h('p', {}, h('button', { class: 'btn', i18n: 'common.try_again', onclick: () => nav.run(() => wireClaimView(sender, token)) }))));
  if (!d) return page(h('section', { class: 'card pinned claim' }, back, h('h1', { i18n: 'claim.gone_heading' }), h('p', { i18n: 'claim.gone' })));
  const name = d.name || d.domain || '';
  const again = () => nav.run(() => wireClaimView(sender, token));

  // Already somebody's
  if (d.claimed) return page(h('section', { class: 'card pinned claim' }, back,
    h('h1', { text: t('claim.heading', { name }) }),
    h('p', { class: 'typed' }, ...tLink('claim.already', { business: d.business ? h('a', { href: '#/b/' + d.business.handle, text: d.business.name }) : '' })),
    myClaims(d.mine, again)));

  // Their businesses (admin or team), for the picker
  const ids = (mine || []).map(m => m.business_id);
  const { data: bizRows } = ids.length ? await sb.from('businesses').select('id,name,handle').in('id', ids).order('name') : { data: [] };
  const roleOf = id => ((mine || []).find(m => m.business_id === id) || {}).role;

  const open = (d.mine || []).filter(c => ['waiting', 'needs_admin'].includes(c.status));
  const promos = h('ul', { class: 'plain claimpromos' }, (d.promos || []).map(p => h('li', {},
    h('a', { href: '#/wire/p/' + p.id + '/link', text: p.title || t('wire.untitled') }),
    h('span', { class: 'hint', text: ' · ' + [day(p.published_at), t('claim.into_it', { count: p.into_it || 0 }), t(p.notes === 1 ? 'claim.notes_one' : 'claim.notes', { count: p.notes || 0 })].join(' · ') }))));

  // The form
  let bizId = bizRows && bizRows.length === 1 ? bizRows[0].id : null;
  const bizPick = (bizRows || []).length
    ? h('div', { class: 'claimbiz' }, bizRows.map(b => h('label', { class: 'ch' },
        h('input', { type: 'radio', name: 'claimbiz', value: b.id, checked: b.id === bizId, onchange: () => { bizId = b.id; drawWays(); drawTerms(); } }),
        h('span', { text: b.name + (roleOf(b.id) === 'admin' ? ' · ' + t('biz.admin') : '') }))))
    : h('p', { class: 'hint' }, h('span', { i18n: 'claim.no_business' }), ' ', h('a', { href: '#/contacts/businesses', i18n: 'claim.make_business' }));
  let way = tk && d.token_ok ? 'token' : 'email';
  const ways = h('div', { class: 'claimways' });
  const note = h('textarea', { id: 'claimnote', rows: 3, maxlength: 1000, placeholder: t('claim.note_ph') });
  const noteBox = h('div', { hidden: true }, h('label', { for: 'claimnote', i18n: 'claim.note' }), note);
  function drawWays() {
    const isAdm = bizId && roleOf(bizId) === 'admin';
    const opts = [
      d.token_ok ? ['token', 'claim.way_token', t('claim.way_token_hint', { address: d.address || '' })] : null,
      ['email', 'claim.way_email', t('claim.way_email_hint')],
      isAdm ? null : ['business', 'claim.way_business', t('claim.way_business_hint')],
      ['admin', 'claim.way_admin', t('claim.way_admin_hint')]].filter(Boolean);
    if (!opts.some(o => o[0] === way)) way = opts[0][0];
    ways.replaceChildren(...opts.map(([k, label, hint]) => h('label', { class: 'ch claimway' },
      h('input', { type: 'radio', name: 'claimway', value: k, checked: k === way, onchange: () => { way = k; noteBox.hidden = k !== 'admin' && k !== 'business'; } }),
      h('span', {}, h('strong', { i18n: label }), h('span', { class: 'hint', text: hint })))));
    noteBox.hidden = way !== 'admin' && way !== 'business';
  }
  drawWays();
  const terms = h('input', { type: 'checkbox', id: 'claimterms' });
  const termsText = h('span');
  const drawTerms = () => { const b = (bizRows || []).find(x => x.id === bizId); termsText.textContent = t('claim.terms_tick', { business: b ? b.name : t('claim.your_business') }); };
  drawTerms();
  const termsLine = h('label', { class: 'ch', for: 'claimterms' }, terms, termsText);
  const go = h('button', { class: 'btn', type: 'submit', text: t('claim.go', { name }) });
  const msg = h('p', { class: 'typed', role: 'status' });
  const form = h('form', { class: 'claimform', onsubmit: async e => {
    e.preventDefault(); msg.textContent = '';
    if (!bizId) { msg.textContent = t('claim.pick_business'); return; }
    if (!terms.checked) { msg.textContent = t('claim.err_terms'); terms.focus(); return; }
    go.disabled = true;
    const { data: r, error } = await sb.rpc('wire_claim_start', { p_sender: d.id, p_business: bizId, p_method: way, p_terms: true, p_note: note.value.trim() || null, p_token: way === 'token' ? tk : null });
    go.disabled = false;
    if (error) { msg.textContent = claimError(error); return; }
    track('wire_claim_start', way);
    if (r && r.status === 'approved') { const b = (bizRows || []).find(x => x.id === bizId); ctx.flash(t('claim.done_flash', { name })); location.hash = b ? '#/b/' + b.handle + '/stats' : '#/wire'; return; }
    again();
  } },
    h('h2', { i18n: 'claim.which_business' }), bizPick,
    h('h2', { i18n: 'claim.how' }), ways, noteBox,
    termsLine, termsBox(), msg,
    h('p', { class: 'btns' }, go));

  // "This isn't us": only with the approval email's link
  const notUs = d.token_ok ? h('div', { class: 'claimnotus' }, h('h2', { i18n: 'claim.not_us_h' }), h('p', { class: 'hint', i18n: 'claim.not_us_hint' }),
    h('button', { type: 'button', class: 'btn small ghost', i18n: 'claim.not_us', onclick: async ev => {
      if (!confirm(t('claim.not_us_confirm'))) return;
      ev.target.disabled = true;
      const { error } = await sb.rpc('wire_claim_not_us', { p_sender: d.id, p_token: tk });
      if (error) { ev.target.disabled = false; return ctx.flash(claimError(error), 'bad'); }
      track('wire_claim_not_us'); page(h('section', { class: 'card pinned claim' }, back, h('h1', { i18n: 'claim.not_us_done_h' }), h('p', { class: 'typed', i18n: 'claim.not_us_done' })));
    } })) : null;

  page(h('section', { class: 'card pinned claim' }, back,
    h('h1', { text: t('claim.heading', { name }) }),
    whoLine(me, sender, tk),
    h('p', { class: 'hint', text: [d.domain, d.token_ok && d.address ? d.address : null].filter(Boolean).join(' · ') }),
    h('p', { i18n: 'claim.intro' }),
    tk && !d.token_ok ? h('p', { class: 'typed', i18n: 'claim.link_expired' }) : null,
    d.free_mail ? h('p', { class: 'hint', i18n: 'claim.free_mail' }) : null,
    (d.promos || []).length ? [h('h2', { text: t((d.promos.length === 1 ? 'claim.promos_one' : 'claim.promos'), { count: d.promos.length }) }), promos] : null,
    myClaims(d.mine, again),
    open.length ? null : form,
    notUs));
}

// "Hello {name}" with element values, in any language
function tLink(key, vars) {
  const marks = {}, plain = {};
  Object.entries(vars).forEach(([k, v], i) => { if (v && typeof v === 'object') { marks['\u0000' + i + '\u0000'] = v; plain[k] = '\u0000' + i + '\u0000'; } else plain[k] = v; });
  return t(key, plain).split(/(\u0000\d+\u0000)/).filter(Boolean).map(x => marks[x] || x);
}

// The member's own claims on this sender, and where each one stands
function myClaims(list, again) {
  if (!(list || []).length) return null;
  const line = c => {
    const biz = c.business ? c.business.name : '';
    const k = c.status === 'approved' ? 'claim.st_approved' : c.status === 'turned_down' ? 'claim.st_turned_down' : c.status === 'withdrawn' ? 'claim.st_withdrawn'
      : c.status === 'needs_admin' ? 'claim.st_needs_admin'
      : c.method === 'email' && !c.inbox_proven ? 'claim.st_check_inbox'
      : !c.consent ? 'claim.st_waiting_admins' : 'claim.st_waiting';
    const open = ['waiting', 'needs_admin'].includes(c.status);
    return h('li', { class: 'claimmine' + (open ? ' open' : '') },
      h('p', {}, h('strong', { text: biz }), h('span', { class: 'hint', text: ' · ' + day(c.created_at) })),
      h('p', { class: k === 'claim.st_check_inbox' ? 'typed' : '', text: t(k, { business: biz }) }),
      c.method === 'email' && !c.inbox_proven && open ? h('p', { class: 'hint', i18n: c.email_sent ? 'claim.email_sent' : 'claim.email_sending' }) : null,
      open ? h('p', {}, h('button', { type: 'button', class: 'link', i18n: 'claim.withdraw', onclick: async () => {
        if (!confirm(t('claim.withdraw_confirm'))) return;
        const { error } = await sb.rpc('wire_claim_withdraw', { p_claim: c.id });
        if (error) return ctx.fail(error); track('wire_claim_withdraw'); again(); } })) : null);
  };
  return [h('h2', { i18n: 'claim.yours' }), h('ul', { class: 'plain claimlist' }, list.map(line))];
}

// ---------- sender stats ----------
const RANGES = ['30', '90', 'all'];
let range = '30';
const fromOf = r => r === 'all' ? null : new Date(Date.now() - Number(r) * 86400e3).toISOString();
const NUMS = ['reached', 'opened', 'played', 'clicked', 'into_it', 'not_for_me', 'notes'];

function rangeTabs(redraw) {
  return h('div', { class: 'seg', role: 'tablist' }, RANGES.map(r => h('button', { type: 'button', role: 'tab', 'aria-selected': String(r === range),
    class: 'segbtn' + (r === range ? ' on' : ''), i18n: 'sstats.range_' + r, onclick: () => { range = r; track('wire_stats_range', r); redraw(); } })));
}
const numGrid = (n, keys) => h('dl', { class: 'statgrid' }, keys.map(k => h('div', {}, h('dt', { i18n: 'sstats.n_' + k }), h('dd', { text: num(n[k]) }))));

// CSV: a header row and one row per object, quoted where needed, with a BOM so spreadsheets read accents right
function csvDownload(rows, cols, name) {
  const cell = v => { const s = v == null ? '' : Array.isArray(v) ? v.join('; ') : String(v); return /[",\n\r]/.test(s) || /^[=+\-@]/.test(s) ? '"' + (/^[=+\-@]/.test(s) ? "'" : '') + s.replace(/"/g, '""') + '"' : s; };
  const text = '﻿' + [cols.map(c => cell(t('sstats.csv_' + c))).join(','), ...rows.map(r => cols.map(c => cell(r[c])).join(','))].join('\r\n') + '\r\n';
  const a = h('a', { href: URL.createObjectURL(new Blob([text], { type: 'text/csv;charset=utf-8' })), download: name });
  document.body.append(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 4000);
}
const CSV_COLS = {
  summary: ['promo', 'sent', 'audience', 'state', 'reached', 'opened', 'played', 'downloaded', 'clicked', 'shared', 'into_it', 'not_for_me', 'notes'],
  audience: ['promo', 'sent', 'route', 'list', 'person', 'reached', 'opened', 'into_it'],
  reactions: ['promo', 'name', 'handle', 'roles', 'company', 'city', 'reaction', 'track', 'note', 'at'] };
function exportsBlock(b, promo) {
  const btn = kind => h('button', { type: 'button', class: 'btn small ghost withicon', onclick: async ev => {
    ev.currentTarget.disabled = true; const el = ev.currentTarget;
    const { data, error } = await rpc('wire_stats_export', { p_business: b.id, p_kind: kind, p_from: promo ? null : fromOf(range), p_to: null, p_promo: promo || null });
    el.disabled = false;
    if (error) return ctx.fail(error);
    const rows = (data || []).map(r => Object.assign({}, r, { sent: r.sent ? String(r.sent).slice(0, 10) : '', at: r.at ? String(r.at).slice(0, 16).replace('T', ' ') : '',
      route: r.route ? t('sstats.via_' + r.route) : '', reaction: r.reaction ? t('sstats.reaction_' + r.reaction) : '', audience: r.audience ? t('wire.audience_' + r.audience) : '' }));
    track('wire_stats_export', kind);
    csvDownload(rows, CSV_COLS[kind], `${b.handle}-${kind}-${new Date().toISOString().slice(0, 10)}.csv`);
  } }, icon('down', 14), h('span', { i18n: 'sstats.export_' + kind }));
  return h('div', { class: 'statexports' }, h('h2', { i18n: 'sstats.exports' }), h('p', { class: 'hint', i18n: promo ? 'sstats.exports_hint_one' : 'sstats.exports_hint' }),
    h('p', { class: 'btns' }, btn('summary'), btn('audience'), btn('reactions')));
}

export async function wireStatsView(b, canSee) {
  const nav = ctx.here(), { page } = nav;
  if (!canSee) { location.hash = '#/b/' + b.handle; return; }
  loading(page);
  let offset = 0, rows = [];
  const redraw = () => nav.run(() => wireStatsView(b, canSee));
  const { data: d, error } = await rpc('wire_sender_stats', { p_business: b.id, p_from: fromOf(range), p_to: null, p_sort: 'published_at', p_dir: 'desc', p_limit: 20, p_offset: 0, p_filters: {} });
  const back = backLink('#/b/' + b.handle + '/manage', b.name);
  if (error) return page(h('section', { class: 'card pinned sstats' }, back, h('p', { class: 'typed', i18n: 'common.error' })));
  rows = d.rows || [];
  const body = h('tbody');
  const row = r => h('tr', {},
    h('th', { scope: 'row' }, h('a', { href: '#/b/' + b.handle + '/stats/' + r.id, text: r.title || t('wire.untitled') }),
      h('div', { class: 'hint', text: [day(r.published_at), t('wire.audience_' + r.audience), r.state === 'taken_down' ? t('sstats.taken_down') : null].filter(Boolean).join(' · ') })),
    ...['reached', 'opened', 'played', 'clicked', 'into_it', 'notes'].map(k => h('td', { text: num(r[k]) })));
  body.append(...rows.map(row));
  const more = h('button', { type: 'button', class: 'btn small ghost', i18n: 'sstats.more', hidden: rows.length >= (d.total || 0), onclick: async () => {
    offset += 20; more.disabled = true;
    const { data: n, error } = await rpc('wire_sender_stats', { p_business: b.id, p_from: fromOf(range), p_to: null, p_sort: 'published_at', p_dir: 'desc', p_limit: 20, p_offset: offset, p_filters: {} });
    more.disabled = false; if (error) return ctx.fail(error);
    body.append(...(n.rows || []).map(row)); rows = rows.concat(n.rows || []); more.hidden = rows.length >= (n.total || 0);
  } });
  const tot = d.totals || {};
  page(h('section', { class: 'card pinned sstats' }, back,
    h('h1', { i18n: 'sstats.heading' }), h('p', { class: 'hint', i18n: 'sstats.intro' }),
    rangeTabs(redraw),
    h('p', { class: 'hint', text: [t(tot.promos === 1 ? 'sstats.promos_one' : 'sstats.promos', { count: tot.promos || 0 }), t('sstats.sent_followers', { count: d.followers || 0 })].join(' · ') }),
    numGrid(tot, NUMS),
    rows.length ? h('div', { class: 'tablewrap' }, h('table', { class: 'stattable' },
      h('thead', {}, h('tr', {}, h('th', { scope: 'col', i18n: 'sstats.col_promo' }), ...['reached', 'opened', 'played', 'clicked', 'into_it', 'notes'].map(k => h('th', { scope: 'col', i18n: 'sstats.n_' + k })))),
      body)) : h('p', { class: 'typed', i18n: range === 'all' ? 'sstats.none' : 'sstats.none_range' }),
    h('p', {}, more),
    h('p', { class: 'hint', i18n: 'sstats.played_note' }),
    rows.length ? exportsBlock(b) : null));
}

const viaLabel = (r, b) => r.via === 'business_follow' ? t('sstats.via_business_follow_n', { name: b.name })
  : r.via === 'list' ? t('sstats.via_list_n', { name: r.label || '?' })
  : r.via === 'person_follow' ? t('sstats.via_person_follow_n', { name: r.label || '?' }) : t('sstats.via_' + r.via);

export async function wirePromoStatsView(b, promo, canSee) {
  const nav = ctx.here(), { page } = nav;
  if (!canSee) { location.hash = '#/b/' + b.handle; return; }
  if (!UUID.test(promo || '')) { location.hash = '#/b/' + b.handle + '/stats'; return; }
  loading(page);
  const [{ data: s, error }, { data: into }, { data: notes }] = await Promise.all([
    rpc('wire_promo_stats', { p_promo: promo }),
    rpc('wire_promo_people', { p_promo: promo, p_kind: 'into_it', p_limit: 50, p_offset: 0 }),
    rpc('wire_promo_people', { p_promo: promo, p_kind: 'notes', p_limit: 50, p_offset: 0 })]);
  const back = backLink('#/b/' + b.handle + '/stats', t('sstats.heading'));
  if (error || !s || s.business_id !== b.id) return page(h('section', { class: 'card pinned sstats' }, back, h('p', { class: 'typed', i18n: error ? 'common.error' : 'sstats.not_found' })));
  const n = s.numbers || {};
  const person = p => h('div', { class: 'statperson' }, avatar(p), h('div', {},
    p.handle ? h('a', { href: '#/m/' + p.handle }, h('strong', { text: p.name })) : h('strong', { text: p.name }),
    h('div', { class: 'hint', text: [p.roles, p.company, p.city].filter(Boolean).join(' · ') })));
  const table = (cols, items, cellsOf) => h('div', { class: 'tablewrap' }, h('table', { class: 'stattable' },
    h('thead', {}, h('tr', {}, cols.map((c, i) => h('th', { scope: 'col', i18n: c })))), h('tbody', {}, items.map(x => h('tr', {}, cellsOf(x))))));
  const intoList = (into && into.items) || [], noteList = (notes && notes.items) || [];
  page(h('section', { class: 'card pinned sstats' }, back,
    h('h1', { text: s.title || t('wire.untitled') }),
    h('p', { class: 'hint', text: [day(s.published_at), t('wire.audience_' + s.audience), s.state === 'taken_down' ? t('sstats.taken_down') : null].filter(Boolean).join(' · ') }),
    h('p', {}, h('a', { class: 'iconlink', href: '#/wire/p/' + s.id + '/business' }, icon('wire', 16), h('span', { i18n: 'sstats.see_promo' }))),
    s.before_claim ? h('p', { class: 'hint', i18n: 'sstats.before_claim' }) : null,
    numGrid(n, ['reached', 'opened', 'played', 'downloaded', 'clicked', 'shared', 'into_it', 'not_for_me', 'notes']),
    h('p', { class: 'hint', text: t('sstats.sent_followers', { count: s.followers || 0 }) + ' · ' + t('sstats.reached_means') }),

    h('h2', { i18n: 'sstats.routes' }),
    (s.routes || []).length ? table(['sstats.col_route', 'sstats.n_reached', 'sstats.n_opened', 'sstats.n_played', 'sstats.n_clicked', 'sstats.n_into_it'], s.routes,
      r => [h('th', { scope: 'row', text: viaLabel(r, b) }), ...['reached', 'opened', 'played', 'clicked', 'into_it'].map(k => h('td', { text: num(r[k]) }))])
      : h('p', { class: 'hint', i18n: 'sstats.no_reach' }),

    (s.tracks || []).length ? [h('h2', { i18n: 'sstats.tracks' }),
      table(['sstats.col_track', 'sstats.n_played', 'sstats.n_downloaded', 'sstats.n_notes'], s.tracks,
        x => [h('th', { scope: 'row', text: x.label || t('wire.track_n', { n: x.n }) }), ...['played', 'downloaded', 'notes'].map(k => h('td', { text: num(x[k]) }))])] : null,

    (s.links || []).length ? [h('h2', { i18n: 'sstats.links' }),
      table(['sstats.col_link', 'sstats.n_clicked'], s.links, x => [h('th', { scope: 'row', class: 'statlink', text: x.url }), h('td', { text: num(x.clicked) })])] : null,

    h('h2', { text: t('sstats.into_people', { count: (into && into.total) || 0 }) }),
    intoList.length ? h('ul', { class: 'plain statpeople' }, intoList.map(p => h('li', {}, person(p),
      h('span', { class: 'hint', text: day(p.at) + (p.has_note ? ' · ' + t('sstats.wrote_note') : '') })))) : h('p', { class: 'hint', i18n: 'sstats.no_into' }),
    h('p', { class: 'hint', text: t('sstats.not_for_me_count', { count: n.not_for_me || 0 }) }),

    h('h2', { text: t('sstats.notes_people', { count: (notes && notes.total) || 0 }) }),
    noteList.length ? h('ul', { class: 'plain statnotes' }, noteList.map(p => h('li', {}, person(p),
      h('div', { class: 'wirepills' },
        p.track ? h('span', { class: 'pill wirepill', text: t('biz.inbox_about_track', { track: ((s.tracks || []).find(x => x.n === p.track) || {}).label || t('wire.track_n', { n: p.track }) }) }) : null,
        p.also_into_it ? h('span', { class: 'pill wirepill good', i18n: 'biz.inbox_also_into' }) : null,
        p.item ? h('span', { class: 'pill wirepill', i18n: p.item.handled ? 'sstats.note_done' : 'sstats.note_open' }) : null),
      h('blockquote', { class: 'excerpt pre', text: p.body }),
      h('span', { class: 'hint', text: day(p.at) })))) : h('p', { class: 'hint', i18n: 'sstats.no_notes' }),

    exportsBlock(b, s.id)));
}
