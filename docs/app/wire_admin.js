// News wire, batch W1: Admin → Holding pen, kept plain until the design chat's canvas is built (W2 adds the
// approve and reject actions). Lists the promo emails that came in, by tab: unknown senders, forwards, failed
// checks, plus problems (couldn't be processed) and ignored (robots, blocked senders). One email shows the cleaned
// promo as blocks, its check results as pills, who forwarded it, duplicates, and a one-minute link to the raw email.
// Everything is drawn from plain values with h(), so nothing a sender wrote is ever put on the page as HTML.
import './release.js?v=20261231191820';   // first: stops here if this file is from a newer release than the app that asked (see release.js)
import { h, backLink, icon, isFormer } from './lib.js?v=20261231191820';
import { t, formatDate, locale } from './i18n.js?v=20261231191820';
import { track } from './activity.js?v=20261231191820';
import { mediaUrl, avatar } from './media.js?v=20261231191820';
import { ROLES } from './boards.js?v=20261231191820';
import { dataTable, statusPill, kv } from './table.js?v=20261231191820';

// sb: the database calls behind the 30-minute idle check (askFirst in admin_lock.js): never import the client here.
let ctx = null, sb = null;   // { sb, here, fail, flash, isAdmin } from app.js. Each screen takes its navigation with ctx.here() and draws
                  // with its page, so a screen that loads after the member has moved on draws nothing (review-fixes 39)
export function initWireAdmin(c) { ctx = c; sb = c.sb; }

