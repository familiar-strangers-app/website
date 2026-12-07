// Help articles: turns the Markdown written in Obsidian into page elements, without innerHTML.
// Handles what the support pages use: headings, paragraphs, lists (one level of nesting), tables,
// **bold**, `code`, [text](url) and Obsidian links [[Page#Heading|text]], which open that article.
import { h } from './lib.js?v=20261207211328';

// The same rule as tools/help_sync.py, so a page name becomes the article's address
export const helpSlug = name => String(name || '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/-+/g, '-').replace(/^-|-$/g, '');
export const helpHref = (page, heading) => '#/help/' + helpSlug(page) + (heading ? '/' + helpSlug(heading) : '');

function inline(text) {
  const out = [];
  const re = /\[\[([^\]|#]+)(?:#([^\]|]+))?(?:\|([^\]]+))?\]\]|\*\*([^*]+)\*\*|`([^`]+)`|\[([^\]]+)\]\((https?:\/\/[^)\s]+|#\/[^)\s]*)\)/g;
  let last = 0, m;
  while ((m = re.exec(text))) {
    if (m.index > last) out.push(text.slice(last, m.index));
    if (m[1]) out.push(h('a', { href: helpHref(m[1], m[2]), text: m[3] || m[1] }));
    else if (m[4]) out.push(h('strong', {}, inline(m[4])));
    else if (m[5]) out.push(h('code', { text: m[5] }));
    else out.push(h('a', { href: m[7], text: m[6], target: m[7].startsWith('#') ? null : '_blank', rel: 'noopener' }));
    last = re.lastIndex;
  }
  if (last < text.length) out.push(text.slice(last));
  return out;
}
const cells = line => line.trim().replace(/^\||\|$/g, '').split('|').map(c => c.trim());

export function renderHelp(md) {
  const lines = String(md || '').replace(/\r/g, '').split('\n');
  const out = [];
  let i = 0;
  while (i < lines.length) {
    const line = lines[i];
    if (!line.trim()) { i++; continue; }
    if (/^```/.test(line)) {   // code blocks: shown as they are
      const body = []; i++;
      while (i < lines.length && !/^```/.test(lines[i])) body.push(lines[i++]);
      i++; out.push(h('pre', { text: body.join('\n') })); continue;
    }
    const hd = line.match(/^(#{2,4})\s+(.*)$/);
    if (hd) { out.push(h('h' + hd[1].length, { id: helpSlug(hd[2]) }, inline(hd[2]))); i++; continue; }
    if (/^\|/.test(line) && i + 1 < lines.length && /^\|?\s*:?-{2,}/.test(lines[i + 1])) {
      const head = cells(line); i += 2;
      const rows = [];
      while (i < lines.length && /^\|/.test(lines[i])) rows.push(cells(lines[i++]));
      out.push(h('div', { class: 'tablewrap' }, h('table', { class: 'helptable' },
        h('thead', {}, h('tr', {}, head.map(c => h('th', {}, inline(c))))),
        h('tbody', {}, rows.map(r => h('tr', {}, r.map(c => h('td', {}, inline(c)))))))));
      continue;
    }
    const li = line.match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
    if (li) {
      const ordered = /\d/.test(li[2]);
      const list = h(ordered ? 'ol' : 'ul', {});
      let lastItem = null;
      while (i < lines.length) {
        const m = lines[i].match(/^(\s*)([-*]|\d+\.)\s+(.*)$/);
        if (!m) break;
        if (m[1].length >= 2 && lastItem) {   // one level of nesting
          let sub = lastItem.querySelector(':scope > ul, :scope > ol');
          if (!sub) { sub = h(/\d/.test(m[2]) ? 'ol' : 'ul', {}); lastItem.append(sub); }
          sub.append(h('li', {}, inline(m[3])));
        } else { lastItem = h('li', {}, inline(m[3])); list.append(lastItem); }
        i++;
      }
      out.push(list); continue;
    }
    const para = [];
    while (i < lines.length && lines[i].trim() && !/^(#{2,4}\s|```|\||\s*([-*]|\d+\.)\s)/.test(lines[i])) para.push(lines[i++].trim());
    out.push(h('p', {}, inline(para.join(' '))));
  }
  return out;
}

// Plain text of an article, for search
export const helpText = md => String(md || '').replace(/\[\[([^\]|#]+)(?:#[^\]|]+)?(?:\|([^\]]+))?\]\]/g, (_, p, t) => t || p).replace(/[*`#|>-]/g, ' ');
