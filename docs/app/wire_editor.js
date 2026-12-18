// News wire, batch W5b: the block editor and the from-scratch builder (canvas "Magazine view concepts", artboards 13
// and 14, with the changes in 21–24). Any member of the business (admins and team) can use them.
//  - Your promos (#/b/<handle>/promos): drafts and the ones on the wire, with New promo
//  - The editor (#/wire/edit/<promo>): Edit and Preview; blocks you can move, change and remove; text with bold,
//    italic and links only; the Player block with a Streaming link and a Download link per track; your look; tags;
//    Who gets it (Open or Limited) with Downloads for; Save draft and Put it on the wire; Take it off the wire
//  - The builder is the same editor, on an empty draft (wire_promo_new)
//  - Two questions asked once, as sheets: "Does this playlist allow downloads?" (per DISCO playlist) and
//    "Send download links to the network?" (per business, admins only)
// The database rebuilds every block from what's allowed (wire_promo_save), so nothing here is trusted. Everything a
// sender wrote goes on the page with h(), as text.
import { sb, h, hintFor, icon, backLink, rpcList } from './lib.js?v=20261218185803';
import { t, formatDate } from './i18n.js?v=20261218185803';
import { track } from './activity.js?v=20261218185803';
import { mediaUrl, fitImage, uploadMedia } from './media.js?v=20261218185803';
import { promoBlocks, colourOf, onColour } from './wire.js?v=20261218185803';
import { lookSummary, lookEditor } from './wire_biz.js?v=20261218185803';

let ctx = null;   // { page, fail, flash, me } from app.js
export function initWireEditor(c) { ctx = c; }