const TABS = ['unknown', 'forward', 'failed_check', 'drafts', 'problems', 'ignored'];
const cfg = window.FS_CONFIG || {};
const imgUrl = p => p && /^img\/[0-9a-f-]{36}\.webp$/.test(p) ? cfg.SUPABASE_URL + '/storage/v1/object/public/wire/' + p : null;
const when = d => formatDate(d);
const day = d => new Intl.DateTimeFormat(locale(), { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(d));
const safeHref = u => typeof u === 'string' && /^(https?:|mailto:)/i.test(u) ? u : null;

function pills(c) {
  if (!c) return null;
  const pill = (name, v) => h('span', { class: 'pill wirepill ' + (v === 'pass' ? 'good' : v === 'fail' ? 'bad' : ''), text: `${name} ${v}` });
  return h('div', { class: 'wirepills' },
    h('span', { class: 'pill wirepill ' + (c.result === 'pass' ? 'good' : c.result === 'fail' ? 'bad' : ''), text: t('wire.check_' + (c.result || 'unknown')) }),
    pill('DMARC', c.dmarc), pill('DKIM', c.dkim), pill('SPF', c.spf),
    c.via_forward ? h('span', { class: 'pill wirepill', i18n: 'wire.via_forward' }) : null);
}

function warningsOf(list) {
  const known = ['download_links', 'disco_check', 'tracked_links', 'too_many_images', 'truncated', 'no_content'];
  const w = (list || []).filter(x => known.includes(x));
  return w.length ? h('div', { class: 'wirepills' }, w.map(x => h('span', { class: 'pill wirepill warn', i18n: 'wire.warn_' + x }))) : null;
}

// The holding pen on the shared table part (7b PR 2): its tabs are the status chips, with counts; search, sort and
// paging happen in admin_wire_pen_page. A row's side panel shows the summary and checks; deciding (approve and
// remember, approve once, reject, reject and block) stays on the email's own page, which has the business match.
export async function wirePenView(tab) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  tab = TABS.includes(tab) ? tab : 'unknown';
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: counts, error: e1 } = await sb.rpc('admin_wire_counts');
  if (e1) return page(h('section', { class: 'card pinned' }, backLink('#/admin', t('nav.admin')), h('p', { class: 'typed', i18n: 'common.error' })));
  const senderOf = it => it.sender_name || it.from_name || it.sender_address || it.from_address || '?';
  const stateOf = it => it.status === 'failed' ? t('wire.tab_problems') : it.status === 'ignored' ? t('wire.tab_ignored')
    : it.promo ? t('wire.state_' + it.promo.state) : t('wire.waiting');
  const pillOf = it => statusPill(it.promo ? it.promo.state : it.status, stateOf(it), it.status === 'parsed' && it.pen_state === 'waiting' && !it.promo);
  const came = it => it.forwarded_by ? t('wire.forwarded_by', { name: it.forwarded_by.name || '?' }) : it.forward ? t('wire.via_forward') : t('wire.came_direct');
  const table = dataTable({
    id: 'admin_pen', user: ctx.user && ctx.user(), status: tab,
    statuses: TABS.map(k => ({ key: k, label: t('wire.tab_' + k) })),
    searchLabel: t('wire.pen_search'), sort: { key: 'received_at', dir: 'desc' },
    columns: [
      { key: 'sender', label: t('wire.col_sender'), sort: 'sender', always: true, cell: it => h('span', {}, h('strong', { text: senderOf(it) }), h('div', { class: 'hint small', text: it.sender_address || it.from_address || '' })) },
      { key: 'subject', label: t('wire.col_subject'), sort: 'subject', cell: it => h('span', { class: 'small', text: it.title || it.subject || t('wire.no_subject') }) },
      { key: 'business', label: t('wire.col_business'), hidden: true, cell: it => it.promo && it.promo.business ? it.promo.business.name : '—' },
      { key: 'checks', label: t('wire.col_checks'), cell: it => it.status === 'parsed' && it.checks ? h('span', { class: 'pill wirepill ' + (it.checks.result === 'pass' ? 'good' : it.checks.result === 'fail' ? 'bad' : ''), text: t('wire.check_' + (it.checks.result || 'unknown')) }) : '—' },
      { key: 'came', label: t('wire.col_came'), cell: it => h('span', { class: 'small', text: came(it) }) },
      { key: 'arrived', label: t('wire.col_arrived'), sort: 'received_at', dir: 'desc', cell: it => when(it.received_at) },
      { key: 'status', label: t('table.status'), cell: pillOf }],
    fetch: async q => { const { data, error } = await sb.rpc('admin_wire_pen_page', { p_tab: q.status, p_q: q.q || null, p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return Object.assign({ counts: counts || {} }, data); },
    rowName: it => it.title || it.subject || senderOf(it),
    actions: it => h('a', { class: 'btn small ghost', href: '#/admin/wire/item/' + it.id, onclick: e => e.stopPropagation(), i18n: it.status === 'parsed' && !it.promo ? 'wire.open_decide' : 'wire.open' }),
    phone: it => h('div', {}, h('div', { class: 'small', text: it.title || it.subject || t('wire.no_subject') }), h('div', { class: 'hint small', text: [came(it), when(it.received_at)].join(' · ') }), pillOf(it)),
    panel: it => h('div', { class: 'wirepanel' }, pillOf(it),
      h('h2', { text: it.title || it.subject || t('wire.no_subject') }),
      kv(t('wire.col_sender'), [senderOf(it), it.sender_address || it.from_address].filter(Boolean).join(' · ')),
      kv(t('wire.col_arrived'), when(it.received_at)), kv(t('wire.col_came'), came(it)),
      it.promo && it.promo.business ? kv(t('wire.col_business'), it.promo.business.name) : null,
      it.summary ? h('p', { class: 'wiresummary', text: it.summary }) : null,
      it.status === 'failed' ? h('p', { class: 'hint', text: t('wire.problem', { error: it.error || '?' }) }) : null,
      it.status === 'ignored' ? h('p', { class: 'hint', text: t('wire.ignored_because', { why: it.ignored_reason || '?' }) }) : null,
      it.status === 'parsed' ? pills(it.checks) : null,
      h('div', { class: 'wirepills' },
        it.images ? h('span', { class: 'pill wirepill', text: t('wire.pictures', { count: it.images }) }) : null,
        it.duplicates ? h('span', { class: 'pill wirepill warn', text: t('wire.duplicates', { count: it.duplicates }) }) : null,
        it.plus_tag ? h('span', { class: 'pill wirepill', text: '+' + it.plus_tag }) : null),
      warningsOf(it.warnings),
      h('p', { class: 'btns' }, h('a', { class: 'btn small', href: '#/admin/wire/item/' + it.id, i18n: it.status === 'parsed' && !it.promo ? 'wire.open_decide' : 'wire.open' }))),
    empty: q => t(q.q ? 'table.none_match' : 'wire.empty_' + q.status) });
  page(h('section', { class: 'card pinned wirepen wide' },
    h('h1', { i18n: 'wire.pen' }), h('p', { class: 'hint', i18n: 'wire.pen_intro' }),
    counts && counts.working ? h('p', { class: 'hint', text: t('wire.working', { count: counts.working }) }) : null,
    autoPublish(counts && counts.auto_publish),
    weeklySwitch(counts && counts.weekly),
    table));
}

// The auto-publish switch (off by default): while it's on, promos from remembered senders that pass the checks
// are published without waiting in Drafts.
function autoPublish(on) {
  const box = h('input', { type: 'checkbox', checked: !!on, onchange: async () => {
    if (box.checked && !confirm(t('wire.auto_confirm'))) { box.checked = false; return; }
    const { error } = await sb.rpc('admin_wire_set_auto_publish', { p_on: box.checked });
    if (error) { box.checked = !box.checked; return ctx.fail(error); }
    track('admin_wire_auto_publish');
  } });
  return h('label', { class: 'ch wireauto' }, box, h('span', { i18n: 'wire.auto_publish' }));
}

// The weekly issue switch (off by default; super admin only, the database refuses anyone else). On: this week's
// cover and its Saturday and Sunday reminders, starting next Monday. Off: no pick, no reminders, no cover in Everything.
function weeklySwitch(w) {
  w = w || {};
  const note = h('p', { class: 'hint' });
  const show = v => note.replaceChildren(
    h('span', { text: v.on && v.from ? t('wire.weekly_from', { day: day(v.from + 'T12:00:00') }) : t('wire.weekly_off') }),
    v.at ? h('span', { text: ' ' + t('wire.weekly_changed', { name: v.by || '?', when: when(v.at) }) }) : null);
  const box = h('input', { type: 'checkbox', id: 'wire-weekly', checked: !!w.on, onchange: async () => {
    if (box.checked && !confirm(t('wire.weekly_confirm'))) { box.checked = false; return; }
    const { data, error } = await sb.rpc('admin_wire_set_weekly', { p_on: box.checked });
    if (error) { box.checked = !box.checked; return ctx.fail(error); }
    show(data || {}); track('admin_wire_weekly');
  } });
  show(w);
  return h('div', { class: 'wireweekly' }, h('label', { class: 'ch' }, box, h('span', { i18n: 'wire.weekly' })), note);
}

// Approve, reject, and which business the sender belongs to.
function decidePanel(it, reload) {
  const s = it.sender || {};
  let chosen = s.business ? s.business.id : null;
  const list = h('div', { class: 'wirebizlist' });
  const showBiz = items => list.replaceChildren(
    (items || []).length ? items.map(b => h('label', { class: 'ch' },
      h('input', { type: 'radio', name: 'wirebiz', value: b.id, checked: b.id === chosen, onchange: () => { chosen = b.id; } }),
      h('span', { text: b.name + (b.matched ? ' · ' + t('wire.biz_matched') : '') }))) : h('p', { class: 'hint', i18n: 'wire.biz_none' }),
    h('label', { class: 'ch' }, h('input', { type: 'radio', name: 'wirebiz', value: '', checked: !chosen, onchange: () => { chosen = null; } }), h('span', { i18n: 'wire.biz_unclaimed' })));
  const q = h('input', { type: 'search', placeholder: t('wire.biz_search'), maxlength: 80 });
  let timer = null;
  const find = async () => {
    const { data } = await sb.rpc('admin_wire_business_suggest', { p_sender: s.id, p_q: q.value.trim() || null });
    const items = data || [];
    if (s.business && !items.some(b => b.id === s.business.id)) items.unshift(s.business);
    showBiz(items);
  };
  q.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(find, 300); });
  if (s.id) find();
  const act = async (action, ev) => {
    if (action === 'reject_block' && !confirm(t('wire.block_confirm', { address: s.address || '' }))) return;
    ev.target.disabled = true;
    const { error } = await sb.rpc('admin_wire_decide', { p_id: it.id, p_action: action, p_business: action.startsWith('approve') ? chosen : null });
    ev.target.disabled = false;
    if (error) return ctx.fail(error);
    track('admin_wire_' + action); reload();
  };
  const c = it.can || {};
  if (!c.reject) return null;
  return h('div', { class: 'wiredecide' },
    h('h2', { i18n: 'wire.decide' }),
    c.approve ? h('div', {}, h('p', { class: 'hint', i18n: 'wire.biz_heading' }), q, list) : null,
    it.pen === 'forward' && !c.approve ? h('p', { class: 'hint', text: t('wire.forward_waits', { address: s.address || '' }) }) : null,
    it.pen === 'failed_check' && c.approve ? h('p', { class: 'hint', i18n: 'wire.failed_once_only' }) : null,
    h('p', { class: 'btns' },
      c.remember ? h('button', { type: 'button', class: 'btn small', i18n: 'wire.approve_remember', onclick: e => act('approve_remember', e) }) : null,
      c.approve ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.approve_once', onclick: e => act('approve_once', e) }) : null,
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.reject', onclick: e => act('reject', e) }),
      h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.reject_block', onclick: e => act('reject_block', e) })),
    c.remember ? h('p', { class: 'hint', i18n: 'wire.remember_hint' }) : null);
}

