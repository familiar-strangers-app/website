// News wire, batch W3: reading the wire (canvas "Magazine view concepts", artboards 1–7).
//  - My issue: comes out Monday 6 am in the member's time zone and stays the same once opened (wire_issue).
//    Its cover is the promo in it the most people were into.
//  - Everything: every promo that reaches them, newest first, 30 at a time (wire_feed), led by this week's cover
//    (Tim's pick, wire_cover_now, W5c) when it reaches them.
//  - One promo (wire_promo): the sender's colours, its blocks, the player links, Into it / Not for me,
//    Say more, and a share link for open promos. Download links only arrive for members allowed them.
// Everything a sender wrote is drawn with h(), so it goes on the page as text, never as HTML.
// Plays, downloads and link clicks are recorded (wire_event); the database counts each member once per promo.
import { sb, h, icon, backLink } from './lib.js?v=20261231191820';
import { t, formatDate, locale } from './i18n.js?v=20261231191820';
import { mediaUrl } from './media.js?v=20261231191820';

let ctx = null;   // { here, fail, flash, me } from app.js. Each screen takes its navigation with ctx.here() and draws
                  // with its page, so a screen that loads after the member has moved on draws nothing (review-fixes 39)
export function initWire(c) { ctx = c; }

const cfg = window.FS_CONFIG || {};
const imgUrl = p => p && /^img\/[0-9a-f-]{36}\.webp$/.test(p) ? cfg.SUPABASE_URL + '/storage/v1/object/public/wire/' + p : null;
// W5b: a builder promo's pictures are the business's own uploads, in the media bucket (b/<business>/<file>)
const bizImgUrl = p => typeof p === 'string' && p.startsWith('b/') ? mediaUrl(p) : null;
const coverUrl = c => c ? (c.path ? imgUrl(c.path) : bizImgUrl(c.media)) : null;
const safeHref = u => typeof u === 'string' && /^(https?:|mailto:)/i.test(u) ? u : null;
const SOURCES = ['issue', 'feed', 'business', 'search', 'link'];
const loading = page => page(h('p', { class: 'hint', i18n: 'common.loading' }));

// Loads retry, so a dropped connection never looks like an empty issue or a missing promo
async function rpc(fn, args) {
  let r = await sb.rpc(fn, args);
  for (let k = 0; k < 2 && r.error && !/not signed in|not available|not allowed|bad /.test(r.error.message || ''); k++) {
    await new Promise(x => setTimeout(x, 1200)); r = await sb.rpc(fn, args);
  }
  return r;
}
const record = (promo, kind, ref, source) => sb.rpc('wire_event', { p_promo: promo, p_kind: kind, p_ref: ref == null ? null : String(ref), p_source: source }).then(() => {}, () => {});

// The member's time zone, for the Monday issue. Sent when it changes (a phone that travels), never read back.
export async function syncTimezone(uid) {
  let tz = ''; try { tz = Intl.DateTimeFormat().resolvedOptions().timeZone || ''; } catch (e) {}
  if (!tz || !uid) return;
  const key = 'fs_tz_' + uid;
  try { if (localStorage.getItem(key) === tz) return; } catch (e) {}
  const { error } = await sb.rpc('set_my_timezone', { p_tz: tz });
  if (!error) try { localStorage.setItem(key, tz); } catch (e) {}
}

const senderOf = p => (p.business && p.business.name) || p.sender_name || t('wire.someone');
const dayOf = d => new Intl.DateTimeFormat(locale(), { weekday: 'long', day: 'numeric', month: 'long' }).format(new Date(d + 'T12:00:00'));
const mondayBefore = d => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() - 7); return x.toISOString().slice(0, 10); };   // date only, so no time zone can shift it
const pillsOf = p => [
  p.newcomer ? h('span', { class: 'pill wirenew', i18n: 'wire.new_on_wire' }) : null,
  !p.business ? h('span', { class: 'pill', i18n: 'wire.unclaimed' }) : null,
  p.audience === 'limited' ? h('span', { class: 'pill', i18n: 'wire.limited' }) : null];