const cfg = window.FS_CONFIG || {};
const wireImg = p => p && /^img\/[0-9a-f-]{36}\.webp$/.test(p) ? cfg.SUPABASE_URL + '/storage/v1/object/public/wire/' + p : null;
const isUuid = v => /^[0-9a-f-]{36}$/i.test(v || '');
const okUrl = u => /^https?:\/\/[^\s<>"]+\.[^\s<>"]+$/i.test(u || '') ? u : null;
const okHref = u => okUrl(u) || (/^mailto:[^@\s?<>"]+@[^@\s?<>"]+$/i.test(u || '') ? u : null);
// The same key the database uses for a DISCO playlist: host and path, lowercased, no query
const discoKey = u => /^https?:\/\/([a-z0-9-]+\.)*disco\.ac(\/|$)/i.test(u || '') ? u.replace(/^https?:\/\/(www\.)?/i, '').replace(/[?#].*$/, '').toLowerCase() : null;
const PROVIDERS = [['disco', /(^|\.)disco\.ac$/], ['spotify', /(^|\.)spotify\.com$/], ['soundcloud', /(^|\.)soundcloud\.com$/], ['bandcamp', /(^|\.)bandcamp\.com$/],
  ['youtube', /(^|\.)(youtube\.com|youtu\.be)$/], ['vimeo', /(^|\.)vimeo\.com$/], ['apple_music', /^music\.apple\.com$/], ['tidal', /(^|\.)tidal\.com$/], ['deezer', /(^|\.)deezer\.com$/]];
const providerOf = u => { let host = ''; try { host = new URL(u).hostname.toLowerCase(); } catch (e) { return null; } const m = PROVIDERS.find(([, re]) => re.test(host)); return m ? m[0] : null; };

async function rpc(fn, args) {
  let r = await sb.rpc(fn, args);
  for (let k = 0; k < 2 && r.error && !/not |bad |slow down|taken down|can't|needs a|another business|yes or no|main type/.test(r.error.message || ''); k++) {
    await new Promise(x => setTimeout(x, 1200)); r = await sb.rpc(fn, args);
  }
  return r;
}
const loading = () => ctx.page(h('p', { class: 'hint', i18n: 'common.loading' }));
const failMsg = e => { const m = (e && e.message) || '';
  return /slow down/.test(m) ? t('wedit.slow_down') : /bad block/.test(m) ? t('wedit.bad_block') : /taken down|not one of your promos/.test(m) ? t('wedit.cant_edit') : t('common.error'); };

// New promo: an empty draft for this business, opened in the builder. Also "+ New promo" on the News wire (app.js,
// ticket 11). Resolves true once it's opening; on failure says so and resolves false.
export async function startPromo(b) {
  const { data, error } = await rpc('wire_promo_new', { p_business: b.id });
  if (error || !isUuid(data)) { ctx.flash(failMsg(error), 'bad'); return false; }
  track('wire_promo_new'); location.hash = '#/wire/edit/' + data;
  return true;
}

// ---------- Your promos ----------
let listState = 'draft';
export async function wirePromosView(b, onTeam) {
  if (!onTeam) { location.hash = '#/b/' + b.handle; return; }
  loading();
  let offset = 0, rows = [];
  const list = h('ul', { class: 'plain wirelist wiremine' }), more = h('p');
  const fetchPage = async () => {
    const { data, error } = await rpc('wire_my_promos', { p_business: b.id, p_state: listState, p_limit: 20, p_offset: offset });
    if (error || !Array.isArray(data)) { list.replaceChildren(h('li', { class: 'typed', i18n: 'wire.load_failed' })); return; }
    rows = rows.concat(data); offset += data.length;
    list.replaceChildren(rows.length ? rows.map(r => h('li', {},
      h('a', { href: '#/wire/edit/' + r.id },
        h('strong', { class: 'wiretitle', text: r.title || t('wire.untitled') }),
        h('span', { class: 'hint', text: [r.state === 'published' && r.published_at ? t('wedit.sent_on', { date: formatDate(r.published_at) }) : t('wedit.started_on', { date: formatDate(r.created_at) }),
          t(r.came_in_as === 'builder' ? 'wedit.made_here' : 'wedit.from_email'), r.audience === 'limited' ? t('wire.limited') : null].filter(Boolean).join(' · ') })),
      r.state === 'draft' && r.needs ? h('span', { class: 'pill wirepill warn', text: t(r.needs === 1 ? 'wedit.needs_one' : 'wedit.needs_n', { count: r.needs }) }) : null,
      r.state === 'published' ? h('a', { class: 'hint', href: '#/b/' + b.handle + '/stats/' + r.id, i18n: 'wedit.see_stats' }) : null))
      : h('li', { class: 'typed', i18n: listState === 'draft' ? 'wedit.no_drafts' : 'wedit.none_sent' }));
    more.replaceChildren(data.length === 20 ? h('button', { type: 'button', class: 'btn small ghost', i18n: 'wire.older', onclick: fetchPage }) : null);
  };
  const tab = (s, key) => h('button', { type: 'button', role: 'tab', class: 'segbtn' + (s === listState ? ' on' : ''), 'aria-selected': String(s === listState), i18n: key,
    onclick: () => { listState = s; wirePromosView(b, onTeam); } });
  const newBtn = h('button', { type: 'button', class: 'btn small withicon', onclick: async () => {
    newBtn.disabled = true;
    await startPromo(b);
    newBtn.disabled = false;
  } }, icon('plus', 16), h('span', { i18n: 'wedit.new' }));
  ctx.page(backLink('#/b/' + b.handle + '/manage', b.name), h('section', { class: 'card pinned wire' },
    h('div', { class: 'headrow' }, h('h1', { i18n: 'wedit.your_promos' }), newBtn),
    h('p', { class: 'hint', i18n: 'wedit.or_email' }),
    h('div', { class: 'seg', role: 'tablist' }, tab('draft', 'wedit.drafts'), tab('published', 'wedit.on_wire')),
    list, more,
    h('p', {}, h('a', { href: '#/b/' + b.handle + '/stats', i18n: 'sstats.heading' }))));
  fetchPage();
}

// ---------- a sheet over the editor ----------
function sheet(title, body, buttons) {
  return new Promise(resolve => {
    const close = v => { dlg.remove(); document.body.classList.remove('modal-open'); document.removeEventListener('keydown', esc); resolve(v); };
    const esc = e => { if (e.key === 'Escape') close(null); };
    const dlg = h('div', { class: 'modal', role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': 'sheet-title', onclick: e => { if (e.target === dlg) close(null); } },
      h('div', { class: 'modal-box sheet wiresheet' }, h('h2', { id: 'sheet-title', class: 'first', text: title }), body,
        h('div', { class: 'btns' }, buttons.map(([label, v, cls]) => h('button', { type: 'button', class: 'btn ' + (cls || ''), text: label, onclick: () => close(v) })))));
    document.addEventListener('keydown', esc);
    document.body.append(dlg); document.body.classList.add('modal-open');
    dlg.querySelector('button').focus();
  });
}

// ---------- text with bold, italic and links ----------
function runsToNodes(runs) {
  return (runs || []).map(r => {
    let el = h('span', {}, String(r.text || '').split('\n').flatMap((part, k) => k ? [h('br'), part] : [part]));
    if (r.href) el = h('a', { href: r.href }, el);
    if (r.i) el = h('em', {}, el);
    if (r.b) el = h('strong', {}, el);
    return el;
  });
}
function nodesToRuns(root) {
  const out = [];
  const push = (text, st) => { if (!text) return; const last = out[out.length - 1];
    if (last && !!last.b === !!st.b && !!last.i === !!st.i && (last.href || null) === (st.href || null)) last.text += text;
    else out.push(Object.assign({ text }, st.b ? { b: true } : {}, st.i ? { i: true } : {}, st.href ? { href: st.href } : {})); };
  const walk = (n, st, first) => {
    if (n.nodeType === 3) { push(n.nodeValue.replace(/ /g, ' '), st); return; }
    if (n.nodeType !== 1) return;
    const tag = n.tagName;
    if (tag === 'BR') { push('\n', st); return; }
    const s = Object.assign({}, st);
    if (tag === 'B' || tag === 'STRONG' || /bold|[6-9]00/.test(n.style && n.style.fontWeight || '')) s.b = true;
    if (tag === 'I' || tag === 'EM' || (n.style && n.style.fontStyle === 'italic')) s.i = true;
    if (tag === 'A' && okHref(n.getAttribute('href'))) s.href = n.getAttribute('href');
    if ((tag === 'DIV' || tag === 'P') && !first) push('\n', st);
    [...n.childNodes].forEach((c, k) => walk(c, s, k === 0));
  };
  [...root.childNodes].forEach((c, k) => walk(c, {}, k === 0));
  if (out.length) out[out.length - 1].text = out[out.length - 1].text.replace(/\n+$/, '');
  return out.filter(r => r.text);
}
function richText(runs, labelKey, opts) {
  const ed = h('div', { class: 'wirerich' + (opts && opts.big ? ' big' : ''), contenteditable: 'true', role: 'textbox', 'aria-multiline': 'true', 'aria-label': t(labelKey), spellcheck: 'true' }, runsToNodes(runs));
  ed.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); document.execCommand('insertLineBreak'); } });
  ed.addEventListener('paste', e => { e.preventDefault(); document.execCommand('insertText', false, (e.clipboardData || window.clipboardData).getData('text/plain')); });
  const cmd = (c, v) => { ed.focus(); document.execCommand(c, false, v); ed.dispatchEvent(new Event('input', { bubbles: true })); };
  const bar = h('div', { class: 'wirerichbar', role: 'toolbar', 'aria-label': t('wedit.format') },
    h('button', { type: 'button', class: 'iconbtn', title: t('wedit.bold'), 'aria-label': t('wedit.bold'), onmousedown: e => e.preventDefault(), onclick: () => cmd('bold') }, h('strong', { text: 'B' })),
    h('button', { type: 'button', class: 'iconbtn', title: t('wedit.italic'), 'aria-label': t('wedit.italic'), onmousedown: e => e.preventDefault(), onclick: () => cmd('italic') }, h('em', { text: 'I' })),
    h('button', { type: 'button', class: 'iconbtn', title: t('wedit.link'), 'aria-label': t('wedit.link'), onmousedown: e => e.preventDefault(), onclick: () => {
      const sel = window.getSelection();
      if (!sel || sel.isCollapsed || !ed.contains(sel.anchorNode)) { ctx.flash(t('wedit.select_first')); return; }
      const u = (window.prompt(t('wedit.link_prompt'), 'https://') || '').trim();
      if (!u) return; if (!okHref(u)) { ctx.flash(t('wedit.bad_link'), 'bad'); return; }
      cmd('createLink', u); } }, icon('link', 14)),
    h('button', { type: 'button', class: 'iconbtn', title: t('wedit.unlink'), 'aria-label': t('wedit.unlink'), onmousedown: e => e.preventDefault(), onclick: () => cmd('unlink') }, h('span', { text: '⌀' })));
  const el = h('div', { class: 'wirerichwrap' }, bar, ed);
  el.runs = () => nodesToRuns(ed);
  return el;
}