// Why nobody gets a held wire yet, for App admin: who has to pick, and it isn't them (new-look 124 part 1). held is
// 'address' when we couldn't tell who the email was for; any other word reads as a list we couldn't find.
const heldLine = (held, business) => h('p', { class: 'wirediscnote wireheld', role: 'status',
  text: t('wire.held_' + (held === 'address' ? 'address' : 'list') + (business ? '' : '_unclaimed'), { business: business && business.name }) });

// A promo made from this email: publish a draft, or take one down (kept, never deleted). A held one has no Publish, taken
// down or not: who gets it is the business's to pick, and the database refuses.
function promoPanel(it, reload) {
  const p = it.promo;
  if (!p) return null;
  const publish = h('button', { type: 'button', class: 'btn small', i18n: 'wire.publish', onclick: async () => {
    const { error } = await sb.rpc('admin_wire_publish', { p_promo: p.id });
    if (error) return ctx.fail(error); track('admin_wire_publish'); reload(); } });
  const down = h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.take_down', onclick: async () => {
    const why = prompt(t('wire.take_down_why'));
    if (why === null) return;
    const { error } = await sb.rpc('admin_wire_take_down', { p_promo: p.id, p_reason: why.trim() || '-' });
    if (error) return ctx.fail(error); track('admin_wire_take_down'); reload(); } });
  return h('div', { class: 'wirepromo' },
    h('p', {}, h('span', { class: 'pill wirepill', i18n: 'wire.state_' + p.state }), ' ',
      h('span', { class: 'hint', i18n: p.audience === 'limited' ? 'wire.audience_limited' : 'wire.audience_open' })),
    p.state === 'draft' && p.held ? heldLine(p.held, (it.sender || {}).business) : null,
    p.taken_down_reason ? h('p', { class: 'hint', text: t('wire.taken_down_because', { why: p.taken_down_reason }) }) : null,
    h('p', { class: 'btns' }, !p.held && ['draft', 'taken_down'].includes(p.state) ? publish : null, ['published', 'unclaimed'].includes(p.state) ? down : null));
}

function runsOf(runs) {
  return (runs || []).map(r => {
    const kids = String(r.text || '').split('\n').flatMap((part, k) => k ? [h('br'), part] : [part]);
    let el = safeHref(r.href) ? h('a', { href: r.href, target: '_blank', rel: 'noopener noreferrer nofollow' }, ...kids) : h('span', {}, ...kids);
    if (r.b) el = h('strong', {}, el);
    if (r.i) el = h('em', {}, el);
    return el;
  });
}