// A readable text colour on the sender's own colour
function onColour(hex) {
  const m = /^#?([0-9a-f]{6})$/i.exec(hex || ''); if (!m) return null;
  const n = parseInt(m[1], 16), lum = c => { c /= 255; return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4; };
  const L = 0.2126 * lum(n >> 16) + 0.7152 * lum((n >> 8) & 255) + 0.0722 * lum(n & 255);
  return L > 0.22 ? '#141414' : '#ffffff';
}
const colourOf = p => { const c = p.look && Array.isArray(p.look.colors) ? p.look.colors[0] : null; return onColour(c) ? '#' + c.replace('#', '') : null; };

function card(c, source, opts) {
  const cover = coverUrl(c.cover);
  return h('li', { class: 'wirecard' + (opts && opts.big ? ' big' : '') },
    h('a', { href: '#/wire/p/' + c.id + '/' + source },
      opts && opts.label ? h('p', { class: 'wirekicker', text: opts.label }) : null,
      cover ? h('img', { class: 'wirecover', src: cover, alt: '', loading: 'lazy', width: c.cover.width || null, height: c.cover.height || null }) : null,
      h('p', { class: 'hint', text: [senderOf(c), c.published_at ? formatDate(c.published_at) : null].filter(Boolean).join(' · ') }),
      h('strong', { class: 'wiretitle', text: c.title || t('wire.untitled') }),
      c.summary ? h('p', { class: 'wiresummary', text: c.summary }) : null,
      h('div', { class: 'wirepills' }, pillsOf(c),
        c.my_reaction ? h('span', { class: 'pill on', i18n: 'wire.react_' + c.my_reaction }) : null)));
}

function tabs(on) {
  return h('div', { class: 'seg wiretabs', role: 'tablist' },
    h('a', { class: 'segbtn' + (on === 'issue' ? ' on' : ''), href: '#/wire', role: 'tab', 'aria-selected': String(on === 'issue'), i18n: 'wire.my_issue' }),
    h('a', { class: 'segbtn' + (on === 'feed' ? ' on' : ''), href: '#/wire/everything', role: 'tab', 'aria-selected': String(on === 'feed'), i18n: 'wire.everything' }));
}
// "+ New promo" for everyone (ticket 11): app.js hands in the button, which finds or asks which business, or explains
const head = on => [ctx.newPromo ? h('div', { class: 'headrow' }, h('h1', { i18n: 'nav.wire' }), ctx.newPromo()) : h('h1', { i18n: 'nav.wire' }), tabs(on)];
const failed = (page, on) => page(h('section', { class: 'card pinned wire' }, head(on), h('p', { class: 'typed', i18n: 'wire.load_failed' }),
  h('p', {}, h('button', { class: 'btn small ghost', type: 'button', onclick: () => window.dispatchEvent(new HashChangeEvent('hashchange')), i18n: 'wire.try_again' }))));