// ---------- one block in the editor ----------
const BLOCK_KEYS = { heading: 'wedit.b_heading', text: 'wedit.b_text', quote: 'wedit.b_quote', image: 'wedit.b_image', button: 'wedit.b_button',
  track: 'wedit.b_track', video: 'wedit.b_video', divider: 'wedit.b_divider' };

function blockEditor(b, d, needs) {
  const input = (labelKey, value, attrs) => { const { hint, ...rest } = attrs || {}; const el = h('input', Object.assign({ value: value || '', maxlength: 2000 }, rest));
    const l = h('span', { i18n: labelKey });
    return [el, h('label', { class: 'f' }, l, el, hint ? hintFor(el, hint, l) : null)]; };
  switch (b.type) {
    case 'heading': {
      const lvl = h('select', { 'aria-label': t('wedit.size') }, h('option', { value: '1', i18n: 'wedit.size_big', selected: b.level === 1 ? true : null }), h('option', { value: '2', i18n: 'wedit.size_medium', selected: b.level !== 1 ? true : null }));
      const rt = richText(b.runs, 'wedit.b_heading', { big: true });
      return { el: [lvl, rt], read: () => ({ type: 'heading', level: Number(lvl.value), runs: rt.runs() }) };
    }
    case 'text': case 'quote': {
      const rt = richText(b.runs, BLOCK_KEYS[b.type]);
      return { el: rt, read: () => Object.assign({ type: b.type, runs: rt.runs() }, b.list ? { list: true } : {}) };
    }
    case 'divider': return { el: null, read: () => ({ type: 'divider' }) };
    case 'image': {
      const im = b.path ? mediaUrl(b.path) : ((d.images || []).find(x => x.position === b.img) || {}).path;
      const url = b.path ? im : wireImg(im);
      const [alt, altRow] = input('wedit.alt', b.alt, { maxlength: 300, hint: 'wedit.alt_hint' });
      const [href, hrefRow] = input('wedit.img_link', b.href, { type: 'url', placeholder: 'https://' });
      return { el: [url ? h('img', { class: 'wireimg', src: url, alt: '' }) : h('p', { class: 'hint wireimgmissing', i18n: 'wedit.img_missing' }), altRow, hrefRow],
        read: () => Object.assign({ type: 'image', alt: alt.value.trim() }, b.path ? { path: b.path } : { img: b.img }, href.value.trim() ? { href: href.value.trim() } : {}) };
    }
    case 'button': {
      const [label, labelRow] = input('wedit.button_label', b.label, { maxlength: 80 });
      const [href, hrefRow] = input('wedit.button_link', b.href, { type: 'url', placeholder: 'https://' });
      return { el: [labelRow, hrefRow], read: () => ({ type: 'button', label: label.value.trim(), href: href.value.trim() }) };
    }
    case 'video': {
      const [url, urlRow] = input('wedit.video_link', b.url, { type: 'url', placeholder: 'https://', hint: 'wedit.video_hint' });
      return { el: urlRow, read: () => Object.assign({ type: 'video', url: url.value.trim(), provider: providerOf(url.value.trim()) }, b.img !== undefined ? { img: b.img } : {}) };
    }
    case 'track': {
      const [label, labelRow] = input('wedit.track_name', b.label, { maxlength: 120 });
      const [stream, streamRow] = input('wedit.stream_link', b.stream, { type: 'url', placeholder: 'https://', hint: 'wedit.stream_hint' });
      const [dl, dlRow] = input('wedit.download_link', b.download, { type: 'url', placeholder: 'https://', hint: 'wedit.download_hint' });
      const keys = [discoKey(b.stream), discoKey(b.download)].filter(Boolean);
      const open = needs.find(n => n.kind === 'disco' && keys.includes(n.key));
      const note = open ? h('p', { class: 'wirediscnote' }, h('span', { i18n: 'wedit.disco_unsure' }), ' ',
        h('button', { type: 'button', class: 'link', i18n: 'wedit.answer_once', onclick: () => d.askDisco(open) }), ' ', h('span', { i18n: 'wedit.answer_once_tail' })) : null;
      return { el: [labelRow, streamRow, dlRow, note], read: () => {
        const s = stream.value.trim(), w = dl.value.trim();
        return { type: 'track', label: label.value.trim(), stream: s || null, download: w || null, provider: providerOf(s || w) || b.provider || null };
      } };
    }
    default: return { el: h('p', { class: 'hint', i18n: 'wedit.b_unknown' }), read: () => b };
  }
}
// A block that would be refused gets a message here first, so the member sees which one
function blockProblem(b) {
  if (b.type === 'button' && !okHref(b.href)) return 'wedit.p_button';
  if (b.type === 'track' && !(okUrl(b.stream) || okUrl(b.download))) return 'wedit.p_track';
  if (b.type === 'track' && ((b.stream && !okUrl(b.stream)) || (b.download && !okUrl(b.download)))) return 'wedit.p_link';
  if (b.type === 'video' && !(okUrl(b.url) && ['youtube', 'vimeo'].includes(b.provider))) return 'wedit.p_video';
  if (b.type === 'image' && b.href && !okHref(b.href)) return 'wedit.p_link';
  return null;
}