function blockView(b, images) {
  const img = k => { const im = (images || []).find(x => x.position === k); return im && im.status === 'copied' ? imgUrl(im.path) : null; };
  const missing = k => { const im = (images || []).find(x => x.position === k); const st = im && im.status !== 'copied' ? im.status : 'missing'; return h('p', { class: 'hint wireimgmissing', text: t('wire.picture_' + st, { error: im && im.error || '' }) }); };
  switch (b.type) {
    case 'heading': return h(b.level === 1 ? 'h2' : 'h3', { class: 'wireh' }, runsOf(b.runs));
    case 'text': return h('p', { class: 'wiretext' + (b.list ? ' list' : '') }, runsOf(b.runs));
    case 'quote': return h('blockquote', { class: 'wirequote' }, runsOf(b.runs));
    case 'divider': return h('hr');
    case 'image': { const u = img(b.img); return u ? h('img', { class: 'wireimg', src: u, alt: b.alt || '', loading: 'lazy' }) : missing(b.img); }
    case 'button': return safeHref(b.href) ? h('p', {}, h('a', { class: 'btn small ghost', href: b.href, target: '_blank', rel: 'noopener noreferrer nofollow', text: b.label })) : null;
    case 'video': { const u = b.img !== undefined ? img(b.img) : null; return h('div', { class: 'wirevideo' }, u ? h('img', { class: 'wireimg', src: u, alt: '' }) : null,
      safeHref(b.url) ? h('a', { href: b.url, target: '_blank', rel: 'noopener noreferrer nofollow', text: t('wire.video', { provider: b.provider }) }) : null); }
    case 'track': return h('div', { class: 'wiretrack' }, h('strong', { text: b.label || t('wire.track') }),
      h('div', { class: 'wireslots' },
        h('div', {}, h('span', { class: 'hint', i18n: 'wire.slot_stream' }), safeHref(b.stream) ? h('a', { href: b.stream, target: '_blank', rel: 'noopener noreferrer nofollow', text: b.stream }) : h('span', { class: 'hint', i18n: 'wire.slot_empty' })),
        h('div', {}, h('span', { class: 'hint', i18n: 'wire.slot_download' }), safeHref(b.download) ? h('a', { href: b.download, target: '_blank', rel: 'noopener noreferrer nofollow', text: b.download }) : h('span', { class: 'hint', i18n: 'wire.slot_empty' }))));
    default: return null;
  }
}

export async function wireItemView(id) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: it, error } = await sb.rpc('admin_wire_item', { p_id: id });
  const back = backLink('#/admin/wire/' + (it && it.promo && it.promo.state === 'draft' ? 'drafts' : it && it.pen && it.status === 'parsed' ? it.pen : it && it.status === 'failed' ? 'problems' : it && it.status === 'ignored' ? 'ignored' : 'unknown'), t('wire.pen'));
  const reload = () => nav.run(() => wireItemView(id));
  if (error || !it) return page(h('section', { class: 'card pinned' }, back, h('p', { class: 'typed', i18n: error ? 'common.error' : 'wire.not_found' })));
  const p = it.parsed || {};
  const kv = (k, v) => v ? h('div', { class: 'kv' }, h('span', { class: 'hint', i18n: k }), typeof v === 'string' ? h('span', { text: v }) : v) : null;
  const s = it.sender;
  const rawBtn = it.has_raw ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.raw', onclick: async (ev) => {
    ev.target.disabled = true;
    const { data, error } = await sb.functions.invoke('wire-admin', { body: { id: it.id } });
    ev.target.disabled = false;
    if (error || !data || !safeHref(data.url)) return ctx.fail(error || 'no link');
    track('admin_wire_raw'); location.href = data.url; } }) : h('p', { class: 'hint', i18n: 'wire.raw_gone' });
  page(h('section', { class: 'card pinned wireitem' }, back,
    h('h1', { text: p.title || it.subject || t('wire.no_subject') }),
    h('div', { class: 'wiremeta' },
      kv('wire.from', [it.from_name, it.from_address].filter(Boolean).join(' · ')),
      it.forward ? kv('wire.original_sender', [it.forward.from_name, it.forward.from_address].filter(Boolean).join(' · ')) : null,
      it.forwarded_by ? kv('wire.forwarded', h('a', { href: '#/person/' + it.forwarded_by.id, text: it.forwarded_by.name || '?' })) : null,
      it.forward && it.forward.note ? kv('wire.their_note', it.forward.note) : null,
      kv('wire.received', when(it.received_at)),
      kv('wire.to', (it.to || []).join(', ')),
      s && s.business ? kv('wire.sender_business', h('a', { href: '#/b/' + s.business.handle, text: s.business.name })) : null,
      s ? kv('wire.sender', t('wire.sender_line', { status: t('wire.sender_' + s.status), count: s.sends, since: day(s.first_seen_at) })) : null,
      s && s.brought_in_by ? kv('wire.brought_in', h('a', { href: '#/person/' + s.brought_in_by.id, text: s.brought_in_by.name || '?' })) : null,
      it.status === 'failed' ? kv('wire.problem_label', it.error) : null,
      it.status === 'ignored' ? kv('wire.ignored_label', it.ignored_reason) : null),
    it.status === 'parsed' ? pills(it.checks) : null,
    warningsOf(p.warnings),
    promoPanel(it, reload),
    decidePanel(it, reload),
    (it.duplicates || []).length ? h('div', { class: 'wiredups' }, h('p', { class: 'hint', i18n: 'wire.dups_heading' }),
      h('ul', { class: 'plain' }, it.duplicates.map(d => h('li', {}, h('a', { href: '#/admin/wire/item/' + d.id, text: `${d.subject || '?'} · ${d.from_address || ''} · ${when(d.received_at)}` }))))) : null,
    h('p', { class: 'hint wirenote', i18n: 'wire.read_note' }),
    h('div', { class: 'wirepreview' }, (p.blocks || []).length ? p.blocks.map(b => blockView(b, it.images)) : h('p', { class: 'typed', i18n: 'wire.no_blocks' })),
    p.look && (p.look.colors || []).length ? h('div', { class: 'wirelook' }, h('span', { class: 'hint', i18n: 'wire.look' }),
      [...(p.look.colors || []), p.look.button_bg].filter(c => /^#[0-9a-f]{6}$/.test(c || '')).map(c => h('span', { class: 'wireswatch', style: 'background:' + c, title: c })),
      h('span', { class: 'hint', text: [p.look.font, p.look.button_shape ? t('wire.shape_' + p.look.button_shape) : null].filter(Boolean).join(' · ') })) : null,
    h('p', { class: 'btns' }, rawBtn)));
}