// My issue. week: a Monday (yyyy-mm-dd) for an earlier issue, or nothing for this week's.
export async function wireIssueView(week) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  const wk = /^\d{4}-\d{2}-\d{2}$/.test(week || '') ? week : null;
  const { data, error } = await rpc('wire_issue', { p_week: wk });
  if (error || !data) return failed(page, 'issue');
  const items = data.items || [];
  const cover = items.find(i => i.id === data.cover) || null;
  const rest = items.filter(i => i !== cover);
  const older = h('p', { class: 'wireolder' }, h('a', { href: '#/wire/week/' + mondayBefore(data.week), i18n: 'wire.last_week' }),
    wk ? [' · ', h('a', { href: '#/wire', i18n: 'wire.this_week' })] : null);
  if (!items.length) {
    return page(h('section', { class: 'card pinned wire' }, head('issue'),
      h('p', { class: 'hint', text: t('wire.issue_of', { day: dayOf(data.week) }) }),
      h('div', { class: 'wireempty' },
        h('h2', { i18n: wk ? 'wire.empty_old' : 'wire.empty_heading' }),
        wk ? null : h('p', { i18n: 'wire.empty_body' }),
        h('p', { class: 'actions' }, h('a', { class: 'btn', href: '#/wire/everything', i18n: 'wire.browse_everything' }),
          h('a', { class: 'btn ghost', href: '#/contacts/businesses', i18n: 'wire.find_senders' }))),
      older));
  }
  page(h('section', { class: 'card pinned wire' }, head('issue'),
    h('p', { class: 'hint', text: t('wire.issue_of', { day: dayOf(data.week) }) + ' · ' + t('wire.promos', { count: items.length }) }),
    cover ? h('ul', { class: 'plain wirelist' }, card(cover, 'issue', { big: true, label: t('wire.cover_mine') })) : null,
    rest.length ? h('ul', { class: 'plain wirelist' }, rest.map(c => card(c, 'issue'))) : null,
    h('p', { class: 'hint', i18n: 'wire.issue_how' }),
    older));
}

// Everything, newest first. before: the published time of the last card on the previous page.
export async function wireFeedView(before) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  let b = null; try { b = before ? decodeURIComponent(before) : null; } catch (e) {}
  if (b && isNaN(Date.parse(b))) b = null;
  // W5c: this week's cover (Tim's pick) leads the first page, only if it reaches this member anyway
  const [{ data, error }, cov] = await Promise.all([rpc('wire_feed', { p_before: b }),
    b ? Promise.resolve({ data: null }) : sb.rpc('wire_cover_now').then(r => r, () => ({ data: null }))]);
  if (error || !Array.isArray(data)) return failed(page, 'feed');
  const cover = cov && !cov.error && cov.data && cov.data.promo ? cov.data : null;
  const rest = cover ? data.filter(c => c.id !== cover.promo.id) : data;
  page(h('section', { class: 'card pinned wire' }, head('feed'),
    h('p', { class: 'hint', i18n: 'wire.everything_intro' }),
    cover ? h('ul', { class: 'plain wirelist' }, card(cover.promo, 'feed', { big: true, label: t('wire.cover_week') })) : null,
    cover && cover.line ? h('p', { class: 'wirecoverline', text: '“' + cover.line + '”' }) : null,
    rest.length ? h('ul', { class: 'plain wirelist' }, rest.map(c => card(c, 'feed'))) : cover ? null : h('p', { class: 'typed', i18n: b ? 'wire.no_older' : 'wire.feed_empty' }),
    data.length === 30 ? h('p', {}, h('a', { class: 'btn small ghost', href: '#/wire/everything/' + encodeURIComponent(data[29].published_at), i18n: 'wire.older' })) : null));
}

// One business's promos that reach the member (from its page's "On the News wire"), 30 at a time.
export async function wireBusinessView(id, before) {
  const nav = ctx.here(), { page } = nav;
  loading(page);
  if (!/^[0-9a-f-]{36}$/.test(id || '')) return failed(page, 'feed');
  let b = null; try { b = before ? decodeURIComponent(before) : null; } catch (e) {}
  if (b && isNaN(Date.parse(b))) b = null;
  const [{ data, error }, { data: biz }] = await Promise.all([rpc('wire_business_promos', { p_business: id, p_before: b }),
    sb.from('businesses').select('id,name,handle').eq('id', id).maybeSingle()]);
  if (error || !Array.isArray(data)) return failed(page, 'feed');
  page(biz ? backLink('#/b/' + biz.handle, biz.name) : null, h('section', { class: 'card pinned wire' },
    h('h1', { text: biz ? t('wire.from_biz', { name: biz.name }) : t('nav.wire') }),
    data.length ? h('ul', { class: 'plain wirelist' }, data.map(c => card(c, 'business'))) : h('p', { class: 'typed', i18n: b ? 'wire.no_older' : 'wire.biz_empty' }),
    data.length === 30 ? h('p', {}, h('a', { class: 'btn small ghost', href: '#/wire/b/' + id + '/' + encodeURIComponent(data[29].published_at), i18n: 'wire.older' })) : null,
    h('p', {}, h('a', { href: '#/wire/everything', i18n: 'wire.browse_everything' }))));
}