// ---------- the editor ----------
export async function wireEditView(id, mode) {
  if (!isUuid(id)) { location.hash = '#/wire'; return; }
  loading();
  const { data: d, error } = await rpc('wire_promo_edit', { p_promo: id });
  if (error || !d) return ctx.page(h('section', { class: 'card pinned wire' }, backLink('#/wire', t('nav.wire')),
    h('h1', { i18n: 'wedit.cant_edit_h' }), h('p', { text: error ? failMsg(error) : t('wedit.cant_edit') })));
  draw(d, mode === 'preview' ? 'preview' : 'edit');
}

function draw(d, view) {
  const biz = d.business || {};
  const published = d.state === 'published' || d.state === 'unclaimed';
  const needs = d.needs || [];
  // until 04 the database answers with the old keys (groups, download_groups, the address's group)
  const lists = biz.lists || biz.groups || [];   // 04: remove `|| biz.groups`
  const viaList = d.via_address ? d.via_address.list ?? d.via_address.group : null;   // 04: remove `?? d.via_address.group`

  // what's being edited; read back into a save payload by collect()
  const st = { audience: d.audience || 'open', followers: d.followers !== false,
    lists: new Set(d.lists || d.groups || []), dl: new Set(d.download_lists || d.download_groups || []),   // 04: remove `|| d.groups`, `|| d.download_groups`
    sent: new Set(d.sent_as || []), tags: { kind: new Set(), genre: new Set(), territory: new Set() } };
  (d.tags || []).forEach(x => st.tags[x.facet] && st.tags[x.facet].add(x.value));
  const suggested = new Set((d.tags || []).filter(x => x.suggested).map(x => x.facet + ':' + x.value));
  // in a limited promo, Downloads for follows the lists that get it until someone changes it by hand
  let dlTouched = !(st.dl.size === 0 || (st.dl.size === st.lists.size && [...st.dl].every(g => st.lists.has(g))));

  const form = h('form', { class: 'card pinned wire wireedit', 'data-guard': '#/b/' + biz.handle + '/promos', onsubmit: e => { e.preventDefault(); save(); } });
  const changed = () => form.dispatchEvent(new Event('change', { bubbles: true }));

  const title = h('input', { id: 'wiretitle', maxlength: 200, value: d.title || '', required: false });
  const summary = h('textarea', { id: 'wiresum', rows: 2, maxlength: 300, value: d.summary || '' });

  // blocks
  d.askDisco = n => askDisco(n);
  let items = (d.blocks || []).map(b => ({ b, ed: blockEditor(b, d, needs) }));
  const list = h('ol', { class: 'plain wireblocks' });
  const drawBlocks = () => {
    list.replaceChildren(items.map((it, k) => h('li', { class: 'wireblock', 'data-type': it.b.type },
      h('div', { class: 'wireblockhead' }, h('strong', { i18n: BLOCK_KEYS[it.b.type] || 'wedit.b_unknown' }),
        h('span', { class: 'wireblockbtns' },
          h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('wedit.move_up'), title: t('wedit.move_up'), disabled: k === 0 ? true : null, onclick: () => move(k, -1) }, h('span', { text: '↑' })),
          h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('wedit.move_down'), title: t('wedit.move_down'), disabled: k === items.length - 1 ? true : null, onclick: () => move(k, 1) }, h('span', { text: '↓' })),
          h('button', { type: 'button', class: 'iconbtn', 'aria-label': t('wedit.remove'), title: t('wedit.remove'), onclick: () => { items.splice(k, 1); drawBlocks(); changed(); } }, h('span', { text: '✕' })))),
      it.ed.el)));
  };
  const move = (k, by) => { const [x] = items.splice(k, 1); items.splice(k + by, 0, x); drawBlocks(); changed();
    const btn = list.children[k + by] && list.children[k + by].querySelector(by < 0 ? 'button' : 'button:nth-child(2)'); if (btn && !btn.disabled) btn.focus(); };
  drawBlocks();
  const addBlock = b => { items.push({ b, ed: blockEditor(b, d, needs) }); drawBlocks(); changed();
    const last = list.lastElementChild; const f = last && last.querySelector('[contenteditable], input'); if (f) f.focus(); };
  const hasUpload = () => items.some(it => it.b.type === 'image' && it.b.path);
  const picFile = h('input', { type: 'file', accept: 'image/*', hidden: true, onchange: async e => {
    const f = e.target.files[0]; e.target.value = ''; if (!f) return;
    ctx.flash(t('wedit.uploading'));
    try { const blob = await fitImage(f, 1600, false); const path = await uploadMedia('b', biz.id, blob);
      items.unshift({ b: { type: 'image', path, alt: '' }, ed: blockEditor({ type: 'image', path, alt: '' }, d, needs) }); drawBlocks(); changed(); track('wire_header_image'); }
    catch (x) { ctx.flash(t('media.cant_read'), 'bad'); }
  } });
  const adds = [
    ['wedit.add_image', () => { if (hasUpload()) { ctx.flash(t('wedit.one_image')); return; } picFile.click(); }],
    ['wedit.add_heading', () => addBlock({ type: 'heading', level: 2, runs: [] })],
    ['wedit.add_text', () => addBlock({ type: 'text', runs: [] })],
    ['wedit.add_button', () => addBlock({ type: 'button', label: '', href: '' })],
    ['wedit.add_track', () => addBlock({ type: 'track', label: '', stream: '', download: '' })],
    ['wedit.add_divider', () => addBlock({ type: 'divider' })]];
  const addMenu = h('div', { class: 'wireadd' }, h('p', { class: 'label', i18n: 'wedit.add_block' }),
    h('div', { class: 'chips' }, adds.map(([k, fn]) => h('button', { type: 'button', class: 'chip add', i18n: k, onclick: fn }))), picFile,
    h('p', { class: 'hint', i18n: 'wedit.add_hint' }));

  // your look
  const lookBox = h('div', { class: 'wirelookbox' });
  const drawLook = look => { d.look = look;
    lookBox.replaceChildren(h('div', { class: 'headrow' }, lookSummary(look),
      h('button', { type: 'button', class: 'btn small ghost', i18n: look ? 'wedit.fix' : 'wedit.set_look', onclick: () =>
        lookBox.replaceChildren(lookEditor(biz.id, look, l => { d.look_from = 'business'; ctx.flash(t('common.saved')); drawLook(l); }, () => drawLook(look), ctx.fail)) })),
      h('p', { class: 'hint', i18n: d.look_from === 'email' ? 'wedit.look_from_email' : 'wedit.look_hint' })); };
  drawLook(d.look);

  // tags
  const chipSet = (set, values, label, facet) => h('div', { class: 'chips' }, values.map(v => {
    const on = () => set.has(v);
    const btn = h('button', { type: 'button', class: 'chip' + (on() ? ' on' : '') + (facet && suggested.has(facet + ':' + v) ? ' mine' : ''), 'aria-pressed': String(on()),
      onclick: () => { on() ? set.delete(v) : set.add(v); btn.classList.toggle('on', on()); btn.setAttribute('aria-pressed', String(on())); changed(); } },
      h('span', { text: label(v) }), facet && suggested.has(facet + ':' + v) ? h('span', { class: 'hint', text: ' ' + t('wedit.suggested') }) : null);
    return btn; }));
  const tv = d.tag_values || {};
  const tagsBox = h('div', { class: 'wiretags' },
    h('p', { class: 'label', i18n: 'wedit.sent_as' }),
    (biz.types || []).length ? chipSet(st.sent, biz.types, v => t('wirebiz.type_' + v)) : h('p', { class: 'hint' }, h('span', { i18n: 'wedit.no_types' }),
      biz.is_admin ? [' ', h('a', { href: '#/b/' + biz.handle + '/edit', i18n: 'wedit.settings' })] : null),
    ['kind', 'genre', 'territory'].map(f => [h('p', { class: 'label', i18n: 'wedit.tag_' + f }), chipSet(st.tags[f], tv[f] || [], v => t('wire.tag_' + f + '_' + v), f)]));

  // who gets it
  const who = h('div', { class: 'wirewho' });
  let countTimer = null;
  const countLine = h('p', { class: 'hint wirecount', 'aria-live': 'polite' });
  const recount = () => { clearTimeout(countTimer); countTimer = setTimeout(async () => {
    const { data: c } = await rpcList('wire_audience_count', { p_business: biz.id, p_followers: st.audience === 'open' && st.followers, p_lists: [...st.lists] });
    if (!c) { countLine.textContent = ''; return; }
    countLine.textContent = st.audience === 'open' ? t('wedit.count_open', { count: c.total }) : t('wedit.count_limited', { count: c.total });
  }, 250); };
  // Under each list picked: how many a promo to it would reach, and how many are skipped (tickets 17 and 19;
  // business_list_reach in 20261209153442_directory_no_spam.sql). Said only when someone is skipped, and never why beyond
  // "stopped emails". Asked once per list while the editor is open; if it can't be had, nothing is said.
  const reachOf = {};
  const reachText = r => !r || !r.skipped || !(r.skipped.stopped || r.skipped.unavailable) ? ''
    : [t('skip.promo_reach', { count: r.reachable || 0, members: r.members || 0 }),
      r.skipped.stopped ? t('skip.promo_stopped', { count: r.skipped.stopped }) : '',
      r.skipped.unavailable ? t('skip.promo_unavailable', { count: r.skipped.unavailable }) : ''].filter(Boolean).join(' ');
  const reachLine = g => {
    const el = h('p', { class: 'hint wirereach', 'data-list': g.id });
    el.hidden = true;
    reachOf[g.id] = reachOf[g.id] || sb.rpc('business_list_reach', { p_list: g.id })
      .then(({ data, error }) => { if (error) console.error(error); return error ? null : data; }, e => { console.error(e); return null; });
    reachOf[g.id].then(r => { el.textContent = reachText(r); el.hidden = !el.textContent; });
    return el;
  };
  const drawWho = () => {
    if (st.audience === 'limited') { st.followers = false; [...st.dl].forEach(g => { if (!st.lists.has(g)) st.dl.delete(g); }); }
    const seg = (a, key) => h('button', { type: 'button', role: 'radio', class: 'segbtn' + (st.audience === a ? ' on' : ''), 'aria-checked': String(st.audience === a), i18n: key,
      onclick: () => { if (st.audience === a) return; st.audience = a;
        if (a === 'limited' && !dlTouched) st.dl = new Set(st.lists);
        if (a === 'open') st.followers = true;
        drawWho(); changed(); } });
    const row = (checked, disabled, label, sub, onchange) => h('label', { class: 'ch wirewhorow' + (disabled ? ' off' : '') },
      h('input', { type: 'checkbox', checked, disabled: disabled ? true : null, onchange }), h('span', {}, h('span', { text: label }), sub ? h('span', { class: 'hint', text: ' · ' + sub }) : null));
    const pc = n => t(n === 1 ? 'wedit.people_one' : 'wedit.people', { count: n });
    const dlChoices = st.audience === 'limited' ? lists.filter(g => st.lists.has(g.id)) : lists;
    who.replaceChildren(
      h('div', { class: 'seg', role: 'radiogroup', 'aria-label': t('wedit.who') }, seg('open', 'wedit.open'), seg('limited', 'wedit.limited')),
      h('p', { class: 'hint', i18n: st.audience === 'open' ? 'wedit.open_hint' : 'wedit.limited_hint' }),
      st.audience === 'limited' ? h('p', { class: 'hint', i18n: 'wedit.screenshot' }) : null,
      viaList ? h('p', { class: 'hint', text: t('wedit.via_address', { group: viaList }) }) : null,
      row(st.audience === 'open' && st.followers, st.audience === 'limited', t('wedit.followers'), st.audience === 'limited' ? t('wedit.followers_off') : pc(biz.followers || 0),
        e => { st.followers = e.target.checked; recount(); changed(); }),
      lists.map(g => [row(st.lists.has(g.id), false, t('wirebiz.list_is', { group: g.name }), pc(g.members || 0), e => {
        e.target.checked ? st.lists.add(g.id) : st.lists.delete(g.id);
        if (st.audience === 'limited' && !dlTouched) st.dl = new Set(st.lists);
        drawWho(); changed(); }), st.lists.has(g.id) ? reachLine(g) : null]),
      lists.length ? null : h('p', { class: 'hint' }, h('span', { i18n: 'wedit.no_lists' }), ' ', h('a', { href: '#/contacts/lists/of/' + biz.id, i18n: 'wirebiz.make_list' })),
      countLine,
      h('p', { class: 'label wirelabel', i18n: 'wedit.downloads_for' }),
      h('p', { class: 'hint', i18n: st.audience === 'open' ? 'wedit.downloads_open' : 'wedit.downloads_limited' }),
      dlChoices.map(g => row(st.dl.has(g.id), false, g.name, null, e => { dlTouched = true; e.target.checked ? st.dl.add(g.id) : st.dl.delete(g.id); drawWho(); changed(); })),
      row(st.dl.size === 0, false, t('wedit.nobody'), null, e => { dlTouched = true; if (e.target.checked) st.dl.clear(); drawWho(); changed(); }),
      st.dl.size === 0 && st.audience === 'open' ? h('p', { class: 'hint', i18n: biz.downloads_to_network ? 'wedit.nobody_network_on' : 'wedit.nobody_network_off' }) : null);
    recount();
  };
  drawWho();

  // what's still missing before it can go on the wire
  const needLine = n => {
    if (n.kind === 'disco') return h('li', {}, h('span', { text: t('wedit.need_disco', { name: n.label || n.key }) }), ' ', h('button', { type: 'button', class: 'link', i18n: 'wedit.answer', onclick: () => askDisco(n) }));
    if (n.kind === 'downloads_question') return h('li', {}, n.can_answer
      ? [h('span', { i18n: 'wedit.need_downloads' }), ' ', h('button', { type: 'button', class: 'link', i18n: 'wedit.answer', onclick: () => askDownloads() })]
      : h('span', { i18n: 'wedit.need_downloads_team' }));
    return h('li', { i18n: 'wedit.need_' + (n.kind === 'groups' ? 'lists' : n.kind) });   // 04: remove (the database's kind is still 'groups')
  };
  const needsBox = h('div', { class: 'wireneeds', role: 'status' }, needs.length && !published ? [h('p', { class: 'label', i18n: 'wedit.before' }), h('ul', {}, needs.map(needLine))] : null);

  // reading the form back
  const collect = () => {
    const blocks = items.map(it => it.ed.read());
    return { title: title.value.trim(), summary: summary.value.trim(), blocks, sent_as: [...st.sent],
      tags: { kind: [...st.tags.kind], genre: [...st.tags.genre], territory: [...st.tags.territory] },
      audience: st.audience, followers: st.audience === 'open' && st.followers, lists: [...st.lists], download_lists: [...st.dl],
      groups: [...st.lists], download_groups: [...st.dl] };   // 04: remove (the database reads these until then)
  };
  const problems = blocks => { const k = blocks.findIndex(blockProblem); if (k < 0) return false;
    ctx.flash(t(blockProblem(blocks[k]), { n: k + 1 }), 'bad'); const li = list.children[k]; if (li) { li.scrollIntoView({ block: 'center' }); const f = li.querySelector('input'); if (f) f.focus(); } return true; };
  let busy = false;
  async function save(quiet) {
    if (busy) return false;
    const p = collect(); if (problems(p.blocks)) return false;
    busy = true;
    const { data, error } = await rpc('wire_promo_save', { p_promo: d.id, p });
    busy = false;
    if (error) { ctx.flash(failMsg(error), 'bad'); return false; }
    track('wire_promo_save', d.came_in_as || 'email');
    if (!quiet) { ctx.flash(t('common.saved')); return reload(); }
    return data || {};
  }
  // after a save or an answer the database may have moved links between slots, so draw again from what it has
  async function reload(next) {
    const { data, error } = await rpc('wire_promo_edit', { p_promo: d.id });
    if (error || !data) { ctx.flash(failMsg(error), 'bad'); return false; }
    draw(data, view); if (next) next(data); return true;
  }
  async function publish(skipSave) {
    if (!skipSave && !(await save(true))) return;
    const { data: r, error } = await rpc('wire_promo_publish', { p_promo: d.id });
    if (error) return ctx.flash(failMsg(error), 'bad');
    if (r && r.published) { track('wire_publish', d.came_in_as || 'email'); ctx.flash(t('wedit.on_wire_now')); listState = 'published'; location.hash = '#/b/' + biz.handle + '/promos'; return; }
    const n = (r && r.needs) || [];
    await reload(data => {
      const first = n.find(x => x.kind === 'disco') || n.find(x => x.kind === 'downloads_question' && x.can_answer);
      if (first && first.kind === 'disco') askDiscoFor(data, first, true);
      else if (first) askDownloadsFor(data, true);
      else { ctx.flash(t('wedit.not_yet'), 'bad'); const box = document.querySelector('.wireneeds'); if (box) box.scrollIntoView({ block: 'center' }); }
    });
  }
  // the two questions; after an answer, draw again and (from Put it on the wire) try again
  async function askDiscoFor(dd, n, thenPublish) {
    const v = await sheet(t('wedit.q_disco'), h('div', {}, h('p', {}, h('span', { i18n: 'wedit.q_disco_body' }), ' ', h('strong', { text: n.label || n.key }), h('span', { text: '. ' }), h('span', { i18n: 'wedit.q_disco_keep' })),
      h('p', { class: 'hint', i18n: 'wedit.q_disco_later' })), [[t('wedit.yes'), true], [t('wedit.no'), false, 'ghost']]);
    if (v === null) return;
    const { error } = await rpc('wire_disco_answer', { p_business: dd.business.id, p_key: n.key, p_downloads: v, p_promo: dd.id });
    if (error) return ctx.flash(failMsg(error), 'bad');
    track('wire_disco_answer', 'editor');
    if (thenPublish) return publishAgain(dd);
    reloadFor(dd);
  }
  async function askDownloadsFor(dd, thenPublish) {
    const v = await sheet(t('wedit.q_dl'), h('div', {}, h('p', { text: t('wedit.q_dl_body', { title: dd.title || t('wire.untitled') }) }), h('p', { i18n: 'wedit.q_dl_choice' }),
      h('p', { class: 'hint', i18n: 'wedit.q_dl_later' })), [[t('wedit.turn_on'), true], [t('wedit.keep_off'), false, 'ghost']]);
    if (v === null) return;
    const { error } = await rpc('business_wire_set_downloads', { p_business: dd.business.id, p_on: v });
    if (error) return ctx.flash(failMsg(error), 'bad');
    track('biz_downloads', 'editor');
    if (thenPublish) return publishAgain(dd);
    reloadFor(dd);
  }
  const reloadFor = async dd => { const { data } = await rpc('wire_promo_edit', { p_promo: dd.id }); if (data) draw(data, view); };
  const publishAgain = async dd => { const { data } = await rpc('wire_promo_edit', { p_promo: dd.id }); if (data) draw(data, view);
    const again = document.querySelector('.wireedit [data-publish]'); if (again) again.dispatchEvent(new CustomEvent('publish-now')); };
  // asked from the editor: save what's typed first, so the answer applies to it
  const askDisco = async n => { if (await save(true)) askDiscoFor(d, n, false); };
  const askDownloads = async () => { if (await save(true)) askDownloadsFor(d, false); };

  const pubBtn = h('button', { type: 'button', class: 'btn', 'data-publish': '1', i18n: published ? 'wedit.save_changes' : 'wedit.put_on', onclick: () => published ? save() : publish(false) });
  pubBtn.addEventListener('publish-now', () => publish(true));
  const withdraw = h('button', { type: 'button', class: 'link danger', i18n: published ? 'wedit.take_off' : 'wedit.throw_away', onclick: async () => {
    if (!confirm(t(published ? 'wedit.take_off_confirm' : 'wedit.throw_away_confirm'))) return;
    const { error } = await rpc('wire_promo_withdraw', { p_promo: d.id, p_reason: null });
    if (error) return ctx.flash(failMsg(error), 'bad');
    track('wire_withdraw', published ? 'published' : 'draft'); ctx.flash(t(published ? 'wedit.taken_off' : 'wedit.thrown_away'));
    location.hash = '#/b/' + biz.handle + '/promos'; } });

  // Preview: as members will see it (their own download rights apply)
  const preview = () => {
    const p = { blocks: collect().blocks.filter(b => !blockProblem(b)), images: d.images || [], look: d.look };
    const bg = colourOf(p), fg = bg ? onColour(bg) : null;
    return h('div', { class: 'wirepromo wirepreviewbox' },
      h('header', { class: 'wireband', style: bg ? `background:${bg};color:${fg}` : null }, h('strong', { text: biz.name || '' }), h('span', { class: 'wirewhen', text: formatDate(new Date().toISOString()) })),
      h('h1', { class: 'wiretitle', text: title.value.trim() || t('wire.untitled') }),
      summary.value.trim() ? h('p', { class: 'wiresummary', text: summary.value.trim() }) : null,
      h('div', { class: 'wirebody' }, promoBlocks(p)),
      h('p', { class: 'hint', i18n: 'wedit.preview_note' }));
  };
  const editPart = h('div', { class: 'wireeditpart' });
  const previewPart = h('div', { class: 'wirepreviewpart' });
  const tabs = h('div', { class: 'seg', role: 'tablist' });
  const show = v => { view = v;
    tabs.replaceChildren(['edit', 'preview'].map(x => h('button', { type: 'button', role: 'tab', class: 'segbtn' + (x === v ? ' on' : ''), 'aria-selected': String(x === v), i18n: 'wedit.' + x,
      onclick: () => show(x) })));
    editPart.hidden = v !== 'edit'; previewPart.hidden = v !== 'preview';
    if (v === 'preview') previewPart.replaceChildren(preview());
  };

  const arrived = d.came_in_as === 'builder' ? null : [d.arrived_at ? t('wedit.arrived', { date: formatDate(d.arrived_at) }) : null, d.from ? t('wedit.arrived_from', { from: d.from }) : null].filter(Boolean).join(' ');
  editPart.append(
    h('label', { class: 'f', for: 'wiretitle' }, h('span', { i18n: 'wedit.title' }), title),
    (l => h('label', { class: 'f', for: 'wiresum' }, l, summary, hintFor(summary, 'wedit.summary_hint', l)))(h('span', { i18n: 'wedit.summary' })),
    h('h2', { i18n: 'wedit.blocks' }), list,
    d.left_out_pixels ? h('p', { class: 'hint', text: t('wedit.left_out', { count: d.left_out_pixels }) }) : null,
    addMenu,
    h('h2', { i18n: 'wedit.your_look' }), lookBox,
    h('h2', { i18n: 'wedit.tags' }), tagsBox,
    h('h2', { i18n: 'wedit.who' }), who);
  form.append(
    h('div', { class: 'headrow' }, h('h1', { i18n: d.came_in_as === 'builder' && !published ? 'wedit.new_promo' : 'wedit.check' }),
      h('span', { class: 'pill' + (published ? ' on' : ''), i18n: published ? 'wedit.state_on' : 'wedit.state_draft' })),
    h('p', { class: 'hint', text: [biz.name, arrived].filter(Boolean).join(' · ') }),
    d.came_in_as === 'builder' && !published ? h('p', { class: 'hint', i18n: 'wedit.or_email' }) : null,
    tabs, editPart, previewPart, needsBox,
    h('div', { class: 'btns wirefoot' }, pubBtn, published ? null : h('button', { type: 'submit', class: 'btn ghost', i18n: 'wedit.save_draft' })),
    h('p', {}, withdraw),
    published ? h('p', { class: 'hint' }, h('a', { href: '#/wire/p/' + d.id + '/business', i18n: 'wedit.see_on_wire' }), ' · ', h('a', { href: '#/b/' + biz.handle + '/stats/' + d.id, i18n: 'wedit.see_stats' })) : null);
  show(view);
  ctx.page(backLink('#/b/' + biz.handle + '/promos', t('wedit.your_promos')), form);
}