// W5a: Admin → Claims. Claims that need Tim (a domain that doesn't match the business's links, a free mail address,
// vouching alone, or "ask Familiar Strangers"), with what's known about each, to approve or turn down.
const CLAIM_TABS = ['needs_admin', 'waiting', 'approved', 'turned_down', 'withdrawn', 'all'];
export async function wireClaimsView(tab) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  tab = CLAIM_TABS.includes(tab) ? tab : 'needs_admin';
  const open = c => ['waiting', 'needs_admin'].includes(c.status);
  const pillOf = c => h('div', {}, statusPill(c.status, t('aclaims.st_' + c.status), open(c)),
    !open(c) && c.decided_at ? h('div', { class: 'hint small', text: [c.decided_by ? t('table.by', { name: c.decided_by }) : null, day(c.decided_at)].filter(Boolean).join(' · ') }) : null);
  const proof = c => h('div', { class: 'wirepills' },
    h('span', { class: 'pill wirepill ' + (c.inbox_proven_by ? 'good' : 'warn'), text: c.inbox_proven_by ? t('aclaims.proven_' + c.inbox_proven_by) : t('aclaims.not_proven') }),
    h('span', { class: 'pill wirepill ' + (c.domain_matches ? 'good' : 'warn'), i18n: c.domain_matches ? 'aclaims.domain_match' : 'aclaims.domain_no_match' }),
    (c.sender || {}).free_mail ? h('span', { class: 'pill wirepill warn', i18n: 'aclaims.free_mail' }) : null);
  // Approving or turning down a claim can't be undone here, so it's one at a time, from the side panel.
  const panel = (c, tctx) => {
    const s = c.sender || {}, b = c.business || {}, who = c.claimant || {};
    const note = h('input', { type: 'text', maxlength: 1000, placeholder: t('aclaims.note_ph'), 'aria-label': t('aclaims.note_ph') });
    const decide = yes => async ev => {
      if (!yes && !confirm(t('aclaims.turn_down_confirm'))) return;
      ev.target.disabled = true;
      const { error } = await sb.rpc('admin_wire_claim_decide', { p_claim: c.id, p_yes: yes, p_note: note.value.trim() || null });
      ev.target.disabled = false;
      if (error) return ctx.fail(error);
      track('admin_wire_claim', yes ? 'yes' : 'no'); tctx.reload();
    };
    const links = Array.isArray(b.links) ? b.links.map(l => l && safeHref(l.url)).filter(Boolean) : [];
    return h('div', { class: 'claimpanel' }, pillOf(c),
      h('h2', { text: b.name || '?' }), h('div', { class: 'hint', text: t('aclaims.biz_since', { date: day(b.created_at) }) }),
      kv(t('aclaims.col_address'), h('code', { text: s.address || '' })),
      kv(t('aclaims.by'), isFormer(who) ? t('net.former_member') : who.handle ? h('a', { href: '#/m/' + who.handle, text: who.name || '?' }) : (who.name || '?')),
      kv(t('aclaims.col_how'), t('aclaims.method_' + c.method)),
      kv(t('aclaims.col_proof'), h('div', {}, proof(c),
        h('span', { class: 'pill wirepill ' + (c.consent === 'yes' ? 'good' : c.consent === 'no' ? 'bad' : ''), text: c.consent ? t('aclaims.consent_' + c.consent, { name: c.consent_by || '' }) : t('aclaims.consent_none') }))),
      links.length ? kv(t('aclaims.links'), h('span', {}, links.map((u, i) => [i ? ' · ' : '', h('a', { href: u, target: '_blank', rel: 'noopener noreferrer nofollow', text: u.replace(/^https?:\/\//, '') })]))) : null,
      kv(t('wire.col_arrived'), when(c.created_at)),
      h('p', { class: 'hint', text: t(c.promos === 1 ? 'aclaims.promos_one' : 'aclaims.promos', { count: c.promos || 0 }) }),
      c.note ? h('blockquote', { class: 'excerpt pre', text: c.note }) : null,
      c.decided_note ? h('p', { class: 'hint', text: t('aclaims.decided_note', { note: c.decided_note }) }) : null,
      open(c) ? h('div', { class: 'btns' }, note,
        h('button', { type: 'button', class: 'btn small', i18n: 'aclaims.approve', onclick: decide(true) }),
        h('button', { type: 'button', class: 'btn small danger', i18n: 'aclaims.turn_down', onclick: decide(false) })) : null,
      open(c) && !(c.inbox_proven_by && c.domain_matches) && ctx.adminKind && ctx.adminKind() && ctx.adminKind() !== 'super'
        ? h('p', { class: 'hint', i18n: 'aclaims.super_only' }) : null);
  };
  const table = dataTable({
    id: 'admin_claims', user: ctx.user && ctx.user(), status: tab,
    statuses: CLAIM_TABS.map(k => ({ key: k, label: t('aclaims.tab_' + k) })),
    searchLabel: t('aclaims.search'), sort: { key: 'created_at', dir: 'desc' },
    columns: [
      { key: 'business', label: t('aclaims.col_business'), sort: 'business', always: true, cell: c => h('strong', { text: (c.business || {}).name || '?' }) },
      { key: 'address', label: t('aclaims.col_address'), cell: c => h('code', { class: 'small', text: (c.sender || {}).address || '' }) },
      { key: 'by', label: t('aclaims.by'), cell: c => isFormer(c.claimant) ? t('net.former_member') : (c.claimant || {}).name || '?' },
      { key: 'proof', label: t('aclaims.col_proof'), cell: proof },
      { key: 'arrived', label: t('wire.col_arrived'), sort: 'created_at', dir: 'desc', cell: c => day(c.created_at) },
      { key: 'status', label: t('table.status'), sort: 'status', cell: pillOf }],
    fetch: async q => { const { data, error } = await sb.rpc('admin_wire_claims_page', { p_status: q.status, p_q: q.q || null, p_sort: q.sort, p_dir: q.dir, p_limit: q.limit, p_offset: q.offset });
      if (error) throw error; return data; },
    rowName: c => (c.business || {}).name || '?',
    actions: (c, tctx) => open(c) ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'aclaims.review', onclick: e => { e.stopPropagation(); tctx.open(); } }) : null,
    phone: c => h('div', {}, h('code', { class: 'small', text: (c.sender || {}).address || '' }), h('div', { class: 'hint small', text: [isFormer(c.claimant) ? t('net.former_member') : (c.claimant || {}).name, day(c.created_at)].filter(Boolean).join(' · ') }), h('div', {}, proof(c), ' ', pillOf(c))),
    panel,
    empty: q => t(q.q ? 'table.none_match' : 'aclaims.empty_' + (['needs_admin', 'waiting'].includes(q.status) ? q.status : 'all')) });
  page(h('section', { class: 'card pinned wirepen wide' },
    h('h1', { i18n: 'aclaims.heading' }), h('p', { class: 'hint', i18n: 'aclaims.intro' }), table));
}

// ---------- W5c: Admin → This week's cover (artboard 20) ----------
// The promo shown big at the top of Everything from Monday (Auckland). Reminders come Saturday 10 am and Sunday 6 pm;
// if nothing is picked by Sunday 11:59 pm, the one most people were into goes up (the database does that).
const COVER_SORTS = ['into_it', 'newest', 'newcomers'];
const longDay = d => new Intl.DateTimeFormat(locale(), { weekday: 'long', day: 'numeric', month: 'long' }).format(new Date(d + 'T12:00:00'));
const thumbOf = p => { const c = p && p.cover; return c ? (c.path ? imgUrl(c.path) : mediaUrl(c.media)) : null; };
const senderOf = p => (p.business && p.business.name) || p.sender_name || '?';

export async function wireCoverView(sort) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  sort = COVER_SORTS.includes(sort) ? sort : 'into_it';
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: d, error } = await sb.rpc('admin_wire_cover', { p_sort: sort, p_q: null });
  const back = backLink('#/admin', t('nav.admin'));
  if (error || !d) return page(h('section', { class: 'card pinned' }, back, h('p', { class: 'typed', i18n: 'common.error' }),
    h('p', {}, h('button', { type: 'button', class: 'btn small ghost', i18n: 'common.try_again', onclick: () => nav.run(() => wireCoverView(sort)) }))));
  if (d.weekly && !d.weekly.on) return page(h('section', { class: 'card pinned wirecoverpage' }, back,
    h('h1', { i18n: 'cover.heading' }), h('p', { class: 'typed', i18n: 'cover.off' }), h('p', { class: 'hint', i18n: 'cover.off_hint' }),
    h('p', {}, h('a', { class: 'btn small ghost', href: '#/admin/wire', i18n: 'cover.off_link' }))));
  let picked = d.next && d.next.promo ? d.next.promo.id : d.auto_id || null;
  const autoId = d.next ? null : d.auto_id;
  const radios = [];
  const item = p => {
    const r = h('input', { type: 'radio', name: 'cover', value: p.id, checked: p.id === picked, onchange: () => { picked = p.id; msg.textContent = ''; } });
    radios.push(r);
    const img = thumbOf(p);
    return h('li', {}, h('label', { class: 'coverpick' }, r,
      img ? h('img', { class: 'coverthumb', src: img, alt: '', loading: 'lazy' }) : h('span', { class: 'coverthumb blank', 'aria-hidden': 'true', text: senderOf(p).slice(0, 2).toUpperCase() }),
      h('span', { class: 'grow' }, h('strong', { text: p.title || t('wire.untitled') }),
        h('span', { class: 'hint', text: ' ' + [senderOf(p), p.newcomer ? t('cover.new') : null, p.unclaimed ? t('cover.unclaimed') : null,
          t('cover.into_it', { count: p.into_it || 0 })].filter(Boolean).join(' · ') })),
      p.id === autoId ? h('span', { class: 'pill', i18n: 'cover.auto' }) : null));
  };
  const cands = d.candidates || [];
  const list = h('ul', { class: 'plain coverlist' }, cands.map(item));
  // Find another promo: open, live promos from the last 90 days, by title
  const found = h('ul', { class: 'plain coverlist' });
  const q = h('input', { type: 'search', maxlength: 80, placeholder: t('cover.find_ph'), 'aria-label': t('cover.find') });
  const find = async e => {
    e.preventDefault();
    if (!q.value.trim()) return;
    const { data: r, error: fe } = await sb.rpc('admin_wire_cover', { p_sort: sort, p_q: q.value.trim() });
    if (fe) return ctx.fail(fe);
    const res = (r && r.results) || [];
    found.replaceChildren(...(res.length ? res.map(item) : [h('li', { class: 'hint', i18n: 'cover.find_none' })]));
  };
  const line = h('input', { type: 'text', id: 'coverline', maxlength: 200, value: (d.next && d.next.line) || '' });
  const msg = h('p', { class: 'typed', role: 'status' });
  const save = h('button', { type: 'submit', class: 'btn', i18n: 'cover.set' });
  const form = h('form', { class: 'coverform', onsubmit: async e => {
    e.preventDefault(); msg.textContent = '';
    if (!picked) { msg.textContent = t('cover.pick_one'); return; }
    save.disabled = true;
    const { error: se } = await sb.rpc('admin_wire_cover_set', { p_week: d.week, p_promo: picked, p_line: line.value.trim() || null });
    save.disabled = false;
    if (se) return ctx.fail(se);
    track('admin_wire_cover_set'); ctx.flash(t('cover.saved')); nav.run(() => wireCoverView(sort));
  } },
    h('h2', { i18n: 'cover.from_week' }),
    h('div', { class: 'chips' }, COVER_SORTS.map(k => h('a', { class: 'chip' + (k === sort ? ' on' : ''), href: '#/admin/wire/cover/' + k, 'aria-current': k === sort ? 'true' : null, i18n: 'cover.sort_' + k }))),
    cands.length ? list : h('p', { class: 'typed', i18n: sort === 'newcomers' ? 'cover.none_new' : 'cover.none' }),
    h('details', { class: 'coverfind' }, h('summary', { i18n: 'cover.find' }),
      h('div', { class: 'row' }, q, h('button', { type: 'button', class: 'btn small ghost', i18n: 'cover.find_go', onclick: find })), found),
    h('label', { for: 'coverline', i18n: 'cover.line' }), line, h('p', { class: 'hint', i18n: 'cover.line_hint' }),
    msg, h('p', { class: 'btns' }, save, h('a', { href: '#/admin/wire/covers', i18n: 'cover.past' })));
  q.addEventListener('keydown', e => { if (e.key === 'Enter') find(e); });
  const showing = c => c && c.promo ? h('div', { class: 'covernow' },
    h('p', {}, h('strong', { text: c.promo.title || t('wire.untitled') }), h('span', { class: 'hint', text: ' · ' + senderOf(c.promo) })),
    c.line ? h('p', { class: 'hint', text: '“' + c.line + '”' }) : null,
    h('p', { class: 'hint', text: c.automatic ? t('cover.automatic') : t('cover.picked_by', { name: c.picked_by || '?' }) })) : h('p', { class: 'hint', i18n: 'cover.now_none' });
  page(h('section', { class: 'card pinned wirecoverpage' }, back,
    h('h1', { i18n: 'cover.heading' }),
    h('p', { text: t('cover.intro', { day: longDay(d.week) }) }),
    d.next ? h('p', { class: 'status' }, icon('check', 16), h('span', { text: t(d.next.automatic ? 'cover.next_auto' : 'cover.next_set', { title: (d.next.promo && d.next.promo.title) || t('wire.untitled') }) }))
      : [h('p', {}, h('strong', { i18n: 'cover.deadline' })), h('p', { class: 'hint', i18n: 'cover.deadline_hint' })],
    h('p', { class: 'hint', i18n: 'cover.reminders' }),
    form,
    h('h2', { i18n: 'cover.now' }), showing(d.current)));
}

// Past covers, newest first
export async function wireCoversPastView() {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const back = backLink('#/admin/wire/cover', t('cover.heading'));
  const list = h('ul', { class: 'plain wirelist' });
  const more = h('p', { hidden: true });
  let last = null;
  const load = async () => {
    const { data, error } = await sb.rpc('admin_wire_covers_past', { p_before: last });
    if (error) return ctx.fail(error);
    const rows = data || [];
    list.append(...rows.map(c => h('li', { class: 'wirerow' },
      h('p', { class: 'hint', text: t('cover.week_of', { day: longDay(c.week) }) }),
      h('a', { href: '#/wire/p/' + c.promo.id + '/feed' }, h('strong', { text: c.promo.title || t('wire.untitled') })),
      h('span', { class: 'hint', text: ' · ' + senderOf(c.promo) + ' · ' + t('cover.into_it', { count: c.promo.into_it || 0 }) }),
      c.line ? h('p', { class: 'hint', text: '“' + c.line + '”' }) : null,
      h('p', { class: 'hint', text: c.automatic ? t('cover.automatic') : t('cover.picked_by', { name: c.picked_by || '?' }) }))));
    if (!rows.length && !last) list.append(h('li', { class: 'typed', i18n: 'cover.past_none' }));
    last = rows.length ? rows[rows.length - 1].week : last;
    more.hidden = rows.length < 20;
  };
  more.append(h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.older', onclick: load }));
  page(h('section', { class: 'card pinned' }, back, h('h1', { i18n: 'cover.past' }), list, more));
  load();
}

// ---------- W5c: Admin → Taste makers ----------
// Members ranked by promos that reach them and how many they react to, over 30 or 90 days. Tagging uses the same
// roles as Admin → Member roles. Roles stay internal.
const TM_FILTERS = ['untagged', 'taste_makers', 'all'];
export async function tasteMakersView(daysArg, filterArg) {
  const nav = ctx.here(), { page } = nav;
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  const days = daysArg === '30' ? 30 : 90;
  const filter = TM_FILTERS.includes(filterArg) ? filterArg : 'untagged';
  page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const back = backLink('#/admin', t('nav.admin'));
  const get = off => sb.rpc('admin_taste_makers', { p_days: days, p_filter: filter, p_sort: 'reach', p_dir: 'desc', p_limit: 50, p_offset: off });
  const { data: d, error } = await get(0);
  if (error || !d) return page(h('section', { class: 'card pinned' }, back, h('p', { class: 'typed', i18n: 'common.error' })));
  const rows = [...(d.rows || [])];
  const href = (dd, f) => '#/admin/wire/tastemakers/' + dd + '/' + f;
  const detail = h('div', { class: 'tmdetail' }, h('p', { class: 'hint', i18n: 'tm.pick' }));
  const show = p => {
    const tags = (p.top || []).length ? ' · ' + t('tm.top', { tags: p.top.join(', ') }) : '';
    const chips = h('div', { class: 'chips' });
    const draw = () => chips.replaceChildren(...ROLES.map(r => {
      const on = (p.member_roles || []).includes(r);
      return h('button', { type: 'button', class: 'chip' + (on ? ' on' : ''), 'aria-pressed': String(on), i18n: 'roles.' + r, onclick: async e => {
        e.target.disabled = true;
        const { error: re } = await sb.rpc('admin_set_role', { p_profile: p.id, p_role: r, p_on: !on });
        e.target.disabled = false;
        if (re) return ctx.fail(re);
        p.member_roles = on ? p.member_roles.filter(x => x !== r) : [...(p.member_roles || []), r];
        track('admin_tastemaker_role', r); draw();
      } });
    }));
    draw();
    detail.replaceChildren(
      h('div', { class: 'contact withpic grow' }, avatar(p),
        h('div', {}, isFormer(p) ? h('strong', { text: t('net.former_member') }) : h('a', { href: '#/m/' + p.handle }, h('strong', { text: p.name || p.handle })),
          h('div', { class: 'hint', text: (p.rate == null ? '' : t('tm.rate', { rate: p.rate })) + tags }))),
      h('p', { class: 'lbl', i18n: 'tm.roles' }), chips, h('p', { class: 'hint', i18n: 'tm.roles_hint' }));
    detail.scrollIntoView({ block: 'nearest' });
  };
  const tr = p => h('tr', {},
    h('td', {}, h('button', { type: 'button', class: 'link', onclick: () => show(p) }, h('strong', { text: isFormer(p) ? t('net.former_member') : p.name || p.handle })), p.line ? h('div', { class: 'hint', text: p.line }) : null),
    h('td', { text: String(p.reach) }), h('td', { text: String(p.reacted) }), h('td', { text: String(p.notes) }));
  const body = h('tbody', {}, rows.map(tr));
  const more = h('p', { hidden: rows.length >= (d.total || 0) }, h('button', { type: 'button', class: 'btn small ghost', i18n: 'tm.more', onclick: async e => {
    e.target.disabled = true;
    const { data: m, error: me } = await get(rows.length);
    e.target.disabled = false;
    if (me) return ctx.fail(me);
    const add = (m && m.rows) || [];
    rows.push(...add); body.append(...add.map(tr));
    more.hidden = !add.length || rows.length >= (m.total || 0);
  } }));
  const seg = h('div', { class: 'seg' }, [30, 90].map(n => h('a', { class: 'segbtn' + (n === days ? ' on' : ''), href: href(n, filter), text: t('tm.days', { count: n }) })));
  const chips = h('div', { class: 'chips' }, TM_FILTERS.map(f => h('a', { class: 'chip' + (f === filter ? ' on' : ''), href: href(days, f),
    text: f === 'all' ? t('tm.all') : t('tm.' + f, { count: f === 'untagged' ? d.untagged || 0 : d.taste_makers || 0 }) })));
  page(h('section', { class: 'card pinned tastemakers' }, back,
    h('h1', { i18n: 'tm.heading' }), h('p', { class: 'hint', i18n: 'tm.intro' }), seg, chips,
    rows.length ? h('div', { class: 'tablewrap' }, h('table', { class: 'tmtable' },
      h('thead', {}, h('tr', {}, ['tm.member', 'tm.reach', 'tm.reacted', 'tm.notes'].map(k => h('th', { scope: 'col', i18n: k })))), body))
      : h('p', { class: 'typed', i18n: 'tm.none' }),
    more, detail));
}