// ---------- one promo ----------
function runsOf(runs, onLink) {
  return (runs || []).map(r => {
    const kids = String(r.text || '').split('\n').flatMap((part, k) => k ? [h('br'), part] : [part]);
    const href = safeHref(r.href);
    let el = href ? h('a', { href, target: '_blank', rel: 'noopener noreferrer nofollow', onclick: () => onLink(href) }, ...kids) : h('span', {}, ...kids);
    if (r.b) el = h('strong', {}, el);
    if (r.i) el = h('em', {}, el);
    return el;
  });
}

function blockView(b, p, n, ev) {
  const img = k => { const im = (p.images || []).find(x => x.position === k); return im ? imgUrl(im.path) : null; };
  const link = (href, cls, label, kind, ref) => h('a', { class: cls, href, target: '_blank', rel: 'noopener noreferrer nofollow', onclick: () => ev(kind, ref) }, label);
  switch (b.type) {
    case 'heading': return h(b.level === 1 ? 'h2' : 'h3', { class: 'wireh' }, runsOf(b.runs, u => ev('clicked', u)));
    case 'text': return h('p', { class: 'wiretext' + (b.list ? ' list' : '') }, runsOf(b.runs, u => ev('clicked', u)));
    case 'quote': return h('blockquote', { class: 'wirequote' }, runsOf(b.runs, u => ev('clicked', u)));
    case 'divider': return h('hr');
    case 'image': { const u = b.path ? bizImgUrl(b.path) : img(b.img); if (!u) return null; const im = h('img', { class: 'wireimg', src: u, alt: b.alt || '', loading: 'lazy' });
      return safeHref(b.href) ? link(b.href, 'wireimglink', im, 'clicked', b.href) : im; }
    case 'button': return safeHref(b.href) ? h('p', {}, link(b.href, 'btn small ghost', b.label || b.href, 'clicked', b.href)) : null;
    case 'video': { const u = b.img !== undefined ? img(b.img) : null; if (!safeHref(b.url)) return null;
      return h('div', { class: 'wirevideo' }, u ? h('img', { class: 'wireimg', src: u, alt: '' }) : null, link(b.url, '', t('wire.video', { provider: b.provider || '' }), 'clicked', b.url)); }
    case 'track': {
      const stream = safeHref(b.stream), dl = safeHref(b.download);
      if (!stream && !dl) return null;
      return h('div', { class: 'wiretrack' }, h('span', { class: 'wiretrackn', text: String(n) }), h('strong', { text: b.label || t('wire.track') }),
        h('span', { class: 'wiretrackbtns' },
          stream ? link(stream, 'btn small', [icon('play', 14), h('span', { text: b.provider === 'disco' ? t('wire.listen_disco') : t('wire.listen') })], 'played', n) : null,
          dl ? link(dl, 'btn small ghost', [icon('download', 14), h('span', { i18n: 'wire.download' })], 'downloaded', n) : null));
    }
    default: return null;
  }
}

// The promo's blocks as members see them; the editor's Preview uses it too (ev records nothing there)
export function promoBlocks(p, ev) {
  let n = 0;
  return (p.blocks || []).map(b => blockView(b, p, b.type === 'track' ? ++n : n, ev || (() => {})));
}
export { colourOf, onColour };

// "This promo isn't available": a limited promo names its sender (never its title or lists); anything else just says so
async function unavailable(page, id, back) {
  const { data: u } = await rpc('wire_promo_unavailable', { p_id: id });
  const biz = u && u.limited && u.business;
  page(h('section', { class: 'card pinned wire wiregone' }, back, h('h1', { i18n: 'wire.gone_heading' }),
    h('p', { i18n: biz ? 'wire.gone_limited' : 'wire.gone' }),
    h('p', { class: 'actions' }, biz && biz.handle ? h('a', { class: 'btn', href: '#/b/' + biz.handle, text: t('wire.see_biz', { name: biz.name }) }) : null,
      h('a', { class: 'btn ghost', href: '#/wire', i18n: 'wire.back_to_wire' }))));
}

