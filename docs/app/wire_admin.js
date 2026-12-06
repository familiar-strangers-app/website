// News wire, batch W1: Admin → Holding pen, kept plain until the design chat's canvas is built (W2 adds the
// approve and reject actions). Lists the promo emails that came in, by tab: unknown senders, forwards, failed
// checks, plus problems (couldn't be processed) and ignored (robots, blocked senders). One email shows the cleaned
// promo as blocks, its check results as pills, who forwarded it, duplicates, and a one-minute link to the raw email.
// Everything is drawn from plain values with h(), so nothing a sender wrote is ever put on the page as HTML.
import { sb, h, backLink } from './lib.js?v=20261206012436';
import { t, formatDate, locale } from './i18n.js?v=20261206012436';
import { track } from './activity.js?v=20261206012436';

let ctx = null;   // { page, fail, isAdmin } from app.js
export function initWireAdmin(c) { ctx = c; }

const TABS = ['unknown', 'forward', 'failed_check', 'problems', 'ignored'];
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

export async function wirePenView(tab, before) {
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  tab = TABS.includes(tab) ? tab : 'unknown';
  ctx.page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const [{ data: counts, error: e1 }, { data: items, error: e2 }] = await Promise.all([
    sb.rpc('admin_wire_counts'), sb.rpc('admin_wire_pen', { p_tab: tab, p_before: before || null })]);
  if (e1 || e2) return ctx.page(h('section', { class: 'card pinned' }, backLink('#/admin', t('nav.admin')), h('p', { class: 'typed', i18n: 'common.error' })));
  const tabs = h('div', { class: 'seg segwrap wiretabs' }, TABS.map(k => h('a', { class: 'segbtn' + (k === tab ? ' on' : ''), href: '#/admin/wire/' + k },
    `${t('wire.tab_' + k)} (${(counts || {})[k] ?? 0})`)));
  const row = it => h('li', { class: 'wirerow' }, h('a', { href: '#/admin/wire/item/' + it.id },
    h('strong', { text: it.title || it.subject || t('wire.no_subject') }),
    h('div', { class: 'hint', text: [it.sender_name || it.from_name, it.sender_address || it.from_address, when(it.received_at)].filter(Boolean).join(' · ') }),
    it.forwarded_by ? h('div', { class: 'hint', text: t('wire.forwarded_by', { name: it.forwarded_by.name || '?' }) }) : null,
    it.summary ? h('p', { class: 'wiresummary', text: it.summary }) : null,
    it.status === 'failed' ? h('p', { class: 'hint', text: t('wire.problem', { error: it.error || '?' }) }) : null,
    it.status === 'ignored' ? h('p', { class: 'hint', text: t('wire.ignored_because', { why: it.ignored_reason || '?' }) }) : null,
    it.status === 'parsed' ? pills(it.checks) : null,
    h('div', { class: 'wirepills' },
      it.images ? h('span', { class: 'pill wirepill', text: t('wire.pictures', { count: it.images }) }) : null,
      it.duplicates ? h('span', { class: 'pill wirepill warn', text: t('wire.duplicates', { count: it.duplicates }) }) : null,
      it.plus_tag ? h('span', { class: 'pill wirepill', text: '+' + it.plus_tag }) : null),
    warningsOf(it.warnings)));
  const list = items || [];
  ctx.page(h('section', { class: 'card pinned wirepen' }, backLink('#/admin', t('nav.admin')),
    h('h1', { i18n: 'wire.pen' }), h('p', { class: 'hint', i18n: 'wire.pen_intro' }),
    counts && counts.working ? h('p', { class: 'hint', text: t('wire.working', { count: counts.working }) }) : null,
    tabs,
    list.length ? h('ul', { class: 'plain wirelist' }, list.map(row)) : h('p', { class: 'typed', i18n: 'wire.empty_' + tab }),
    list.length === 30 ? h('p', {}, h('a', { class: 'btn small ghost', href: '#/admin/wire/' + tab + '/' + encodeURIComponent(list[29].received_at), i18n: 'wire.older' })) : null));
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
  if (!ctx.isAdmin()) { location.hash = '#/profile'; return; }
  ctx.page(h('p', { class: 'hint', i18n: 'common.loading' }));
  const { data: it, error } = await sb.rpc('admin_wire_item', { p_id: id });
  const back = backLink('#/admin/wire/' + (it && it.pen && it.status === 'parsed' ? it.pen : it && it.status === 'failed' ? 'problems' : it && it.status === 'ignored' ? 'ignored' : 'unknown'), t('wire.pen'));
  if (error || !it) return ctx.page(h('section', { class: 'card pinned' }, back, h('p', { class: 'typed', i18n: error ? 'common.error' : 'wire.not_found' })));
  const p = it.parsed || {};
  const kv = (k, v) => v ? h('div', { class: 'kv' }, h('span', { class: 'hint', i18n: k }), typeof v === 'string' ? h('span', { text: v }) : v) : null;
  const s = it.sender;
  const rawBtn = it.has_raw ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.raw', onclick: async (ev) => {
    ev.target.disabled = true;
    const { data, error } = await sb.functions.invoke('wire-admin', { body: { id: it.id } });
    ev.target.disabled = false;
    if (error || !data || !safeHref(data.url)) return ctx.fail(error || 'no link');
    track('admin_wire_raw'); location.href = data.url; } }) : h('p', { class: 'hint', i18n: 'wire.raw_gone' });
  ctx.page(h('section', { class: 'card pinned wireitem' }, back,
    h('h1', { text: p.title || it.subject || t('wire.no_subject') }),
    h('div', { class: 'wiremeta' },
      kv('wire.from', [it.from_name, it.from_address].filter(Boolean).join(' · ')),
      it.forward ? kv('wire.original_sender', [it.forward.from_name, it.forward.from_address].filter(Boolean).join(' · ')) : null,
      it.forwarded_by ? kv('wire.forwarded', h('a', { href: '#/person/' + it.forwarded_by.id, text: it.forwarded_by.name || '?' })) : null,
      it.forward && it.forward.note ? kv('wire.their_note', it.forward.note) : null,
      kv('wire.received', when(it.received_at)),
      kv('wire.to', (it.to || []).join(', ')),
      s ? kv('wire.sender', t('wire.sender_line', { status: t('wire.sender_' + s.status), count: s.sends, since: day(s.first_seen_at) })) : null,
      s && s.brought_in_by ? kv('wire.brought_in', h('a', { href: '#/person/' + s.brought_in_by.id, text: s.brought_in_by.name || '?' })) : null,
      it.status === 'failed' ? kv('wire.problem_label', it.error) : null,
      it.status === 'ignored' ? kv('wire.ignored_label', it.ignored_reason) : null),
    it.status === 'parsed' ? pills(it.checks) : null,
    warningsOf(p.warnings),
    (it.duplicates || []).length ? h('div', { class: 'wiredups' }, h('p', { class: 'hint', i18n: 'wire.dups_heading' }),
      h('ul', { class: 'plain' }, it.duplicates.map(d => h('li', {}, h('a', { href: '#/admin/wire/item/' + d.id, text: `${d.subject || '?'} · ${d.from_address || ''} · ${when(d.received_at)}` }))))) : null,
    h('p', { class: 'hint wirenote', i18n: 'wire.w1_note' }),
    h('div', { class: 'wirepreview' }, (p.blocks || []).length ? p.blocks.map(b => blockView(b, it.images)) : h('p', { class: 'typed', i18n: 'wire.no_blocks' })),
    p.look && (p.look.colors || []).length ? h('div', { class: 'wirelook' }, h('span', { class: 'hint', i18n: 'wire.look' }),
      [...(p.look.colors || []), p.look.button_bg].filter(c => /^#[0-9a-f]{6}$/.test(c || '')).map(c => h('span', { class: 'wireswatch', style: 'background:' + c, title: c })),
      h('span', { class: 'hint', text: [p.look.font, p.look.button_shape ? t('wire.shape_' + p.look.button_shape) : null].filter(Boolean).join(' · ') })) : null,
    h('p', { class: 'btns' }, rawBtn)));
}
