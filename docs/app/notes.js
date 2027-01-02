// "We talked about…" notes: a small rich-text format, an editor and a renderer.
// Notes are stored as plain text with a few marks, never as HTML:
//   **bold**  *italic*  - list item  [text](https://…)
//   @[Name](m:<id>) member   @[Name](o:<id>) not a member   @[Name](b:<id>) business
//   #[Title](e:<id>) event   #[Title](l:<id>) your logged event
import { sb, h, icon, appDialog } from './lib.js?v=20270102170754';
import { t } from './i18n.js?v=20270102170754';
import { read, sameMember } from './db.js?v=20270102170754';
import { avatar, logoBox } from './media.js?v=20270102170754';
import { dayMonth } from './pubhead.js?v=20270102170754';

const KIND = { m: 'member', o: 'offline', b: 'business', e: 'event', l: 'log' };
const CODE = Object.fromEntries(Object.entries(KIND).map(([k, v]) => [v, k]));
export const refHref = (code, id) => ({ m: '#/m/', o: '#/person/', b: '#/b/', e: '#/event/', l: '#/log/' }[code] + id);
const TOKEN = /([@#])\[([^\]\n]{1,120})\]\(([mobel]):([0-9a-f-]{36})\)|\[([^\]\n]{1,200})\]\((https?:\/\/[^\s)]+)\)|\*\*([^*\n]+)\*\*|\*([^*\n]+)\*|(https?:\/\/[^\s<]*[^\s<.,;:!?)\]])/g;
const safeUrl = u => /^https?:\/\//i.test(u) ? u : null;
const cleanName = s => String(s || '').replace(/[\[\]()\n]/g, ' ').replace(/\s+/g, ' ').trim();

function mentionEl(trigger, name, code, id, editable) {
  return h('a', { class: 'mention', href: refHref(code, id), 'data-ref': code + ':' + id, 'data-name': name, 'data-trigger': trigger,
    contenteditable: editable ? 'false' : null, text: trigger + name });
}

function inline(text, editable) {
  const out = []; let last = 0; let m;
  TOKEN.lastIndex = 0;
  while ((m = TOKEN.exec(text))) {
    if (m.index > last) out.push(text.slice(last, m.index));
    // a former member's mention keeps the id and loses the name (@[~]): said as "a former member", not a link
    if (m[1] && m[3] === 'm' && m[2] === '~') out.push(h('span', { class: 'mention former', 'data-ref': 'm:' + m[4], 'data-name': '~', 'data-trigger': m[1],
      contenteditable: editable ? 'false' : null, text: m[1] + t('net.former_member') }));
    else if (m[1]) out.push(mentionEl(m[1], m[2], m[3], m[4], editable));
    else if (m[5]) out.push(h('a', { href: m[6], target: '_blank', rel: 'noopener', text: m[5] }));
    else if (m[7]) out.push(h('b', { text: m[7] }));
    else if (m[8]) out.push(h('i', { text: m[8] }));
    else if (m[9]) out.push(h('a', { href: m[9], target: '_blank', rel: 'noopener', text: m[9] }));
    last = TOKEN.lastIndex;
  }
  if (last < text.length) out.push(text.slice(last));
  return out;
}

// Turn stored text into safe DOM nodes
export function renderNote(body, editable) {
  const nodes = []; let list = null;
  for (const line of String(body || '').split('\n')) {
    const li = line.match(/^\s*[-•]\s+(.*)$/);
    if (li) { if (!list) { list = h('ul'); nodes.push(list); } list.append(h('li', {}, inline(li[1], editable))); continue; }
    list = null;
    nodes.push(h('div', {}, line.trim() ? inline(line, editable) : h('br')));
  }
  return nodes;
}

// Plain text for search results and previews
export function plainNote(body) {
  return String(body || '').replace(TOKEN, (all, tr, name, c, id, ltext, lurl, b, i, url) =>
    tr ? tr + (c === 'm' && name === '~' ? t('net.former_member') : name) : ltext ? ltext : b ? b : i ? i : url || all).replace(/^\s*[-•]\s+/gm, '• ');
}

// Every person, business and event a note points at
export function noteLinks(body) {
  const out = []; let m;
  const re = /[@#]\[[^\]\n]{1,120}\]\(([mobel]):([0-9a-f-]{36})\)/g;
  while ((m = re.exec(String(body || '')))) out.push({ kind: KIND[m[1]], target: m[2] });
  return out;
}

// Editor DOM back to stored text
function serialize(root) {
  let out = '';
  const nl = () => { if (out && !out.endsWith('\n')) out += '\n'; };
  const walk = node => {
    for (const n of node.childNodes) {
      if (n.nodeType === 3) { out += n.textContent.replace(/ /g, ' '); continue; }
      if (n.nodeType !== 1) continue;
      const tag = n.tagName;
      if (n.dataset && n.dataset.ref) { out += (n.dataset.trigger || '@') + '[' + cleanName(n.dataset.name) + '](' + n.dataset.ref + ')'; continue; }
      if (tag === 'BR') { out += '\n'; continue; }
      const block = /^(DIV|P|LI|UL|OL|H\d|BLOCKQUOTE)$/.test(tag);
      if (block) nl();
      if (tag === 'LI') out += '- ';
      if (tag === 'B' || tag === 'STRONG') { const s = out.length; out += '**'; walk(n); if (out.length === s + 2) out = out.slice(0, s); else out += '**'; }
      else if (tag === 'I' || tag === 'EM') { const s = out.length; out += '*'; walk(n); if (out.length === s + 1) out = out.slice(0, s); else out += '*'; }
      else if (tag === 'A' && safeUrl(n.getAttribute('href') || '')) out += '[' + cleanName(n.textContent) + '](' + n.getAttribute('href') + ')';
      else walk(n);
      if (block) nl();
    }
  };
  walk(root);
  return out.replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}

// The editor: bold, italic, list, link, plus @ and # to link people, businesses and events.
// opts.lookup(trigger, q) swaps in a different search (boards: only that board's members, and businesses);
// opts.triggers limits which of @ and # work.
// opts.person: a note about a person, as drawn (Noteadd): five tools, without italic, and the look-up under the words being
// typed, with a picture beside each name. Words already in italic stay so.
export function noteEditor(initial, opts = {}) {
  const triggers = opts.triggers || '@#';
  const ed = h('div', { class: 'editor', contenteditable: 'true', role: 'textbox', 'aria-multiline': 'true', 'data-placeholder': opts.placeholder || t('notes.placeholder') });
  ed.append(...renderNote(initial, true));
  const pop = h('div', { class: 'mentions', hidden: true });
  const tool = (label, title, fn) => h('button', { type: 'button', class: 'tool', title, 'aria-label': title,
    onmousedown: e => e.preventDefault(), onclick: () => { ed.focus(); fn(); } }, label);
  const bold = tool(h('b', { text: 'B' }), t('notes.bold'), () => document.execCommand('bold'));
  const list = tool(icon('list', 16), t('notes.list'), () => document.execCommand('insertUnorderedList'));
  const link = tool(icon('link', 16), t('notes.link'), () => {
      const sel = getSelection();
      const url = (prompt(t('notes.link_prompt'), 'https://') || '').trim();
      if (!safeUrl(url) || url === 'https://') return;
      if (sel.rangeCount && !sel.isCollapsed && ed.contains(sel.anchorNode)) document.execCommand('createLink', false, url);
      else {
        const a = h('a', { href: url, text: url });
        const r = sel.rangeCount && ed.contains(sel.anchorNode) ? sel.getRangeAt(0) : null;
        if (r) { r.insertNode(a); r.setStartAfter(a); r.collapse(true); sel.removeAllRanges(); sel.addRange(r); } else ed.append(a);
      }
    });
  const bar = h('div', { class: 'toolbar' }, opts.person ? [bold, link, list]
    : [bold, tool(h('i', { text: 'I' }), t('notes.italic'), () => document.execCommand('italic')), list, link],
    tool('@', t('notes.mention_person'), () => document.execCommand('insertText', false, '@')),
    triggers.includes('#') ? tool('#', t('notes.mention_event'), () => document.execCommand('insertText', false, '#')) : null);

  // @ / # lookups
  let pending = null, timer = null, options = [], at = 0;   // at: the row Enter takes
  const typing = on => { if (opts.person && window.Highlight && CSS.highlights) { if (on) CSS.highlights.set('mention-typing', new Highlight(on)); else CSS.highlights.delete('mention-typing'); } };
  const close = () => { clearTimeout(timer); pop.hidden = true; pending = null; options = []; typing(null); };
  const pick = o => {
    if (!pending) return;
    const { node, start, end } = pending;
    const r = document.createRange();
    r.setStart(node, start); r.setEnd(node, Math.min(end, node.length)); r.deleteContents();
    const a = mentionEl(pending.trigger, o.name, o.code, o.id, true);
    r.insertNode(a);
    const sp = document.createTextNode(' '); a.after(sp);
    const sel = getSelection(); const c = document.createRange(); c.setStart(sp, 1); c.collapse(true); sel.removeAllRanges(); sel.addRange(c);
    close(); ed.focus();
  };
  const lookup = async (trigger, q) => {
    if (opts.lookup) {
      const found = await opts.lookup(trigger, q);
      if (!pending || pending.q !== q) return;
      options = (found || []).slice(0, 8);
      return showOptions();
    }
    const mine = sameMember(), asked = pending, r = await read(s => sb.rpc('search_all', { q }).abortSignal(s), null, mine);
    if (!mine() || !pending || pending.q !== q || pending.trigger !== trigger) return;
    if (r.state !== 'answered') return notRead(asked);
    const d = r.data || {};
    // two with the same name: a handle tells them apart, and someone not on the app by where they work
    const named = x => String(x || '').trim().toLowerCase(), twin = p => (d.people || []).filter(x => named(x.title) === named(p.title)).length > 1;
    const which = p => p.kind === 'member' ? p.handle && '@' + p.handle : p.sub;
    options = trigger === '@'
      ? [...(d.people || []).map(p => ({ code: p.kind === 'member' ? 'm' : 'o', id: p.id, name: p.title, sub: twin(p) && which(p) || t(p.kind === 'member' && !p.connected ? 'ct.kind_on_app' : 'notes.contact'), pic: avatar(p, 'sm') })),
         ...(d.businesses || []).map(b => ({ code: 'b', id: b.id, name: b.name, sub: t('notes.business'), pic: logoBox(b.logo_path, b.name, 'sm') }))]
      : (d.events || []).map(e => ({ code: e.kind === 'log' ? 'l' : 'e', id: e.id, name: e.title, sub: [e.at && dayMonth(e.at), e.sub].filter(Boolean).join(' · ') }));
    options = options.slice(0, 8);
    showOptions();
  };
  // The look-up couldn't be read: said, never as "No match"
  const notRead = asked => {
    options = [];
    pop.replaceChildren(h('div', { class: 'hint', role: 'alert' }, h('strong', { i18n: 'search.failed' }), h('p', { i18n: 'search.failed_body' }), h('button', { type: 'button', class: 'link', i18n: 'common.try_again',
      onmousedown: e => e.preventDefault(), onclick: () => { ed.focus(); if (pending) lookup(asked.trigger, asked.q); } })));
    place();
  };
  const mark = i => { at = i; [...pop.children].forEach((b, n) => b.classList.toggle('on', n === i)); if (pop.children[i]) pop.children[i].scrollIntoView({ block: 'nearest' }); };
  const showOptions = () => {
    pop.replaceChildren(...(options.length ? options.map(o => h('button', { type: 'button', class: 'mention-opt',
      onmousedown: e => e.preventDefault(), onclick: () => pick(o) }, opts.person && o.pic, h('span', {}, h('strong', { text: o.name }), o.sub ? h('span', { class: 'hint', text: ' ' + o.sub }) : null)))
      : [h('p', { class: 'hint', i18n: 'notes.no_match' })]));
    place(); at = 0;
    if (opts.person && options.length) mark(0);
  };
  // Under the words being typed, and never past the box's sides
  const place = () => {
    pop.hidden = false;
    if (!opts.person || !pending) return;
    const r = document.createRange(), box = wrap.getBoundingClientRect();
    r.setStart(pending.node, Math.min(pending.start, pending.node.length)); r.setEnd(pending.node, Math.min(pending.end, pending.node.length));
    const on = [...r.getClientRects()].at(-1) || ed.getBoundingClientRect();
    pop.style.left = Math.max(0, Math.min(on.left - box.left, box.width - pop.offsetWidth)) + 'px'; pop.style.top = on.bottom - box.top + 4 + 'px';
  };
  const check = () => {
    const sel = getSelection();
    if (!sel.rangeCount || !sel.isCollapsed) return close();
    const node = sel.anchorNode;
    if (!node || node.nodeType !== 3 || !ed.contains(node)) return close();
    const before = node.textContent.slice(0, sel.anchorOffset);
    const m = before.match(/(?:^|[\s (])([@#])([^@#\n ]{1,40})$/);
    if (!m || /\s{2}/.test(m[2]) || !triggers.includes(m[1])) return close();
    const q = m[2].trim(); if (!q) return close();
    pending = { node, trigger: m[1], q, start: sel.anchorOffset - m[2].length - 1, end: sel.anchorOffset };
    if (opts.person) { const r = document.createRange(); r.setStart(node, pending.start); r.setEnd(node, pending.end); typing(r); }
    clearTimeout(timer); timer = setTimeout(() => lookup(m[1], q), 200);
  };
  ed.addEventListener('input', check);
  // Keep the line you're typing on in view. Some phones jump the page away from it.
  ed.addEventListener('input', () => setTimeout(() => {
    const sel = getSelection(); if (!sel.rangeCount || !ed.contains(sel.anchorNode)) return;
    let r = sel.getRangeAt(0).getBoundingClientRect();
    if (!r.height) { const n = sel.anchorNode.nodeType === 1 ? sel.anchorNode : sel.anchorNode.parentElement; r = n.getBoundingClientRect(); }
    const vv = window.visualViewport, top = 70, bottom = (vv ? vv.height + vv.offsetTop : innerHeight) - 16;
    if (r.bottom > bottom) window.scrollBy(0, r.bottom - bottom + 24);
    else if (r.top < top) window.scrollBy(0, r.top - top - 24);
  }, 60));
  ed.addEventListener('keyup', e => { if (['ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(e.key)) check(); });
  ed.addEventListener('keydown', e => {
    if (e.isComposing) return;   // Enter and the arrows belong to the keyboard's own word list (Japanese)
    if (!pop.hidden && options.length && (e.key === 'Enter' || e.key === 'Tab')) { e.preventDefault(); pick(options[at] || options[0]); }
    if (opts.person && !pop.hidden && options.length && (e.key === 'ArrowDown' || e.key === 'ArrowUp')) { e.preventDefault(); mark((at + (e.key === 'ArrowDown' ? 1 : -1) + options.length) % options.length); }
    if (e.key === 'Escape') close();
  });
  ed.addEventListener('blur', () => setTimeout(close, 200));
  // Pasting keeps the words, not someone else's formatting
  ed.addEventListener('paste', e => { e.preventDefault(); document.execCommand('insertText', false, (e.clipboardData || window.clipboardData).getData('text/plain')); });

  const wrap = h('div', { class: 'notebox' + (opts.person ? ' drawn' : '') }, bar, ed, pop, h('p', { class: 'hint', i18n: opts.hint || 'notes.help' }));
  wrap.value = () => serialize(ed);
  wrap.focus = () => ed.focus();
  return wrap;
}

export { CODE as KIND_CODE };

// A note that's been started is asked about before it goes. Answers true to throw it away; Keep writing, the safe one, has the focus
export const throwAway = () => appDialog({ title: t('wedit.throw_away_confirm'), ok: t('wedit.throw_away'), cancel: t('reports.keep_writing'), danger: true, cls: 'setdlg persondlg notelost',
  okLast: true, opened: ({ ok }) => ok.previousElementSibling.focus() });