export async function wirePromoView(id, source, share) {
  const nav = ctx.here(), { page } = nav;
  if (!/^[0-9a-f-]{36}$/i.test(id || '')) { location.hash = '#/wire'; return; }
  const src = SOURCES.includes(source) ? source : 'feed';
  const code = src === 'link' && /^[a-z0-9]{10}$/.test(share || '') ? share : null;
  loading(page);
  const { data: p, error } = await rpc('wire_promo', { p_id: id, p_source: src, p_share: code });
  const back = src === 'issue' ? backLink('#/wire', t('wire.my_issue')) : backLink('#/wire/everything', t('wire.everything'));
  if (error) return page(h('section', { class: 'card pinned wire' }, back, h('p', { class: 'typed', i18n: 'wire.load_failed' })));
  if (!p) return unavailable(page, id, back);
  const ev = (kind, ref) => record(p.id, kind, ref, src);
  const blocks = promoBlocks(p, ev);
  const tracks = (p.blocks || []).filter(b => b.type === 'track').map((b, k) => ({ n: k + 1, label: b.label || t('wire.track_n', { n: k + 1 }) }));
  const bg = colourOf(p), fg = bg ? onColour(bg) : null;
  const name = senderOf(p);
  const band = h('header', { class: 'wireband', style: bg ? `background:${bg};color:${fg}` : null },
    p.business && p.business.handle ? h('a', { href: '#/b/' + p.business.handle, style: fg ? `color:${fg}` : null, text: name }) : h('strong', { text: name }),
    h('span', { class: 'wirewhen', text: p.published_at ? formatDate(p.published_at) : '' }));

  // Into it / Not for me: one at a time; pressing the chosen one again takes it back
  let mine = p.my_reaction || null;
  const reactBtn = r => h('button', { type: 'button', class: 'btn small ghost wirereact', 'data-r': r, 'aria-pressed': String(mine === r), onclick: () => react(mine === r ? null : r) }, h('span', { i18n: 'wire.react_' + r }));
  const into = reactBtn('into_it'), notfor = reactBtn('not_for_me');
  async function react(r) {
    const was = mine; mine = r; paint();
    const { error } = await sb.rpc('wire_react', { p_promo: p.id, p_reaction: r });
    if (error) { mine = was; paint(); ctx.fail(error); }
  }
  function paint() { into.setAttribute('aria-pressed', String(mine === 'into_it')); notfor.setAttribute('aria-pressed', String(mine === 'not_for_me')); }

  // Say more: a note to the sender, about the whole promo or one track
  const sayBox = h('div', { class: 'wiresay', hidden: true });
  const sayBtn = h('button', { type: 'button', class: 'btn small ghost', 'aria-expanded': 'false', onclick: () => openSay() }, h('span', { i18n: 'wire.say_more' }));
  function openSay() {
    if (!sayBox.hidden) return;
    const note = h('textarea', { id: 'wirenote', rows: 4, maxlength: 2000, required: true });
    const pick = tracks.length ? h('select', { id: 'wiretrack' }, h('option', { value: '', i18n: 'wire.whole_promo' }), tracks.map(x => h('option', { value: String(x.n), text: x.label }))) : null;
    const also = h('input', { type: 'checkbox', id: 'wirealso', checked: false });
    const sendBtn = h('button', { class: 'btn', type: 'submit', text: t('wire.send_to', { name }) });
    const form = h('form', { onsubmit: async e => {
      e.preventDefault();
      const body = note.value.trim(); if (!body) { note.focus(); return; }
      sendBtn.disabled = true;
      const { error } = await sb.rpc('wire_say_more', { p_promo: p.id, p_track: pick && pick.value ? Number(pick.value) : null, p_body: body, p_also_into_it: also.checked });
      sendBtn.disabled = false;
      if (error) return ctx.flash(/slow down/.test(error.message || '') ? t('wire.slow_down') : t('common.error'), 'bad');
      if (also.checked) { mine = 'into_it'; paint(); }
      closeSay(); ctx.flash(t('wire.sent_to', { name }));
    } },
      h('h2', { i18n: 'wire.say_more' }),
      h('label', { for: 'wirenote', i18n: 'wire.your_note' }), note,
      pick ? [h('label', { for: 'wiretrack', i18n: 'wire.about_track' }), pick] : null,
      h('label', { class: 'wirecheck', for: 'wirealso' }, also, h('span', { i18n: 'wire.also_into_it' })),
      h('p', { class: 'hint', text: t('wire.say_where', { name }) }),
      h('p', { class: 'actions' }, sendBtn, h('button', { class: 'btn ghost', type: 'button', onclick: closeSay, i18n: 'common.cancel' })));
    sayBox.replaceChildren(form); sayBox.hidden = false; sayBtn.setAttribute('aria-expanded', 'true'); note.focus();
  }
  function closeSay() { sayBox.hidden = true; sayBox.replaceChildren(); sayBtn.setAttribute('aria-expanded', 'false'); }

  // Share: open promos only; the link carries this member's share code
  const shareBtn = p.can_share ? h('button', { type: 'button', class: 'iconbtn', onclick: async () => {
    const { data: c, error } = await sb.rpc('wire_share', { p_promo: p.id });
    if (error || !c) return ctx.fail(error);
    const url = location.origin + location.pathname + '#/wire/p/' + p.id + '/link/' + c;
    if (navigator.share) { try { await navigator.share({ title: p.title || name, url }); return; } catch (e) { if (e && e.name === 'AbortError') return; } }
    try { await navigator.clipboard.writeText(url); ctx.flash(t('wire.link_copied')); } catch (e) { window.prompt(t('wire.copy_this'), url); }
  } }, icon('share', 16), h('span', { i18n: 'wire.share' })) : null;

  // W5a: "Is this yours? Claim it" on an unclaimed open promo (shown once wire_promo_sender answers)
  const claimLink = h('span');
  if (!p.business && p.audience === 'open') sb.rpc('wire_promo_sender', { p_promo: p.id }).then(({ data }) => {
    if (data && /^[0-9a-f-]{36}$/i.test(data)) claimLink.replaceChildren(' ', h('a', { href: '#/wire/claim/' + data, i18n: 'wire.claim_it' }));
  }, () => {});
  page(h('article', { class: 'card pinned wire wirepromo' }, back,
    band,
    h('div', { class: 'wirepills' }, pillsOf(p)),
    !p.business ? h('p', { class: 'hint' }, h('span', { text: t('wire.unclaimed_note', { name }) }), claimLink) : null,
    h('h1', { class: 'wiretitle', text: p.title || t('wire.untitled') }),
    p.summary ? h('p', { class: 'wiresummary', text: p.summary }) : null,
    h('div', { class: 'wirebody' }, blocks),
    p.also_from && p.also_from.length ? h('p', { class: 'hint', text: t('wire.also_from', { names: p.also_from.join(', ') }) }) : null,
    h('div', { class: 'wireactions' }, into, notfor, sayBtn, shareBtn || h('span', { class: 'pill wirenoshare', i18n: 'wire.not_for_sharing' })),
    sayBox));
}

// A draft the database held (wire_list_not_found): why nobody gets it yet. held is 'list' (its email named a list we
// can't find), 'address' (none of our addresses was in To) or nothing. A word this copy doesn't know reads as 'list'.
// The editor shows it; App admin's page for the email has its own words (wire_admin.js).
export const heldNote = held => held ? h('p', { class: 'wirediscnote wireheld', role: 'status', i18n: held === 'address' ? 'wedit.no_address_of_ours' : 'wedit.list_not_found' }) : null;
